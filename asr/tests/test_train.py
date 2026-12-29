import json
import os
import subprocess
import sys
from collections import Counter
from pathlib import Path

import numpy as np
import pytest
import soundfile as sf

import tiny
from ghag.packs import write_pack
from ghag.train import BatchDataset, TrainConfig, dev_score, fair_score, fits, pick_dev


def rows(lang, source, n):
    return [{"lang": lang, "source": source, "duration": 1.0, "audio": f"{source}{i}"} for i in range(n)]


def test_every_source_has_a_say_in_the_dev_set():
    got = pick_dev(rows("ps", "cv", 5000) + rows("ps", "fleurs", 300) + rows("ps", "tv", 10) + rows("en", "fleurs", 300), 100)
    assert Counter((r["lang"], r["source"]) for r in got) == {
        ("ps", "cv"): 45, ("ps", "fleurs"): 45, ("ps", "tv"): 10, ("en", "fleurs"): 100}


def test_one_source_cannot_improve_at_the_cost_of_another():
    before = {"ps/cv": {"wer": 45.0}, "ps/fleurs": {"wer": 41.0}, "en/fleurs": {"wer": 20.0}}
    after = {"ps/cv": {"wer": 44.0}, "ps/fleurs": {"wer": 51.0}, "en/fleurs": {"wer": 10.0}}
    assert dev_score(before) == 43.0
    assert dev_score(after) > dev_score(before)
    assert dev_score({"fa/fleurs": {"wer": 30.0}}) == 30.0


def test_pashto_must_not_be_paid_for_by_dari():
    wer = lambda **k: {f"{l}/x": {"wer": v} for l, v in k.items()}
    start = wer(ps=23.0, fa=22.0, ar=8.5, en=11.3)
    assert fair_score(wer(ps=20.0, fa=13.0, ar=8.7, en=11.3), start) == 20.0  # what Dari gains is not set off
    assert fair_score(wer(ps=20.0, fa=24.0, ar=8.5, en=11.3), start) == 25.1
    assert fair_score(wer(ps=20.0, fa=22.0, ar=9.0, en=11.8), start) == 20.0  # within what chance moves
    assert fair_score(wer(ps=20.0, fa=22.0, ar=14.0, en=16.0), start) == 47.6  # nor by Arabic and English
    assert fair_score(wer(ps=20.0), start) == 20.0


def test_no_kind_of_pashto_pays_for_another():
    start = {"ps/read": dict(wer=11.4, words=4000), "ps/talk": dict(wer=38.2, words=4000), "ps/few": dict(wer=11.0, words=300)}
    now = lambda read, talk, few=11.0: {"ps/read": dict(wer=read), "ps/talk": dict(wer=talk), "ps/few": dict(wer=few)}
    before = dev_score(start)
    assert fair_score(now(12.0, 32.0), start) == dev_score(now(12.0, 32.0)) < before  # within what chance moves
    assert fair_score(now(13.4, 32.0), start) > before > dev_score(now(13.4, 32.0))
    assert fair_score(now(11.4, 32.0, 12.7), start) == dev_score(now(11.4, 32.0, 12.7))  # a few words more say little in 300


def test_a_clip_longer_than_stated_cannot_blow_up_the_batch(tmp_path, capsys):
    rows = []
    for i, real in enumerate([3, 3, 12, 3]):
        path = tmp_path / f"{i}.wav"
        sf.write(path, np.zeros(real * 16000, dtype="float32"), 16000)
        rows.append({"audio": str(path), "duration": 3.0, "text": str(i)})
    seen = {}

    def processor(audio, text, **kw):
        seen.update(audio=audio, text=text)
        return {}

    BatchDataset([rows], TrainConfig(batch_seconds=12, augment=False), processor, 0)[0]
    assert seen["text"] == ["0", "1", "3"]
    assert "2.wav: 12.0 s, manifest says 3.0" in capsys.readouterr().out


def test_an_honest_batch_stays_whole():
    assert fits([np.zeros(16000 * 3)] * 4, 12) == [0, 1, 2, 3]
    assert fits([np.zeros(16000 * 30)], 12) == [0]


def test_other_languages_keep_their_share_next_to_much_pashto():
    import random

    from ghag.train import balance

    hours = {"ps": 460, "fa": 130, "ar": 36, "en": 62}
    rows = [dict(lang=l, duration=360.0) for l, h in hours.items() for _ in range(int(h * 10))]
    out = balance(rows, TrainConfig().lang_share, random.Random(0))
    share = {l: sum(r["lang"] == l for r in out) / len(out) for l in hours}
    assert 0.18 < share["fa"] < 0.22 and share["ar"] > 0.08 and share["en"] > 0.08 and 0.58 < share["ps"] < 0.63


@pytest.fixture()
def small(tmp_path):
    """A tiny model with random weights, and something to learn. Gives a way to run our programs on it."""
    pytest.importorskip("accelerate")
    pytest.importorskip("transformers", "5.27")
    pytest.importorskip("safetensors")
    tiny.base(tmp_path / "base")
    for i, (name, n) in enumerate((("train", 80), ("dev", 12))):
        write_pack(tmp_path / name, tiny.clips(n, i), frozenset(), "ps", "read", "x")
    settings = dict(base="base", out="out", train=["train.jsonl"], dev="dev.jsonl", precision="no", batch_seconds=8, accumulate=2, max_seconds=4,
                    max_steps=16, warmup=3, lr=0.004, log_every=4, eval_every=8, save_every=0, workers=1, augment=False, lang_share=dict(ps=1))
    (tmp_path / "config.json").write_text(json.dumps(settings))
    env = os.environ | dict(PYTHONPATH=str(Path(__file__).parents[1]), OMP_NUM_THREADS="1", CUDA_VISIBLE_DEVICES="")

    def run(*words):
        got = subprocess.run([sys.executable, *words], cwd=tmp_path, env=env, capture_output=True, text=True, timeout=300)
        assert got.returncode == 0, (got.stdout + got.stderr)[-4000:]
        return got.stdout

    return run


def test_a_whole_training_in_two_processes(small, tmp_path):
    small("-m", "torch.distributed.run", "--nproc_per_node", "2", "--master_port", "0", "--rdzv_backend", "c10d", "--rdzv_endpoint", "localhost:0",
          "-m", "ghag.train", "--config", "config.json")
    log = [json.loads(l) for l in open(tmp_path / "out/log.jsonl")]
    losses = [l["loss"] for l in log if "loss" in l]
    assert losses[-1] < 0.7 * losses[0] and [l["step"] for l in log if "score" in l] == [0, 8, 16]
    assert {"config.json", "tokenizer.json", "model.safetensors"} <= {f.name for f in (tmp_path / "out/best").iterdir()}
    assert not (tmp_path / "out/last").exists()


def test_the_mean_of_the_weights_is_measured_and_kept(small, tmp_path):
    from safetensors.torch import load_file

    small("-m", "torch.distributed.run", "--nproc_per_node", "2", "--master_port", "0", "--rdzv_backend", "c10d", "--rdzv_endpoint", "localhost:0",
          "-m", "ghag.train", "--config", "config.json", "--set", "mean=10", "--set", "max_steps=40", "--set", "eval_every=20", "--set", "mixes=[1.0, 0.5]")
    log = [json.loads(l) for l in open(tmp_path / "out/log.jsonl")]
    losses, checks = [l["loss"] for l in log if "loss" in l], [l for l in log if "score" in l]
    assert losses[-1] < 0.7 * losses[0]  # it goes on from where it was, not from what was measured
    assert [set(l["others"]) for l in checks[1:]] == [{"1.0", "0.5"}] * 2 and all(l["score"] == min(l["others"].values()) for l in checks)
    base, best = load_file(tmp_path / "base/model.safetensors"), load_file(tmp_path / "out/best/model.safetensors")
    assert base.keys() == best.keys() and any((base[k].float() - best[k].float()).abs().max() > 1e-3 for k in base)


def test_blending_gives_back_what_learns():
    torch = pytest.importorskip("torch")
    from ghag.train import Blend

    p = [torch.nn.Parameter(torch.zeros(3))]
    b = Blend(p, 20)
    for step in range(1, 401):
        with torch.no_grad():
            p[0] += 0.01
        b.look(step)
    assert 3.7 < b.mean[0][0] < 3.95  # behind the 4.0 of now
    was = b.learning()
    b.put(0.5)
    assert torch.allclose(p[0], b.mean[0] / 2)
    b.put(0.0)
    assert torch.equal(p[0], torch.zeros(3))
    b.back(was)
    assert torch.allclose(p[0], torch.full((3,), 4.0))


def test_it_finds_the_largest_batch_first(small):
    assert small("-m", "ghag.train", "--config", "config.json", "--probe").split()[-1] == "12"
    assert small("-m", "ghag.train", "--config", "config.json", "--probe", "--set", "freeze_layers=1").split()[-1] == "12"


def test_cutting_and_measuring_run_on_the_same_files(small, tmp_path):
    """The two other programs of a GPU session, as it calls them."""
    for k in (1, 2):
        small("-m", "ghag.align", "--model", "base", "--part", f"{k}/2", "--manifest", "train.jsonl", "--manifest", "dev.jsonl", "--out", f"cut-{k}",
              "--clips", "cut", "--max-seconds", "1", "--target-seconds", "0.5", "--min-prob", "0")
    got = [json.loads(l) for k in (1, 2) for l in open(tmp_path / f"cut-{k}/dev.jsonl")]
    short = [r for r in map(json.loads, open(tmp_path / "dev.jsonl")) if r["duration"] <= 1]
    assert {r["audio"] for r in short} == {r["audio"] for r in got if ".bin#" in r["audio"]}
    assert (tmp_path / "cut-2/train.jsonl").exists() and all(Path(r["audio"]).exists() for r in got if ".bin#" not in r["audio"])
    for more in ([], ["--memory"]):
        small("-m", "ghag.evaluate", "--model", "base", "--manifest", "dev.jsonl", "--per-source", "5", "--scenes", "clean,phone", *more, "--out", "e.json")
        table = json.loads((tmp_path / "e.json").read_text())["table"]
        assert {(r["scene"], r["source"]) for r in table} == {("clean", "read"), ("phone", "read")} and all(r["wer"] > 0 for r in table)


def test_some_clips_go_on_in_another_language():
    import random

    from ghag.train import join_languages

    rows = [dict(audio=f"{l}{i}", text=l, lang=l, duration=5.0) for l in ("ps", "fa", "en") for i in range(200)]
    assert join_languages(rows, 0, 20, random.Random(0)) is rows
    out = join_languages(rows, 0.2, 20, random.Random(0))
    two = [r for r in out if "then" in r]
    assert len(out) == 600 and 80 < len(two) < 160
    assert all(len(set(r["text"].split())) == 2 and r["duration"] == 10.4 and r["audio"][:2] == r["text"][:2] for r in two)
    assert join_languages(rows, 0.5, 8, random.Random(0)) == rows  # two would be too long

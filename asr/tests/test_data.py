import csv
import random

import pytest

from ghag.data import Writer, add_folder, cap_repeats, cv_split, folder_pairs, separate
from ghag.train import balance, load_config, lr_factor, make_batches


def tsv(path, rows):
    with open(path, "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, ["client_id", "path", "sentence"], delimiter="\t")
        w.writeheader()
        w.writerows(dict(zip(w.fieldnames, r)) for r in rows)


def test_training_never_shares_a_voice_or_sentence_with_the_tests(tmp_path):
    test, dev = [("s1", "a.mp3", "ښه ورځ.")], [("s2", "b.mp3", "سلام")]
    rest = [
        ("s3", "c.mp3", "ښه ورځ"),  # test sentence, other voice
        ("s1", "d.mp3", "بله خبره"),  # test voice, other sentence
        ("s3", "e.mp3", "زه ځم"),
        ("s4", "f.mp3", "زه ځم"),
    ]
    tsv(tmp_path / "test.tsv", test)
    tsv(tmp_path / "dev.tsv", dev)
    tsv(tmp_path / "validated.tsv", test + dev + rest)
    got = {k: v[0] for k, v in cv_split(tmp_path, "ps").items()}
    assert got == {"a.mp3": "test", "b.mp3": "dev", "e.mp3": "train", "f.mp3": "train"}


def test_writer_drops_and_counts(tmp_path):
    w = Writer(tmp_path)
    for raw, dur in (("ښه ورځ", 1.0), ("۱۲ کسان", 1.0), ("ښه", 0.1), ("ښه " * 40, 1.0)):
        w.add("x.wav", dur, raw, "ps", "s", "train", None, "CC0")
    assert len(w.rows) == 1
    assert w.dropped == {"s/ps: digits": 1, "s/ps: length": 1, "s/ps: too fast": 1}


def rows(lang, n, sec=5.0):
    return [dict(lang=lang, duration=sec + i % 7, text=f"{lang}{i}", split="train") for i in range(n)]


def test_cap_repeats():
    r = [dict(lang="ps", text="x", split="train")] * 5 + [dict(lang="ps", text="x", split="test")] * 3
    assert len(cap_repeats(r, 2)) == 5


def test_balance_reaches_the_shares():
    out = balance(rows("ps", 700) + rows("fa", 3000), {"ps": 0.8, "fa": 0.2}, random.Random(0))
    h = {l: sum(r["duration"] for r in out if r["lang"] == l) for l in ("ps", "fa")}
    assert h["fa"] / (h["ps"] + h["fa"]) == pytest.approx(0.2, abs=0.01)
    with pytest.raises(ValueError):
        balance(rows("fa", 5), {"ps": 1.0}, random.Random(0))


def test_batches_keep_every_clip_and_the_size_limit():
    data = rows("ps", 500)
    batches = make_batches(data, 60, random.Random(0))
    assert sorted(r["text"] for b in batches for r in b) == sorted(r["text"] for r in data)
    assert max(max(r["duration"] for r in b) * len(b) for b in batches) <= 60


def test_schedule_and_config():
    assert lr_factor(0, 10, 100) == 0.1 and lr_factor(10, 10, 100) == 1.0
    assert lr_factor(100, 10, 100) == pytest.approx(0.02)
    assert load_config(None, ["lr=1e-4", "out=x"]).lr == 1e-4
    with pytest.raises(SystemExit):
        load_config(None, ["learning_rate=1"])


def clip(path, sec=1.0):
    import numpy as np
    import soundfile as sf

    path.parent.mkdir(parents=True, exist_ok=True)
    sf.write(str(path), np.zeros(int(16000 * sec), "float32"), 16000)


def test_separate_works_across_sources():
    def r(source, split, name, text):
        return dict(source=source, split=split, audio=f"/x/{source}/{name}", text=text, lang="ps")

    rows = [
        r("cv22", "test", "a.mp3", "ښه"),
        r("cv28", "train", "a.mp3", "ښه ورځ"),  # same recording
        r("vlog", "train", "b.wav", "ښه"),  # same sentence
        r("vlog", "train", "c.wav", "زه"),
        r("cv22", "unchecked", "d.mp3", "ښه"),
    ]
    assert [x["audio"] for x in separate(rows)] == ["/x/cv22/a.mp3", "/x/vlog/c.wav"]


def test_folder_with_a_table(tmp_path):
    clip(tmp_path / "audio/one.flac")
    clip(tmp_path / "audio/two.flac")
    (tmp_path / "meta.csv").write_text(
        "id,file,source_title,transcript\n1,audio/one.flac,د ښې ورځې اوږد عنوان,\"ښه، ورځ\"\n2,audio/two.flac,د ښې ورځې اوږد عنوان,زه ځم\n",
        encoding="utf-8")
    assert {p.name: t for p, t in folder_pairs(tmp_path, "ps")} == {"one.flac": "ښه، ورځ", "two.flac": "زه ځم"}


def test_folder_with_text_files_and_with_nothing(tmp_path):
    clip(tmp_path / "a/x.wav")
    with pytest.raises(ValueError):
        folder_pairs(tmp_path, "ps")
    (tmp_path / "a/x.txt").write_text("سلام", encoding="utf-8")
    w = Writer(tmp_path)
    add_folder(w, tmp_path, "tv", "ps", {"train", "dev", "test"}, None)
    assert [(r["text"], r["duration"], r["source"]) for r in w.rows] == [("سلام", 1.0, "tv")]


def test_a_video_without_sound_costs_only_itself(tmp_path):
    import json as j

    import numpy as np
    import soundfile as sf

    from ghag import data as d

    root = tmp_path / "in"
    root.mkdir()
    sf.write(root / "good.wav", np.zeros(32000, np.float32) + 0.1, 16000)
    (root / "mute.webm").write_bytes(b"no sound in here")
    texts = {"good.wav": "دا\u2028ښه دی", "mute.webm": "دا نه اورېدل کېږي"}
    (root / "t.jsonl").write_text("".join(j.dumps(dict(file=k, text=v), ensure_ascii=False) + "\n" for k, v in texts.items()), encoding="utf-8")
    w = d.Writer(tmp_path / "out")
    d.add_folder(w, root, "av", "ps", {"train", "dev", "test"}, None)
    assert len(w.rows) == 1 and w.dropped["av/ps: no sound"] == 1

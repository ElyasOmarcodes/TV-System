import json
import os
import subprocess
import sys
from pathlib import Path

import numpy as np
import pytest

import tiny
from tiny import clips
from ghag.packs import write_pack

pytest.importorskip("jax")
pytest.importorskip("safetensors")


def test_a_whole_training_on_two_pretend_chips(tmp_path):
    """From speech to a finished, measured model, as on Kaggle. More speech and more tests arrive while it runs."""
    tiny.base(tmp_path / "base")
    for i, (name, n, source) in enumerate((("packs/a", 80, "cv26"), ("dev", 20, "read"), ("late/train", 40, "talk"), ("late/dev", 10, "talk"))):
        write_pack(tmp_path / name, clips(n, i), frozenset(), "ps", source, "x")
    (tmp_path / "late").rename(tmp_path / "coming")
    (tmp_path / "test.jsonl").write_bytes((tmp_path / "dev.jsonl").read_bytes())
    settings = dict(base="base", out="out", packs=["packs/*.jsonl", "late/train.jsonl"], dev=["dev.jsonl", "late/dev.jsonl"], test=["test.jsonl"],
                    workers=1, chip_seconds=[8], max_seconds=3.5, max_steps=24, log_every=6, warmup=4, lr=0.004, augment=False, dropout=0.0,
                    layerdrop=0.05, ema=0.9, scenes=["clean", "phone"], test_clips=6, max_hours=0.2)
    (tmp_path / "config.json").write_text(json.dumps(settings))
    env = os.environ | dict(JAX_PLATFORMS="cpu", XLA_FLAGS="--xla_force_host_platform_device_count=2", PYTHONPATH=str(Path(__file__).parents[1]))
    run = subprocess.Popen([sys.executable, "-u", "-m", "ghag.tpu", "--config", "config.json"], cwd=tmp_path, env=env, text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    said = []
    for line in run.stdout:
        said.append(line)
        if "'step': 0" in line:
            for f in ("train", "dev"):  # the clips lie where they were written
                listing = tmp_path / f"coming/{f}.jsonl"
                listing.write_text(listing.read_text(encoding="utf-8").replace("/late/", "/coming/"), encoding="utf-8")
            (tmp_path / "late").symlink_to(tmp_path / "coming")
    assert run.wait() == 0, "".join(said)[-4000:]
    log = [json.loads(l) for l in open(tmp_path / "out/log.jsonl")]
    losses = [l["loss"] for l in log if "loss" in l]
    assert np.isfinite(losses).all() and losses[-1] < 0.7 * losses[0], losses
    assert log[0]["step"] == 0 and set(log[0]["dev"]) == {"ps/read"}
    assert log[-1]["step"] == 24 and set(log[-1]["dev"]) == {"ps/read", "ps/talk"}
    assert {"config.json", "tokenizer.json", "model.safetensors"} <= {f.name for f in (tmp_path / "out/best").iterdir()}
    report = json.loads((tmp_path / "out/report.json").read_text())
    assert set(report) == {f"{s}/{m}/{h}" for s in ("clean", "phone") for m in ("before", "ours") for h in ("letters", "words")}


def test_only_real_lack_of_memory_makes_it_try_smaller():
    from ghag.tpu import cosine, full

    assert full(RuntimeError("RESOURCE_EXHAUSTED: Ran out of memory in memory space HBM. Used 17.5G of 15.75G"))
    assert not full(RuntimeError("INVALID_ARGUMENT: shapes differ"))
    assert cosine(0) == 1 and cosine(1) == cosine(2) == 0.02

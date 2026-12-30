import json
import subprocess
from types import SimpleNamespace

from ghag import compare as C


def test_the_best_is_on_top_and_a_missing_source_does_not_matter():
    out = C.lines({"a": {"fleurs": 30.0, "omni-pbt": 40.0}, "b": {"fleurs": 20.0}})
    assert out[4].endswith("b") and out[5].endswith("a") and "35.0" in out[5]


def test_a_model_that_fails_is_left_out(tmp_path, monkeypatch):
    asked = []

    def run(cmd, **k):
        asked.append(cmd)
        if "bad" not in cmd:
            with open(cmd[cmd.index("--out") + 1], "w") as f:
                json.dump(dict(table=[dict(source="fleurs", wer=12.5)]), f)
        return SimpleNamespace(returncode=int("bad" in cmd))

    monkeypatch.setattr(subprocess, "run", run)
    assert C.measure("x", "bad", tmp_path / "t.jsonl", tmp_path, 5) is None
    assert C.measure("y", "good", tmp_path / "t.jsonl", tmp_path, 5, "--memory") == {"fleurs": 12.5}
    assert asked[1][-1] == "--memory"

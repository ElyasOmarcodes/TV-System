import json
import sys
import types
from pathlib import Path

import pytest

from ghag import publish

ROW = dict(cer=1, clips=200, words=9, rtf=0.1)
BASE = [dict(scene=s, lang="ps", source=x, wer=w, **ROW) for s, x, w in (("clean", "cv22", 42.0), ("clean", "fleurs", 50.0), ("music", "cv22", 60.0), ("music", "fleurs", 70.0))]
OURS = [dict(r, wer=r["wer"] - 10) for r in BASE] + [dict(scene="clean", lang="en", source="fleurs", wer=28.0, **ROW)]


def test_card_shows_the_measured_numbers():
    from huggingface_hub import ModelCard

    text = publish.card("me/sammaa-300m", "v0.1", "hf-audio/x", 5331, BASE, OURS, "سمّاع")
    assert "# سمّاع\n" in text
    data = ModelCard(text).data
    assert data.pipeline_tag == "automatic-speech-recognition" and data.language == ["ps", "fa", "ar", "en"]
    assert {(e.dataset_name, e.metric_value) for e in data.eval_results} >= {("FLEURS (en)", 28.0), ("Common Voice 22 (ps)", 32.0)}
    assert "| Pashto | Common Voice 22 | 200 | 42.0 | **32.0** |" in text
    assert "| Over music | 65.0 | **55.0** |" in text
    assert "| English | FLEURS | 200 | – | **28.0** |" in text and "5,331 steps" in text


def test_page_gets_the_best_model_and_a_version(monkeypatch):
    done = {}

    class Api:
        def create_repo(self, repo, private, exist_ok):
            done["private"] = private

        def list_repo_refs(self, repo):
            return types.SimpleNamespace(tags=[types.SimpleNamespace(name="v0.1")])

        def upload_folder(self, repo_id, folder_path, commit_message):
            done["files"] = sorted(p.name for p in Path(folder_path).iterdir())

        def create_tag(self, repo, tag):
            done["tag"] = tag

    def snapshot(repo, local_dir, allow_patterns):
        d = Path(local_dir)
        (d / "best").mkdir(parents=True)
        (d / "best" / "model.safetensors").touch()
        (d / "log.jsonl").write_text(json.dumps(dict(step=7)) + "\n")
        return local_dir

    monkeypatch.setitem(sys.modules, "huggingface_hub", types.SimpleNamespace(HfApi=Api, snapshot_download=snapshot))
    with pytest.raises(SystemExit, match="already has v0.1"):
        publish.main(["--run", "me/run", "--to", "me/page", "--version", "v0.1"])
    publish.main(["--run", "me/run", "--to", "me/page", "--version", "v0.2"])
    assert done == dict(private=True, files=["README.md", "model.safetensors"], tag="v0.2")

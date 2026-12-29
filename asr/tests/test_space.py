import subprocess
import sys
from types import SimpleNamespace

import pytest

from ghag import space


def test_the_space_has_every_module_it_needs(tmp_path):
    folder = space.gather(tmp_path / "space")
    assert {"app.py", "README.md", "requirements.txt", "sample.flac", "ghag"} <= {f.name for f in folder.iterdir()}
    used = "from ghag import models, hear, captions, audio; print(models.__file__)"
    got = subprocess.run([sys.executable, "-c", used], cwd=folder, capture_output=True, text=True)
    assert got.returncode == 0, got.stderr
    assert str(folder) in got.stdout


def test_the_class_has_every_module_it_needs(tmp_path):
    folder = space.gather(tmp_path / "class", "class")
    used = "from ghag import classroom, serving, radio; print(classroom.for_test(dict(kind='radio', piece='air/a/b.ogg')), classroom.tongue('سلام څنګه یې'), radio.__file__)"
    got = subprocess.run([sys.executable, "-c", used], cwd=folder, capture_output=True, text=True)
    assert got.returncode == 0, got.stderr
    assert str(folder) in got.stdout and " ps " in got.stdout


def test_the_class_is_made_once_and_keeps_what_it_has():
    pytest.importorskip("huggingface_hub", "2.8")
    there, sent = [], []
    api = SimpleNamespace(create_bucket=lambda *a, **k: sent.append((a, k)), list_bucket_tree=lambda b: [SimpleNamespace(path=p) for p in there],
                          batch_bucket_files=lambda b, add: there.extend(name for _, name in add), repo_exists=lambda *a, **k: False)
    volumes = space.class_volumes(api, "u/run")
    assert [(v.type, v.source, v.mount_path, v.read_only) for v in volumes] == [("bucket", "u/ghag-class", "/data", False), ("model", "u/run", "/ghag", True)]
    assert sent[0][1]["private"] is True and there == ["class.json"]
    space.class_volumes(api, "u/run")
    assert there == ["class.json"]


def test_another_space_of_the_user_is_left_alone():
    api = SimpleNamespace(list_repo_files=lambda *a, **k: ["app.py"])
    with pytest.raises(SystemExit, match="another Space"):
        space.create(api, "u/run", "u/mine", "zero-a10g", False)


def stages(*seen):
    left = list(seen)

    def runtime(_):
        now = left.pop(0)
        if isinstance(now, Exception):
            raise now
        return SimpleNamespace(stage=now[0], raw=dict(sha=now[1]))

    return SimpleNamespace(get_space_runtime=runtime)


def test_waiting_ends_with_the_new_version_and_not_the_old_one():
    told = []
    api = stages(("RUNNING", "old"), ("RUNNING_BUILDING", "old"), OSError("no network"), ("RUNNING", "old"), ("RUNNING", "new"))
    assert space.wait(api, "u/s", "new", every=0, tell=told.append) == "RUNNING"
    assert len(told) == 4


def test_waiting_ends_with_a_failure():
    assert space.wait(stages(("BUILDING", None), ("BUILD_ERROR", None)), "u/s", "new", every=0, tell=lambda s: None) == "BUILD_ERROR"


def test_a_read_token_replaces_the_mounted_model():
    pytest.importorskip("huggingface_hub", "2.8")
    asked = []

    def note(name, answer=None):
        return lambda *a, **k: asked.append((name, a, k)) or answer

    now = SimpleNamespace(hardware=None, requested_hardware="zero-a10g", volumes=[SimpleNamespace(source="u/run")])
    api = SimpleNamespace(
        list_repo_files=lambda *a, **k: ["ghag/hear.py"], create_repo=note("create"), get_space_runtime=lambda _: now,
        request_space_hardware=note("hardware"), set_space_volumes=note("volumes"), add_space_secret=note("secret"),
        add_space_variable=note("name"))
    space.create(api, "u/run", "u/s", "zero-a10g", False)
    assert [name for name, *_ in asked] == ["create", "name"]
    assert asked[1][1] == ("u/s", "MODEL_REPO", "u/run")
    assert asked[0][2]["private"] is True and asked[0][2]["space_volumes"][0].source == "u/run"
    asked.clear()
    space.create(api, "u/run", "u/s", "zero-a10g", False, read_token="hf_read")
    assert [(name, a) for name, a, _ in asked[2:]] == [("volumes", ("u/s", [])), ("secret", ("u/s", "HF_TOKEN", "hf_read"))]
    assert asked[0][2]["space_volumes"] is None

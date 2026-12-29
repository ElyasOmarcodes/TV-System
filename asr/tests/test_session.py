import argparse
import importlib
import json
import shlex
import sys
import time
from types import SimpleNamespace

import pytest

from ghag import session as S
from ghag.data import small_sets

PY = sys.executable


class Hub:
    """Hugging Face, as far as a session needs it."""

    def __init__(self, fail=0):
        self.files, self.fail, self.sent, self.dates = {}, fail, [], {}

    def whoami(self):
        return dict(name="user")

    def create_repo(self, *a, **k):
        assert k["private"] is True

    def file_exists(self, repo, name):
        return name in self.files

    def get_paths_info(self, repo, paths, expand):
        return [SimpleNamespace(last_commit=SimpleNamespace(date=self.dates.get(repo, 0)))]

    def super_squash_history(self, repo_id):
        self.squashed = repo_id

    def upload_file(self, path_or_fileobj, path_in_repo, **k):
        self.files[path_in_repo] = path_or_fileobj

    def upload_folder(self, folder_path, path_in_repo, **k):
        if self.fail:
            self.fail -= 1
            raise OSError("no network")
        self.sent.append(str(folder_path))
        for f in folder_path.iterdir():
            self.files[f"{path_in_repo}/{f.name}"] = f.read_bytes()


@pytest.fixture()
def session(tmp_path, monkeypatch):
    monkeypatch.setattr(S.time, "sleep", lambda s, real=time.sleep: real(min(s, 0.02)))
    return S.Session("tpu", 8.6, Hub(), tmp_path)


def fake_training(out, ok=True, best=True):
    code = f"""
import json, pathlib, sys, time
out = pathlib.Path({str(out)!r}); (out / 'best').mkdir(parents=True)
log = open(out / 'log.jsonl', 'w'); log.write(json.dumps(dict(step=0, hours=0.1, score=24.0)) + chr(10))
log.write(json.dumps(dict(step=1, hours=0.2, loss=0.9, speed=900)) + chr(10)); log.flush()
print('training'); time.sleep(0.3)
if {best}: (out / 'best/model.safetensors').write_text({str(out)!r})
if not {ok}: sys.exit('RESOURCE_EXHAUSTED')
log.write(json.dumps(dict(step=9, hours=8.0, score=15.5)) + chr(10))
"""
    path = out.parent / f"{out.name}.py"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(code)
    return f"{PY} {path}"


def test_mozilla_waits_for_the_first_step_and_the_best_model_is_saved(session, capsys):
    asked = []

    def later():
        asked.append(time.time())
        return [session.program("mozilla", f"{PY} -c 'print(1)'")]

    beside = [session.program("packs", f"{PY} -c 'print(\"WARNING: a pack failed\")'")]
    assert session.train(lambda n, again: fake_training(session.out), beside, on_first_step=later, every=0.01)
    session.finish()
    assert len(asked) == 1 and len(beside) == 2
    assert session.api.files["best/model.safetensors"] == str(session.work / "out/1").encode()
    assert {"logs/log.jsonl", "logs/train1.log", "logs/packs.log"} <= session.api.files.keys()
    said = capsys.readouterr().out
    assert "WARNING: a pack failed" in said and "900 x real time" in said
    assert "  step      0   0.1 h   24.0" in said and "  step      9   8.0 h   15.5" in said


def test_a_broken_training_goes_on_from_its_best_model(session):
    seen = []

    def command(attempt, again):
        seen.append((attempt, again))
        return fake_training(session.out, ok=attempt == 3, best=attempt != 1)

    assert session.train(command, [], every=0.01)
    assert seen == [(1, None), (2, None), (3, str(session.work / "out/2/best"))]
    session.finish()
    assert session.api.files["best/model.safetensors"].decode().endswith("out/3")


def test_a_wrong_key_is_told_and_a_busy_server_asked_again(tmp_path, monkeypatch):
    class Refusing(Hub):
        def __init__(self, *codes):
            super().__init__()
            self.codes = list(codes)

        def whoami(self):
            if self.codes:
                e = OSError("no")
                e.response = SimpleNamespace(status_code=self.codes.pop(0))
                raise e
            return super().whoami()

    monkeypatch.setattr(S.time, "sleep", lambda s: None)
    assert S.own_repo(Refusing(429, 500), "x") == "user/x"
    for code, word in ((401, "ناسم"), (403, "Write"), (429, "ساعت")):
        with pytest.raises(SystemExit, match=word):
            S.own_repo(Refusing(*[code] * 9), "x")


def test_it_gives_up_when_the_time_is_nearly_over(session, capsys):
    session.started = time.time() - 8.2 * 3600
    assert not session.train(lambda n, again: f"{PY} -c 'raise SystemExit(3)'", [], every=0.01)
    capsys.readouterr()
    session.finish()
    assert "best/model.safetensors" not in session.api.files and "logs/train1.log" in session.api.files
    assert "=====" not in capsys.readouterr().out  # an empty table would only hide the reason


def test_a_lost_network_does_not_lose_the_model(session):
    session.api.fail = 2
    session.train(lambda n, again: fake_training(session.out), [], every=0.01, upload_minutes=0)
    session.finish()
    assert "best/model.safetensors" in session.api.files


def test_a_failed_download_is_tried_again(session, tmp_path, monkeypatch):
    now = [time.time()]
    monkeypatch.setattr(S.time, "time", lambda: now.__setitem__(0, now[0] + 1) or now[0])  # every look at the clock is a second later
    p = session.program("data", f"[ -e {tmp_path}/once ] && echo fine || (touch {tmp_path}/once; exit 1)", tries=2)
    assert S.wait([p], every=0.01)
    q = session.program("never", "echo some reason; exit 1", tries=2)
    assert not S.wait([q], every=0.01) and "some reason" in q.tail()


def test_the_report_fits_on_a_phone(tmp_path):
    (tmp_path / "report.json").write_text(json.dumps({
        "clean/before/letters": {"score": 24.0, "ps/omni-pbt": 30.0}, "clean/ours/letters": {"score": 17.1, "ps/omni-pbt": 20.0},
        "clean/ours/words": {"score": 14.9, "ps/omni-pbt": 18.0}, "phone/ours/letters": {"score": 30.2}}))
    lines = S.summary(tmp_path)
    assert "  clean         24.0    17.1     14.9" in lines and "  phone            -    30.2        -" in lines
    assert lines[lines.index("  clean/ours/words:") + 1] == "    ps/omni-pbt           18.0" and max(map(len, lines)) <= 60


def test_the_roomiest_place_wins_unless_the_disk_is_big_enough(monkeypatch):
    free, memory = {"/tmp": 60e9, "/dev/shm": 160e9}, [200.0]
    monkeypatch.setattr(S.os.path, "isdir", lambda p: p in free)
    monkeypatch.setattr(S.os, "access", lambda p, how: True)
    monkeypatch.setattr(S.shutil, "disk_usage", lambda p: SimpleNamespace(free=free[p]))
    monkeypatch.setattr(S, "memory_free", lambda: memory[0])
    assert str(S.roomiest()) == "/dev/shm"
    free["/tmp"] = 2700e9
    assert str(S.roomiest()) == "/tmp"
    memory[0] = 380.0  # a TPU's machine: Kaggle would end us for the disk it shows
    assert str(S.roomiest()) == "/dev/shm"
    free["/dev/shm"] = 15e9
    assert str(S.roomiest()) == "/tmp"


class Understood(Exception):
    pass


def understood(cmd: str, monkeypatch):
    """The settings a program would start with; fails like the program would when it does not know one."""
    words = shlex.split(cmd)
    module = importlib.import_module(words[words.index("-m") + 1])

    def parsed(self, args=None, namespace=None):
        got, unknown = self.parse_known_args(args, namespace)
        assert not unknown, (cmd, unknown)
        raise Understood(got)

    with monkeypatch.context() as m:
        m.setattr(argparse.ArgumentParser, "parse_args", parsed)
        with pytest.raises(Understood) as e:
            module.main(words[words.index("-m") + 2 :])
    got = e.value.args[0]
    return module.load_config(got.config, got.set) if hasattr(module, "load_config") else got


@pytest.mark.parametrize("kind, ours", [("tpu", True), ("big", False), ("gpu", False), ("gpu", True)])
def test_every_program_understands_its_command(kind, ours, session, monkeypatch):
    """The first real run costs hours of a weekly quota, so no wrong option may wait there."""
    asked = {}

    class Pretend:
        def __init__(self, name, cmd, folder, tries=1, env=None):
            asked[name], self.name, self.cmd = understood(cmd, monkeypatch), name, cmd
            self.process = SimpleNamespace(terminate=lambda: None)
            if name.startswith("train"):
                (session.out / "best").mkdir(parents=True)
                (session.out / "log.jsonl").write_text(json.dumps(dict(step=1, hours=0.1, loss=1.0)))
                self.states = ["running", "running", "done"]
            else:
                self.states = ["done"]
            if name == "class":
                (session.data / "class-packs").mkdir()
                (session.data / "class-packs/class-p1-ps.jsonl").touch()
                (session.data / "class").mkdir()
                (session.data / "class/test.jsonl").write_text('{"text": "taught"}\n')
            if name == "radio":
                (session.data / "radio-packs").mkdir()
                (session.data / "radio-packs/radio-a.jsonl").touch()
            if name.startswith("cut"):
                (session.data / name.replace("cut", "cut-")).mkdir(parents=True)
                (session.data / name.replace("cut", "cut-") / "train.jsonl").touch()

        def look(self, everything=False):
            return self.states.pop(0) if len(self.states) > 1 else self.states[0]

        def tail(self, n=25):
            return "36 s per batch fit (14.1 GB)\n36"

    monkeypatch.setattr(S, "Program", Pretend)
    monkeypatch.setattr(S, "chips", lambda: "tpu 8 0.9.0")
    monkeypatch.setattr(S.subprocess, "run", lambda *a, **k: SimpleNamespace(stdout="GPU 0: T4\nGPU 1: T4\n"))
    monkeypatch.setattr(S.Session, "model", lambda self, base: (str(session.work / "base"), ours))
    monkeypatch.setitem(sys.modules, "huggingface_hub", SimpleNamespace(snapshot_download=lambda *a, **k: "like"))
    monkeypatch.setenv("MDC_API_KEY", "x")
    monkeypatch.setattr(session.api, "repo_exists", lambda repo, repo_type: repo == "user/ghag-radio", raising=False)
    monkeypatch.setattr(session.api, "list_bucket_tree", lambda bucket, prefix, recursive: iter([1] if (bucket, prefix) == ("user/ghag-class", "orders") else []), raising=False)
    (session.data / "fleurs").mkdir(parents=True)
    (session.data / "fleurs/dev.jsonl").write_text(json.dumps(dict(text="ښه", split="dev", lang="ps", source="fleurs", audio="a", duration=1)))
    session.big = kind == "big"
    getattr(S, kind.replace("big", "tpu"))(session)
    if kind != "gpu":
        assert set(asked) - {"base"} == {"fleurs", "omni", "cv22", "packs", "mozilla", "radio", "class", "train1"}
        assert asked["class"].packs == asked["packs"].out  # which the TPU reads while it trains
        assert list(asked).index("packs") > max(list(asked).index(k) for k in ("fleurs", "omni", "cv22"))  # which hold the tests
        assert asked["packs"].most == 28 and asked["packs"].within == session.work
        cfg = asked["train1"]
        assert 7.5 < cfg.max_hours < 8.6 and cfg.packs[0].endswith("packs/*.jsonl") and cfg.chip_seconds[0] == (160 if session.big else 240)
        assert cfg.base.endswith("base3b" if session.big else "base")
        assert asked["mozilla"].sources == "" and asked["mozilla"].mozilla.count(",") == 3
    else:
        air = {"radio", "radio1", "radio2"} if ours else set()  # the open model does not know Pashto well enough to write it down
        assert set(asked) - air == {"fleurs", "omni", "cv22", "mozilla", "packs", "class", "probe", "cut1", "cut2", "train1", "test-letters", "test-words"}
        if ours:
            assert air < set(asked) and [asked[k].part for k in ("radio1", "radio2")] == ["1/2", "2/2"]
            assert asked["radio1"].minutes == 100 and len(asked["radio1"].second) == 2 and len(asked["radio"].held) == 2
            assert sum("/radio-packs/" in p for p in asked["train1"].train) == 3
        assert asked["train1"].batch_seconds == 36 and asked["train1"].accumulate == 8 and asked["train1"].base.endswith("base")
        assert [asked[k].part for k in ("cut1", "cut2")] == ["1/2", "2/2"] and asked["test-words"].memory
        assert (asked["packs"].cv26, asked["packs"].cv24) == ((None, 25) if ours else ("web", 0))
        assert sum("/cut-1/" in p for p in asked["train1"].train) == sum("/class-packs/" in p for p in asked["train1"].train) == 3
        assert '"taught"' in (session.data / "test.jsonl").read_text()
    assert asked["class"].bucket == "user/ghag-class" and len(asked["class"].held) >= 1
    S.tell_class(session)
    assert asked["class-end"].log == session.out / "log.jsonl" and asked["class-end"].out == asked["class"].out
    assert len(small_sets(set(asked["mozilla"].mozilla.split(",")))) == (2 if kind == "gpu" else 4)  # Mozilla's free plan: seven a day


def test_without_the_big_model_it_goes_on_with_the_smaller(session, monkeypatch):
    monkeypatch.setitem(sys.modules, "huggingface_hub", SimpleNamespace(snapshot_download=lambda *a, **k: str(k["local_dir"])))
    monkeypatch.setattr(S, "PY", "false")
    now = [time.time()]
    monkeypatch.setattr(S.time, "time", lambda: now.__setitem__(0, now[0] + 1) or now[0])
    session.api.file_exists = lambda repo, name: repo.endswith("1b-gpu")
    session.big = True
    base, ours = session.big_model()
    assert ours and base.endswith("ours/best") and session.repo.endswith("ghag-ps-1b-gpu")


def test_both_machines_train_one_model_and_never_at_once(session, monkeypatch, tmp_path):
    monkeypatch.setitem(sys.modules, "huggingface_hub", SimpleNamespace(snapshot_download=lambda repo, **k: f"/x/{repo}"))
    assert session.model("open") == ("/x/open", False)
    hub = session.api
    other = S.Session("gpu", 11, hub, tmp_path / "gpu")
    assert other.repo == session.repo

    def download(repo, name, local_dir, **k):
        local_dir.mkdir(parents=True, exist_ok=True)
        (local_dir / "m").write_bytes(hub.files[name])
        return local_dir / "m"

    hub.hf_hub_download = download
    session.over.set()  # no thread beside the test
    session.claim()
    session.claim()  # the same machine may begin again
    with pytest.raises(SystemExit, match="TPU"):
        other.claim()
    session.mark(time.time() - S.STALE - 1)  # it was ended without a word
    other.over.set()
    other.claim()
    other.release()
    session.claim()
    hub.files["best/model.safetensors"] = b"1"
    assert session.model("open") == other.model("open") == (f"/x/{session.repo}/best", True)


def test_joining_keeps_a_text_with_odd_line_marks(tmp_path):
    (tmp_path / "omni").mkdir()
    row = dict(text="ښه ورځ", raw="ښه\u2028ورځ\x85", split="dev", lang="ps", source="omni", audio="a", duration=1)
    (tmp_path / "omni/dev.jsonl").write_text(json.dumps(row, ensure_ascii=False) + "\n", encoding="utf-8")
    assert S.join(tmp_path) == dict(train=0, dev=1, test=0)
    assert S.join(tmp_path)["dev"] == 1


def test_what_takes_too_long_is_given_up(session, capsys):
    p = session.program("videos", f"exec {PY} -c 'import time; time.sleep(60)'")
    assert not S.wait([p], every=0.01, minutes=0.002)
    assert p.process.wait(5) and "going on without videos" in capsys.readouterr().out


def test_writing_down_radio_leaves_the_training_alone(session, monkeypatch):
    """The TPU may train meanwhile: nothing is claimed, trained or uploaded."""
    asked = {}

    class Pretend:
        def __init__(self, name, cmd, folder, tries=1, env=None):
            asked[name], self.name = (understood(cmd, monkeypatch), env), name

        def look(self, everything=False):
            return "done"

    monkeypatch.setattr(S, "Program", Pretend)
    monkeypatch.setattr(S.subprocess, "run", lambda *a, **k: SimpleNamespace(stdout="GPU 0: T4\nGPU 1: T4\n"))
    monkeypatch.setattr(S.Session, "model", lambda self, base: pytest.fail("our own model must not write"))
    monkeypatch.setattr(S.Session, "mark", lambda self, at: pytest.fail("this is not a training"))
    monkeypatch.setattr(session.api, "repo_exists", lambda repo, repo_type: True, raising=False)
    monkeypatch.setitem(sys.modules, "huggingface_hub", SimpleNamespace(HfApi=lambda: session.api))
    monkeypatch.setattr(S, "Session", lambda kind, hours, api, work: (setattr(session, "hours", hours), session)[1])
    monkeypatch.setenv("HF_TOKEN", "x")
    S.main(["hear"])
    assert set(asked) == {"radio1", "radio2"} and asked["radio2"][1] == dict(CUDA_VISIBLE_DEVICES="1")
    assert asked["radio1"][0].model == S.BASE and asked["radio1"][0].into == "drafts" and 200 < asked["radio1"][0].minutes < 225  # with what comes after, under five hours

"""One session on a free Kaggle machine: from nothing to a trained, measured and saved model.

    python -u -m ghag.session tpu      # Accelerator: TPU v5e-8, nine hours at most
    python -u -m ghag.session gpu      # Accelerator: GPU T4 x2, twelve hours at most
    python -u -m ghag.session hear     # Accelerator: GPU T4 x2, only writes down the radio; the TPU may train meanwhile

Needs HF_TOKEN (Write); takes MDC_API_KEY for Mozilla's sets. The notebook only
fetches this code and starts it, so a repair here needs no new notebook.

Preparing runs beside the training wherever it can. What fails is tried again or
left out with a WARNING; only a machine without its accelerator ends the session.
Both machines train the one model of a billion weights, one after the other, never
at once: a session begins with what the last one left in the private repository
``ghag-ps-1b-gpu`` on Hugging Face, and replaces it when it has become better. With ``--big`` the
TPU trains the open model of three billion weights instead (``ghag-ps-3b``).
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

PY = sys.executable
BASE = "hf-audio/omniasr-ctc-1b-v2"
# One model for both machines: each goes on from what the other has made, and puts its better one in the same place.
REPOS = dict(tpu="ghag-ps-1b-gpu", gpu="ghag-ps-1b-gpu", big="ghag-ps-3b")
MARK = "logs/training.json"  # who trains the model now
STALE = 45 * 60  # a machine that has not said so for this long was ended
CV24_FILES = 80  # some 300 hours: what two T4s hear of Pashto in one session, beside the rest
RADIO = "ghag-radio"  # the private recordings of ``record.py``
CLASS = "ghag-class"  # what people taught in the app, see ``classroom.py``
RADIO_MINUTES = 100  # how long the graphics cards may write down radio in one session
SECONDS = ("ps=whisper:nassimjp/whisper-v1-pashto-turbo", "others=whisper:openai/whisper-large-v3-turbo")  # they must agree with ours, see ``radio.py``
SMALL_BASE = "hf-audio/omniasr-ctc-300m-v2"
NOISE = ("Loading weights", "it/s]", "Fetching ", "UserWarning", "warnings.warn", "FutureWarning", "Warning: You are sending")


def say(*parts):
    print(time.strftime("%H:%M", time.gmtime()), *parts, flush=True)


class Program:
    """Something that runs beside us and writes to a file."""

    def __init__(self, name: str, cmd: str, folder: Path, tries: int = 1, env: dict | None = None):
        self.name, self.cmd, self.tries, self.env = name, cmd, tries, os.environ | (env or {})
        self.path, self.at, self.told, self.rest, self.again = folder / f"{name}.log", 0, False, 30, None
        folder.mkdir(parents=True, exist_ok=True)
        self.path.write_text("")
        self.start()

    def start(self):
        say(f"[{self.name}] $ {self.cmd}")
        self.tries -= 1
        with open(self.path, "a") as f:
            self.process = subprocess.Popen(self.cmd, shell=True, stdout=f, stderr=subprocess.STDOUT, env=self.env)

    def news(self) -> list[str]:
        """Whole lines written since the last call."""
        with open(self.path, encoding="utf-8", errors="replace") as f:
            f.seek(self.at)
            text = f.read()
        whole = text.rfind("\n") + 1
        self.at += len(text[:whole].encode("utf-8", "replace"))
        return [l.split("\r")[-1].rstrip() for l in text[:whole].split("\n")]

    def tail(self, n=25) -> str:
        lines = [l.split("\r")[-1] for l in self.path.read_text(encoding="utf-8", errors="replace").splitlines()]
        return "\n".join([l[:600] for l in lines[-4 * n :] if l.strip() and not any(w in l for w in NOISE)][-n:])

    def look(self, everything=False) -> str:
        """Tells what is new. Returns running, done or failed; a failure is tried again first, after a while."""
        if self.again:
            if time.time() >= self.again:
                self.again = None
                self.start()
            return "running"
        code = self.process.poll()
        for l in self.news():
            if l.strip() and not any(w in l for w in NOISE) and (everything or l.startswith(("WARNING", "Traceback"))):
                say(f"[{self.name}] {l[:600]}")
        if code is None:
            return "running"
        if code and self.tries > 0:
            say(f"[{self.name}] failed with {code}, once more in {self.rest} s. Its last lines:\n{self.tail(8)}")
            self.again, self.rest = time.time() + self.rest, 4 * self.rest
            return "running"
        if not self.told:
            self.told = True
            say(f"[{self.name}] {f'FAILED with {code}' if code else 'done'}" + ("" if everything else f":\n{self.tail(25 if code else 4)}"))
        return "failed" if code else "done"


def wait(programs: list[Program], everything=False, every=5.0, minutes=float("inf")) -> bool:
    """Until all of them have ended; whether all went well. What is not ready after ``minutes`` is given up."""
    end = time.time() + 60 * minutes
    while True:
        states = [p.look(everything) for p in programs]
        if "running" not in states:
            return "failed" not in states
        if time.time() > end:
            for p, state in zip(programs, states):
                if state == "running":
                    say(f"WARNING: going on without {p.name}, it takes too long")
                    p.process.terminate()
            return False
        time.sleep(every)


def memory_free() -> float:
    """GB."""
    try:
        return next(int(l.split()[1]) for l in open("/proc/meminfo") if l.startswith("MemAvailable")) / 1e6
    except (OSError, StopIteration):
        return 0.0


def roomiest(places=("/tmp", "/dev/shm", "/kaggle/temp")) -> Path:
    """The folder with the most room: a disk, or memory that acts as one."""
    free = {}
    for p in places:
        if os.path.isdir(p) and os.access(p, os.W_OK):
            free[p] = shutil.disk_usage(p).free / 1e9
    memory = memory_free()
    say("room:", ", ".join(f"{p} {gb:.0f} GB" for p, gb in free.items()), f"; memory {memory:.0f} GB")
    # Kaggle's disk shows 2,700 GB, but a notebook that uses some 50 of them is ended. The machine of a TPU has memory to spare.
    if free.get(places[1], 0) > 120 and memory > 240:
        return Path(places[1])
    # A disk does not use up the memory, so it wins when it is big enough.
    return Path(places[0] if free.get(places[0], 0) > 130 else max(free, key=free.get))


def own_repo(api, name: str, kind: str = "model") -> str:
    """Our private repository, made if it is new. A wrong key is told at once; a busy server is asked again."""
    for k in range(6):
        try:
            repo = f"{api.whoami()['name']}/{name}"
            api.create_repo(repo, private=True, exist_ok=True, **({"repo_type": kind} if kind != "model" else {}))
            return repo
        except Exception as e:
            code = getattr(getattr(e, "response", None), "status_code", None)
            say(f"WARNING: Hugging Face: {type(e).__name__}: {str(e)[:300]}")
            if code == 401 or "invalid user token" in str(e).lower():
                raise SystemExit("ستاسو HF_TOKEN ناسم دی. په Hugging Face کې نوې کیلي جوړه کړئ او په Kaggle Secrets کې یې بدله کړئ.") from None
            if code == 403:
                raise SystemExit("ستاسو HF_TOKEN د لیکلو اجازه نه لري. په Hugging Face کې د Write ډوله کیلي جوړه کړئ.") from None
            time.sleep(10 * 2**k)
    raise SystemExit("Hugging Face اوس ځواب نه راکوي. یو ساعت وروسته یې بیا وچلوئ.")


class Session:
    def __init__(self, kind: str, hours: float, api, work: Path, big=False):
        self.big = big
        self.kind, self.hours, self.api, self.work = kind, hours, api, work
        self.started = float(os.environ.get("GHAG_STARTED") or time.time())
        self.logs, self.data, self.out = work / "logs", work / "data", work / "out/1"
        self.repo = own_repo(api, REPOS["big" if big else kind])
        self.sent, self.sender, self.lock = 0.0, None, threading.Lock()
        self.over = threading.Event()
        self.bucket: str | None = None  # of the class

    # ------------------------------------------------------------ one at a time
    def claim(self):
        """Ends this session when the other machine trains the same model: two would drift apart, and one's hours be lost."""
        mark = self.marked()
        if mark and mark["machine"] != self.kind and time.time() - mark["at"] < STALE:
            other = mark["machine"].upper()
            raise SystemExit(f"اوس {other} همدا موډل روزي. دوه ماشینونه باید یو ځای یې ونه روزي، نو دا ناسته بندېږي او ساعتونه نه لګوي. "
                             f"چې د {other} ناسته پای ته ورسېده، دا بیا وچلوئ. (که هغه تاسو درولې وي، ۴۵ دقیقې وروسته یې وچلوئ.)")
        self.mark(time.time())

        def go_on():
            while not self.over.wait(15 * 60):
                self.mark(time.time())

        threading.Thread(target=go_on, daemon=True).start()

    def marked(self) -> dict | None:
        try:
            if self.api.file_exists(self.repo, MARK):
                return json.loads(Path(self.api.hf_hub_download(self.repo, MARK, local_dir=self.work / "mark", force_download=True)).read_text())
        except Exception as e:
            say(f"WARNING: who else trains is not known: {type(e).__name__}: {str(e)[:200]}")
        return None

    def mark(self, at: float):
        """``at`` 0: the model is free again."""
        try:
            with self.lock:
                self.api.upload_file(path_or_fileobj=json.dumps(dict(machine=self.kind, at=at)).encode(), path_in_repo=MARK, repo_id=self.repo,
                                     commit_message="who trains")
        except Exception as e:
            say(f"WARNING: {type(e).__name__}: {str(e)[:200]}")

    def release(self):
        self.over.set()
        self.mark(0)

    def left(self) -> float:
        """Hours until this session should be over."""
        return self.hours - (time.time() - self.started) / 3600

    def program(self, name, cmd, tries=1, env=None) -> Program:
        return Program(name, cmd, self.logs, tries, env)

    # ------------------------------------------------------------ the model
    def model(self, base: str) -> tuple[str, bool]:
        """(folder, whether it is ours): our model as the last session left it, whichever machine that was, or the open one to begin with."""
        from huggingface_hub import snapshot_download

        if self.api.file_exists(self.repo, "best/model.safetensors"):
            say(f"going on from {self.repo}")
            return str(Path(snapshot_download(self.repo, allow_patterns=["best/*"], local_dir=self.work / "ours")) / "best"), True
        say(f"beginning with {base}")
        return snapshot_download(base, local_dir=self.work / "base"), False

    def big_model(self) -> tuple[str, bool]:
        """The same for the three billion weights, which come from Meta's own server.

        Without them the TPU goes on with the billion of the graphics cards, so that its hours are not lost.
        """
        from huggingface_hub import snapshot_download

        if self.api.file_exists(self.repo, "best/model.safetensors"):
            return self.model(BASE)
        like = snapshot_download(BASE, local_dir=self.work / "like", allow_patterns=["*.json"])
        folder = self.work / "base3b"
        if wait([self.program("base", f"{PY} -m ghag.bigbase {folder} --like {like}", tries=3)]):
            say("beginning with the open model of three billion weights")
            return str(folder), False
        say("WARNING: the model of three billion weights did not come, going on with the one of a billion")
        self.repo, self.big = own_repo(self.api, REPOS["tpu"]), False
        return self.model(BASE)

    def upload(self, message="training"):
        """The best model and what was written, if there is anything new."""
        best = self.out / "best/model.safetensors"
        changed = best.stat().st_mtime if best.exists() else 0.0
        with self.lock:
            for p in (self.out / "log.jsonl", self.out / "report.json", self.out / "letters.json", self.out / "words.json", *self.logs.glob("*.log")):
                if p.exists():
                    self.api.upload_file(path_or_fileobj=p.read_bytes(), path_in_repo=f"logs/{p.name}", repo_id=self.repo, commit_message=message)
            if changed > self.sent:
                self.api.upload_folder(repo_id=self.repo, folder_path=self.out / "best", path_in_repo="best", commit_message=message)
                self.sent = changed
                # Older versions count against the free 100 GB of a private account.
                self.api.super_squash_history(repo_id=self.repo)
                say(f"[upload] the best model so far is on Hugging Face: {self.repo}")

    def send_soon(self):
        """Uploads beside the training; a failed copy must not end it."""

        def work():
            try:
                self.upload()
            except Exception as e:
                say(f"[upload] WARNING: {type(e).__name__}: {str(e)[:200]}")

        if self.sender is None or not self.sender.is_alive():
            self.sender = threading.Thread(target=work, daemon=True)
            self.sender.start()

    def finish(self):
        if self.sender:
            self.sender.join()
        for k in range(4):
            try:
                self.upload("end of a session")
                break
            except Exception as e:
                say(f"[upload] WARNING: {type(e).__name__}: {str(e)[:300]}")
                time.sleep(20 * 2**k)
        if not (self.out / "log.jsonl").exists():
            return  # it ended before any training; why, is told elsewhere
        for line in summary(self.out):
            print(line)
        ready = self.api.file_exists(self.repo, "best/model.safetensors")
        say("پای. موډل په Hugging Face کې دی: " + self.repo if ready else "پای، خو موډل لا له پیل څخه ښه شوی نه دی. دا لاګ راولېږئ.")

    # ------------------------------------------------------------ following a training
    def train(self, command, beside: list[Program], on_first_step=None, every=5.0, upload_minutes=20.0) -> bool:
        """Runs ``command(attempt, base)``, up to three times. A new attempt goes on from the best model of the last one."""
        base = None
        for attempt in range(1, 4):
            self.out = self.work / f"out/{attempt}"
            trainer = self.program(f"train{attempt}", command(attempt, base))
            sent = time.time()
            while (state := trainer.look(everything=True)) == "running":
                for p in beside:
                    p.look()
                if on_first_step and (self.out / "log.jsonl").exists() and '"loss"' in (self.out / "log.jsonl").read_text():
                    beside += on_first_step()
                    on_first_step = None
                if time.time() - sent > upload_minutes * 60:
                    self.send_soon()
                    sent = time.time()
                time.sleep(every)
            if state == "done":
                return True
            self.send_soon()
            if self.left() < 0.7:
                break
            if (self.out / "best/model.safetensors").exists():
                base = str(self.out / "best")
            time.sleep(20)  # until the machine has let go of its chips
        return False


def summary(out: Path) -> list[str]:
    """The few lines worth sending to somebody."""
    lines, log, report = ["", "=" * 60], out / "log.jsonl", out / "report.json"
    if log.exists():
        rows = [json.loads(l) for l in log.read_text(encoding="utf-8").splitlines() if l.strip()]
        scores = [(r["step"], r["hours"], r["score"]) for r in rows if "score" in r]
        speeds = [r["speed"] for r in rows if "speed" in r]
        lines += ["wrong Pashto words in the dev clips, percent, and what other languages lost:", *(f"  step {s:>6}  {h:4.1f} h  {w:>5}" for s, h, w in scores)]
        if speeds:
            lines.append(f"  speed: {sorted(speeds)[len(speeds) // 2]} x real time")
    if report.exists():
        got = json.loads(report.read_text(encoding="utf-8"))
        lines += ["wrong Pashto words in the test clips, percent:", f"  {'':10}{'before':>8}{'ours':>8}{'+ words':>9}"]
        for scene in dict.fromkeys(k.split("/")[0] for k in got):
            v = [got.get(f"{scene}/{k}", {}).get("score") for k in ("before/letters", "ours/letters", "ours/words")]
            lines.append(f"  {scene:10}" + "".join(f"{'-' if x is None else x:>{n}}" for x, n in zip(v, (8, 8, 9))))
        for k in ("clean/before/letters", "clean/ours/words"):
            if k in got:
                lines += [f"  {k}:"] + [f"    {source:20}{w:>6}" for source, w in got[k].items() if source != "score"]
    return lines + ["=" * 60]


# ---------------------------------------------------------------- the two machines
def open_sets(s: Session) -> list[Program]:
    """One program for each collection, so that a failure of one does not touch the others."""
    return [s.program(k, f"{PY} -m ghag.data --out {s.data}/{k} --sources {k} --splits train,dev,test", tries=3) for k in ("fleurs", "omni", "cv22")]


def mozilla_sets(s: Session, names: str) -> list[Program]:
    """Tried only once: the free plan allows seven downloads a day, for both machines together."""
    if os.environ.get("MDC_API_KEY"):
        return [s.program("mozilla", f"{PY} -m ghag.data --out {s.data}/mozilla --sources '' --splits train,dev,test --mozilla {names}")]
    say("WARNING: no MDC_API_KEY in Secrets, going on without Mozilla's sets")
    return []


def radio(s: Session) -> str | None:
    """The user's recordings of radio, if there are any."""
    repo = f"{s.repo.split('/')[0]}/{RADIO}"
    try:
        return repo if s.api.repo_exists(repo, repo_type="dataset") else None
    except Exception as e:
        say(f"WARNING: no radio: {type(e).__name__}: {str(e)[:200]}")
        return None


def taught(s: Session) -> str | None:
    """The bucket of the class, when its owner has ordered a training."""
    bucket = f"{s.repo.split('/')[0]}/{CLASS}"
    try:
        s.bucket = bucket if any(s.api.list_bucket_tree(bucket, "orders", recursive=True)) else None
    except Exception as e:  # there is no class yet
        say(f"no lessons: {type(e).__name__}: {str(e)[:120]}")
    return s.bucket


def others(persian: int, english: int, neyshekar: int = 11) -> str:
    """Persian, Arabic and English of Mozilla's. Other files of the large collections in every session."""
    at = int(time.time() // 43200)
    return (f"--neyshekar {neyshekar} --facv {persian} --facv-from {persian * at % 287} --arcv 3 --arcv17 8 "
            f"--encv {english} --encv-from {english * at % 138} --libri 3")


def join(data: Path) -> dict[str, int]:
    """One manifest for each split from those of all collections; a text of a test is in no training clip."""
    from .data import cap_repeats, separate
    from .evaluate import read_manifest

    rows = [r for p in sorted(data.glob("*/*.jsonl")) if p.stem in ("train", "dev", "test") for r in read_manifest(p)]
    rows = cap_repeats(separate(rows), 12)
    many = {}
    for split in ("train", "dev", "test"):
        part = [r for r in rows if r["split"] == split]
        (data / f"{split}.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in part), encoding="utf-8")
        many[split] = len(part)
    return many


def chips() -> str:
    """Asks in a process of its own: whoever has looked at the chips once keeps them for himself."""
    ask = "import jax; d = jax.devices(); print(d[0].platform, len(d), jax.__version__)"
    seen = subprocess.run([PY, "-c", ask], capture_output=True, text=True)
    return seen.stdout.strip() or seen.stderr.strip()[-400:]


def tpu(s: Session):
    say("chips:", seen := chips())
    if not seen.startswith("tpu"):
        subprocess.run([PY, "-m", "pip", "install", "-q", "-U", "jax[tpu]"])
        say("chips:", seen := chips())
    if not seen.startswith("tpu"):
        raise SystemExit("دلته TPU نشته. ښي لور ته Accelerator → TPU v5e-8 وټاکئ او بیا یې وچلوئ.")
    cores = os.cpu_count() or 4
    packs = s.data / "packs"
    # Mozilla's sets and the models we save come later and need about 12 GB more.
    most = 100 if str(s.work).startswith("/dev/shm") else 28
    # Some 1,600 hours, 85 GB: in one session the TPU hears 6,500 hours, so each clip about four times, always in another scene.
    much = f"--cv26 web --cv24 200 --cv24-from {200 * int(time.time() // 43200) % 300} {others(200, 8, neyshekar=22)}"
    sets, beside = open_sets(s), []

    def then_packs():
        """The large collections begin once the small ones are there. All at once were more than Hugging Face
        allows one user: in the first run the small ones, which also hold the tests, had not come after an hour."""
        if not wait(sets, minutes=40):
            say("WARNING: going on with the collections that are there")
        for raw in Path(os.environ.get("HF_HOME", s.work / "hf")).glob("hub/datasets--*"):
            shutil.rmtree(raw, ignore_errors=True)  # their clips have been written anew
        if air := radio(s):  # what the graphics cards wrote down
            held = " ".join(f"--held {p}" for k in ("dev", "test") for p in sorted(s.data.glob(f"*/{k}.jsonl")))
            beside.append(s.program("radio", f"{PY} -m ghag.radio pack --repo {air} --out {s.data}/radio --packs {packs} {held}", tries=2))
        if bucket := taught(s):
            held = " ".join(f"--held {p}" for k in ("dev", "test") for p in sorted(s.data.glob(f"*/{k}.jsonl")))
            beside.append(s.program("class", f"{PY} -m ghag.lessons pack --bucket {bucket} --out {s.work}/class --packs {packs} "
                                             f"--test {s.data}/class/test.jsonl {held}", tries=3))
        beside.append(s.program("packs", f"{PY} -m ghag.packs --out {packs} {much} --room 15 --within {s.work} --most {most} "
                                         f"--workers {min(10, cores)}", tries=4))

    threading.Thread(target=then_packs, daemon=True).start()
    base, ours = s.big_model() if s.big else s.model(BASE)

    def command(attempt, again):
        sizes = [[160, 120, 80, 40, 20] if s.big else [240, 160, 120, 80, 40, 20], [80, 40, 20], [40, 20]][attempt - 1]
        lr = (2e-5 if ours else 3e-5) * (0.5 if again else 1)
        return (f"{PY} -u -m ghag.tpu --config configs/kaggle-tpu.json --set base={again or base} --set out={s.out} --set lr={lr} "
                f"--set 'chip_seconds={json.dumps(sizes)}' --set max_hours={s.left() - 0.35:.2f} --set workers={max(2, min(48, cores // 2))} "
                f"--set 'packs={json.dumps([f'{packs}/*.jsonl', f'{s.data}/*/train.jsonl'])}' "
                f"--set 'dev={json.dumps([f'{s.data}/*/dev.jsonl'])}' --set 'test={json.dumps([f'{s.data}/*/test.jsonl'])}' --set first=3")

    s.train(command, beside, on_first_step=lambda: mozilla_sets(s, "spontaneous,presenters,vlog,poetry"),
            upload_minutes=60 if s.big else 20)  # three billion weights are six gigabytes
    for p in [*sets, *beside]:
        p.process.terminate()


def gpu(s: Session):
    cards = subprocess.run("nvidia-smi -L", shell=True, capture_output=True, text=True).stdout.count("GPU ")
    say("graphics cards:", cards)
    if not cards:
        raise SystemExit("دلته GPU نشته. ښي لور ته Accelerator → GPU T4 x2 وټاکئ او بیا یې وچلوئ.")
    sets = open_sets(s) + mozilla_sets(s, "presenters,spontaneous")
    base, ours = s.model(BASE)
    plan, seconds = choose(s, base)
    wait(sets, minutes=25)
    many = join(s.data)
    say("clips:", many)
    if not many["dev"]:
        raise SystemExit("ډیټا رانغله. پورته لاګ راولېږئ.")
    held = f"--held {s.data}/dev.jsonl --held {s.data}/test.jsonl"
    # Other speech in every session: all 60 files of cv26 have been heard, cv24 has 300.
    at = CV24_FILES * int(time.time() // 43200) % 300 if ours else 0
    air = radio(s) if ours else None
    # With radio less is read aloud: of that our model has learnt what there is to learn.
    much = f"--cv24 {25 if air else CV24_FILES} --cv24-from {at} {others(60, 3)}" if ours else f"--cv26 web {others(20, 2)}"
    beside = [s.program("packs", f"{PY} -m ghag.packs --out {s.data}/packs {much} --workers 4 --room 12 --rounds 2 {held}", tries=2)]
    cut = [s.program(f"cut{k + 1}", f"{PY} -m ghag.align --model {SMALL_BASE} --part {k + 1}/{cards} --manifest {s.data}/train.jsonl "
                                    f"--manifest {s.data}/dev.jsonl --out {s.data}/cut-{k + 1} --clips {s.data}/cut", tries=2,
                     env=dict(CUDA_VISIBLE_DEVICES=str(k))) for k in range(cards)]
    if bucket := taught(s):
        beside.append(s.program("class", f"{PY} -m ghag.lessons pack --bucket {bucket} --out {s.work}/class --packs {s.data}/class-packs "
                                         f"--test {s.data}/class/test.jsonl {held}", tries=3))
    if not wait([*cut, *beside], minutes=75):
        say("WARNING: going on with what is there")
    if (own := s.data / "class/test.jsonl").exists():
        with open(s.data / "test.jsonl", "a", encoding="utf-8") as f:
            f.write(own.read_text(encoding="utf-8"))
    if air:
        write_radio(s, air, base, cards, RADIO_MINUTES)
        wait([s.program("radio", f"{PY} -m ghag.radio pack --repo {air} --out {s.data}/radio --packs {s.data}/radio-packs {held}", tries=2)], minutes=30)

    def command(attempt, again):
        dev = f"{s.data}/dev-cut.jsonl"
        Path(dev).write_text("".join(Path(p).read_text(encoding="utf-8") for p in sorted(glob.glob(f"{s.data}/cut-*/dev.jsonl"))), encoding="utf-8")
        # Conversations, broadcasts and what people taught are few beside the sentences read aloud, so they are heard three times, each time in another scene.
        train = (3 * (sorted(glob.glob(f"{s.data}/cut-*/train.jsonl")) + sorted(glob.glob(f"{s.data}/radio-packs/*.jsonl"))
                      + sorted(glob.glob(f"{s.data}/class-packs/*.jsonl")))
                 + sorted(glob.glob(f"{s.data}/packs/*.jsonl")))
        lot = max(8, int(seconds * 0.75 ** (attempt - 1)))
        lr = (2e-5 if ours else 3e-5) * (0.5 if again else 1)
        return (f"accelerate launch {'--multi_gpu ' if cards > 1 else ''}--num_processes {cards} -m ghag.train {plan} --set out={s.out} "
                f"--set lr={lr} --set batch_seconds={lot} --set accumulate={max(1, round(290 / lot))} --set max_hours={s.left() - 0.5:.2f} "
                + (f"--set base={again or base} " if "300m" not in plan or again else "")
                + f"--set 'train={json.dumps(train)}' --set dev={dev}")

    s.train(command, [])
    if (s.out / "best").exists():
        s.send_soon()
        ask = f"{PY} -m ghag.evaluate --model {s.out}/best --manifest {s.data}/test.jsonl --per-source 60 --scenes clean,phone,music"
        wait([s.program("test-letters", f"{ask} --out {s.out}/letters.json", env=dict(CUDA_VISIBLE_DEVICES="0")),
              s.program("test-words", f"{ask} --memory --out {s.out}/words.json", env=dict(CUDA_VISIBLE_DEVICES=str(cards - 1)))], everything=True)
        (s.out / "report.json").write_text(json.dumps(joined_report(s.out)), encoding="utf-8")


def write_radio(s: Session, air: str, base: str, cards: int, minutes: int, into: str = "heard") -> bool:
    """Two models write down what the stations said; only where they agree is it trained on."""
    second = " ".join(f"--second {x}" for x in SECONDS)
    return wait([s.program(f"radio{k + 1}", f"{PY} -u -m ghag.radio hear --repo {air} --model {base} --first {BASE} {second} --out {s.data}/radio --part {k + 1}/{cards} "
                                            f"--minutes {minutes} --into {into}", tries=2, env=dict(CUDA_VISIBLE_DEVICES=str(k))) for k in range(cards)],
                minutes=minutes + 25)


def hear(s: Session):
    """Only the writing down, by our model and Whisper, as drafts to be corrected before anything learns from them.

    It changes no model, so it asks nobody whether one is being trained."""
    cards = subprocess.run("nvidia-smi -L", shell=True, capture_output=True, text=True).stdout.count("GPU ")
    say("graphics cards:", cards)
    if not cards:
        raise SystemExit("دلته GPU نشته. ښي لور ته Accelerator → GPU T4 x2 وټاکئ او بیا یې وچلوئ.")
    if not (air := radio(s)):
        raise SystemExit("د راډیو ثبتونه ونه موندل شول.")
    base, ours = s.model(BASE)
    if not ours:
        raise SystemExit("ستاسو روزل شوی موډل ونه موندل شو.")
    good = write_radio(s, air, base, cards, max(10, int(s.left() * 60) - 30), "drafts")
    say("پای. د راډیو متنونه خوندي شول." if good else "پای، خو یوه برخه پاتې شوه. دا لاګ راولېږئ.")


def choose(s: Session, base: str) -> tuple[str, int]:
    """The largest training that fits these graphics cards, tried before any time is spent on the rest."""
    big, small = "--config configs/kaggle-t4x2-1b.json", "--config configs/kaggle-t4x2-300m.json"
    for plan in (f"{big} --set base={base}", f"{big} --set base={base} --set freeze_layers=24", small):
        p = s.program("probe", f"{PY} -m ghag.train {plan} --probe", env=dict(CUDA_VISIBLE_DEVICES="0"))
        if wait([p], everything=True):
            return plan.replace(f"--set base={base}", ""), int(p.tail(1).split()[-1])
    raise SystemExit("هېڅ موډل په دې GPU کې نه ځاییږي. دا لاګ راولېږئ.")


def joined_report(out: Path) -> dict:
    """The two evaluations in the form of the TPU's report."""
    from .train import dev_score

    got = {}
    for how in ("letters", "words"):
        if (out / f"{how}.json").exists():
            for r in json.loads((out / f"{how}.json").read_text(encoding="utf-8"))["table"]:
                got.setdefault(f"{r['scene']}/ours/{how}", {})[f"{r['lang']}/{r['source']}"] = r["wer"]
    return {k: dict(score=dev_score({a: dict(wer=b) for a, b in v.items()}), **v) for k, v in got.items()}


def tell_class(s: Session):
    """The app shows the owner what came of the order."""
    if s.bucket:
        wait([s.program("class-end", f"{PY} -m ghag.lessons done --bucket {s.bucket} --out {s.work}/class --log {s.out}/log.jsonl", tries=3)], minutes=10)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("kind", choices=("tpu", "gpu", "hear"))
    p.add_argument("--hours", type=float, help="how long the whole session may take")
    p.add_argument("--big", action="store_true", help="the TPU trains three billion weights instead of one")
    a = p.parse_args(argv)
    if not os.environ.get("HF_TOKEN"):
        raise SystemExit("HF_TOKEN نشته: Add-ons → Secrets کې یې مخې ته نښه ولګوئ")
    os.environ |= dict(HF_HUB_DISABLE_PROGRESS_BARS="1", TOKENIZERS_PARALLELISM="false")
    work = roomiest() / "ghag-work"
    os.environ.setdefault("HF_HOME", str(work / "hf"))
    from huggingface_hub import HfApi

    if a.kind == "hear":
        hear(Session("gpu", a.hours or 4.2, HfApi(), work))
        return
    s = Session(a.kind, a.hours or (8.6 if a.kind == "tpu" else 11.3), HfApi(), work, a.big and a.kind == "tpu")
    s.claim()
    try:
        (tpu if a.kind == "tpu" else gpu)(s)
    finally:
        s.finish()
        tell_class(s)
        s.release()


if __name__ == "__main__":
    main()

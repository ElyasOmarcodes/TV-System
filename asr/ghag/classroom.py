"""The class: people teach سمّاع, and its owner decides what it learns.

Somebody records or sends sound, or takes a piece of radio that two models wrote differently. Our model writes a
first text, the person corrects it, and the owner accepts it or not. Nothing here trains: accepted clips wait
until the owner makes an *order*, and the next session on Kaggle (``lessons.py``) learns all of them at once.

Who may do what is told by the header ``X-Key``: the owner's own Hugging Face token of the type Read, or the code
the owner gave to somebody. A code opens only that person's own work, and what the owner lets them do beyond it
(``RIGHTS``): judge the work of others, look after the people, bring sentences, order the training.

Two people never judge the same clip. Whoever judges is given clips of his own for a while (``HELD``), and a yes or no
that comes too late, to a clip somebody else has judged or its owner has written anew, changes nothing and is told so.

    GET    /me                      who I am and what I have done
    POST   /sound                   {name, size, langs, from} -> {id}; then PUT /sound/ID?at=OFFSET with the bytes
                                    text: all that is said in it; read: the one sentence that was read aloud; try: keep nothing
    GET    /sound/ID                how far our model is with it
    POST   /radio                   {n, lang}: pieces of radio to correct
    GET    /lines                   sentences to read aloud
    GET    /clips  /clip/ID/sound   the clips, and what they sound like; q, lang, kind, about, sort, by, pack
    GET    /clip/ID/words           when each word of its draft is said: [from, to, from, to, ...] in hundredths of a second
    POST   /clip/ID                 {text, lang}: this is what was said, <ar>…</ar> around another language;    DELETE: leave it out
    POST   /clip/ID/cut             {from, to}: only these seconds of it
    POST   /spell                   {text, lang}: which words are written in an unusual way
    GET    /queue                   whose work waits, and who judges now   judge
    GET    /review                  clips for this judge, and for nobody else meanwhile;    DELETE: gives them back
    POST   /judge                   {ids | who, yes, note, seen: {id: sent}} -> {clips, late}   judge
    GET    /overview                what goes on, day by day               people
    GET    /people  POST /people  POST /people/ID                          people; what somebody may do only the owner says
    POST   /lines  DELETE /lines    {text, lang} | {ids}                   lines
    GET    /training  POST /training  DELETE /training                     train
    POST   /leave  POST /class  DELETE /people/ID                          owner

Everything is kept in one folder, a private bucket of the owner that is mounted into the Space:

    class.json  people.json  lines.json  book/WHO.json  sound/WHO/CLIP.flac  orders/ID.json  trained/ID.json
"""

from __future__ import annotations

import collections
import difflib
import hashlib
import io
import json
import os
import queue
import random
import re
import secrets
import shutil
import threading
import time
import urllib.error
import urllib.request
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import soundfile as sf

from . import LANGS, SAMPLE_RATE
from .metrics import disagreement
from .text import clean, pashto_letter_share, reject_reason, respell, score_form

GOAL_HOURS = 5.0  # new hours that are worth one session on Kaggle
MOST_BYTES = 300_000_000  # one file
MOST_SECONDS = 90 * 60
PART = 4_000_000  # bytes in one request
OPEN_CLIPS = 600  # clips one person may have waiting to be corrected
LONGEST, SHORTEST = 13.0, 1.0  # seconds of a clip
HELD = 15 * 60  # so long nobody else is given the clips of one who judges, after the last thing he did with them
STALE = 45 * 60  # a machine that has not said so for this long does not train any more
SESSION = 13 * 3600
OWNER = "owner"
LONGEST_READ = 20.0  # seconds of a sentence that was read aloud
MOST_LINES = 5000
DAILY_MINUTES = 10  # what somebody could do in a day
# What this server can do beyond the beginning: an app that is newer than the server hides the rest.
CAN = ("find", "leave", "overview", "class", "lines", "read", "text", "try", "cut", "spell", "trust", "mix", "judge", "queue", "rights", "packs")
# What the owner may let somebody do: judge the work of others; be believed without a judge; invite and look after
# people; bring sentences to read; order the training.
RIGHTS = ("judge", "trust", "people", "lines", "train")
LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"  # none that look alike


class Refused(Exception):
    """What was asked for is not possible. The words are for the person."""

    def __init__(self, status: int, words: str):
        super().__init__(words)
        self.status, self.words = status, words


# ---------------------------------------------------------------- sound and text
def noise(x: np.ndarray) -> int:
    """How far the voice stands above what is behind it, in dB: over 30 is a quiet room, under 15 a noisy street."""
    step = SAMPLE_RATE // 50
    n = len(x) // step
    if n < 10:
        return 0
    db = 10 * np.log10(np.square(x[: n * step]).reshape(n, step).mean(1) + 1e-9)
    return int(round(float(np.percentile(db, 90) - np.percentile(db, 10))))


def tongue(text: str) -> str:
    """The language of a text our model wrote; the person can change it."""
    words = text.split()
    if not words:
        return "ps"
    if sum(w.isascii() for w in words) * 2 > len(words):
        return "en"
    if pashto_letter_share(text) > 0.12:
        return "ps"
    if sum(w.startswith("ال") or w.endswith(("ة", "ى")) for w in words) > 0.3 * len(words):
        return "ar"
    try:
        from .words import memories, usual

        known = memories()
        return min(("ps", "fa"), key=lambda l: usual(clean(text, l).split() or ["؟"], known[l]))
    except (OSError, KeyError):
        return "fa"


def cut(words: list, long: float) -> list[tuple[float, float, str]]:
    """Clips of a few seconds: from, to and the words. They end where somebody draws breath, when there is such a place."""
    groups: list[list] = []
    for w in words:
        last = groups[-1] if groups else None
        if last and w.start - last[-1].end < 0.7 and w.end - last[0].start <= LONGEST:
            last.append(w)
        else:
            groups.append([w])
    whole: list[list] = []
    for g in groups:  # two words alone are hard to understand
        last = whole[-1] if whole else None
        if last and min(g[-1].end - g[0].start, last[-1].end - last[0].start) < 2.5 and g[0].start - last[-1].end < 1.5 \
                and g[-1].end - last[0].start <= LONGEST:
            last.extend(g)
        else:
            whole.append(list(g))
    out = []
    for i, g in enumerate(whole):
        a = max(g[0].start - 0.3, (g[0].start + whole[i - 1][-1].end) / 2 if i else 0.0, 0.0)
        b = min(g[-1].end + 0.4, (g[-1].end + whole[i + 1][0].start) / 2 if i + 1 < len(whole) else long, long)
        if b - a >= SHORTEST:
            out.append((a, b, " ".join(w.text for w in g)))
    return out


def times(words: list, a: float = 0.0, b: float = 1e9) -> list[int]:
    """When each word is said, from and to in hundredths of a second after ``a``: the app lights the word that is heard."""
    long = b - a
    return [round(100 * min(max(t - a, 0.0), long)) for w in words for t in (w.start, w.end)]


def doubts(words: list, limit: float = 0.55) -> list[int]:
    """The places of the words our model was not sure of: a person looks there first."""
    return [i for i, w in enumerate(words) if w.prob < limit]


def shared_out(text: str, drafts: list[str], lang: str) -> list[str]:
    """Gives every clip its part of a text that belongs to the whole sound.

    The words our model wrote show the way: where they agree with the text the two are tied together, and between
    these places the words are shared out evenly.
    """
    given = text.split()
    form = lambda w: score_form(w, lang) or w
    heard = [form(w) for d in drafts for w in d.split()]
    ties = [(0, 0), *((m.a + k, m.b + k) for m in difflib.SequenceMatcher(None, heard, [form(w) for w in given], autojunk=False).get_matching_blocks()
                     for k in ((0, m.size) if m.size else ())), (len(heard), len(given))]
    out, begin, at = [], 0, 0
    for d in drafts:
        at += len(d.split())
        a = max((q for q in ties if q[0] <= at), key=lambda q: q[0])
        b = min((q for q in ties if q[0] >= at), key=lambda q: q[0])
        end = a[1] if b[0] == a[0] else round(a[1] + (b[1] - a[1]) * (at - a[0]) / (b[0] - a[0]))
        out.append(" ".join(given[begin:max(begin, end)]))
        begin = max(begin, end)
    return out


def sentences(text: str, most: int = 18) -> list[str]:
    """What one can read aloud in one breath, out of any text."""
    out = []
    for s in re.split(r"[\n۔.؟?!؛;]+", text):
        parts = [s]
        if len(s.split()) > most:
            parts = re.split(r"[،,:]+", s)
        for q in parts:
            words = q.replace("«", " ").replace("»", " ").strip(" -–—،,:\t\"'()[]").split()
            n = -(-len(words) // most)
            for k in range(n):
                some = words[k * len(words) // n : (k + 1) * len(words) // n]
                if len(some) >= 2:
                    out.append(" ".join(some))
    return list(dict.fromkeys(out))


def spelled(text: str, lang: str) -> list[dict]:
    """The words of a text that are usually written differently, or that nobody seems to write."""
    if lang == "en":
        return []
    try:
        from . import words as memory

        known = memory.arabic() if lang == "ar" else memory.memory(lang).numbers
    except OSError:
        known = None
    out = []
    for w in dict.fromkeys(re.findall(r"[^\s،؛؟!.,:«»()\"]+", text)):
        plain = clean(w, lang)
        bare = re.sub(r"[\u064b-\u0652\u0670\u0640]", "", w)
        if lang == "ps" and plain and respell(bare) != bare:
            out.append(dict(word=w, better=respell(bare)))
        elif known is not None and plain and any(x not in known for x in plain.split()):
            out.append(dict(word=w))
    return out


def wrong_with(text: str, lang: str, seconds: float) -> str | None:
    """Why nobody can learn from this text, in words for the person who wrote it."""
    why = reject_reason(text, lang)
    if why == "digits":
        return "عددونه په کلمو ولیکئ. د بېلګې په توګه «شل»، نه «۲۰»."
    if why == "latin":
        return "انګلیسي توري مه کاروئ: کلمه لکه څنګه چې اورېدل کېږي، په پښتو تورو ولیکئ. که ټوله خبره انګلیسي وي، ژبه «انګلیسي» وټاکئ."
    if why == "script":
        return "دا متن انګلیسي نه دی. سمه ژبه وټاکئ."
    if why:
        return "متن خالي دی. هغه څه ولیکئ چې اورئ."
    pace = len(clean(text, lang)) / max(seconds, 0.1)
    if pace < 1.5:
        return "متن د دې غږ لپاره ډېر لنډ دی. ټولې خبرې ولیکئ."
    if pace > 30:
        return "متن د دې غږ لپاره ډېر اوږد دی. یوازې هغه څه ولیکئ چې اورئ."
    return None


def flac(x: np.ndarray) -> bytes:
    f = io.BytesIO()
    sf.write(f, x, SAMPLE_RATE, format="FLAC", subtype="PCM_16")
    return f.getvalue()


# ---------------------------------------------------------------- what is kept
class Book:
    """People, clips and orders: in memory, and after every change in the folder.

    It is read when somebody first asks, not when the program starts: a new version of the Space starts while the
    old one still answers, and must see what that one wrote last.
    """

    def __init__(self, folder):
        self.folder = Path(folder)
        self.lock = threading.RLock()
        self.read = False
        self.rules: dict = {}  # what the owner decided for everybody
        self.lines: dict[str, dict] = {}
        self.people: dict[str, dict] = {}
        self.clips: dict[str, dict] = {}
        self.orders: dict[str, dict] = {}
        self._want, self._have = collections.Counter(), collections.Counter()
        self._writing = collections.defaultdict(threading.Lock)

    def open(self):
        with self.lock:
            if self.read:
                return
            try:
                # Without the bucket this folder is empty and forgotten at the next start: better to say so.
                if not (self.folder / "class.json").exists():
                    raise Refused(503, "د ښوونې صندوق نه دی نښتی. مدیر باید د سمّاع نوټبوک یو ځل بیا وچلوي.")
                rules, people, lines = (self._load(f"{n}.json") or {} for n in ("class", "people", "lines"))
                clips = {}
                for p in sorted((self.folder / "book").glob("*.json")):
                    clips |= json.loads(p.read_text(encoding="utf-8"))
                orders = {p.stem: json.loads(p.read_text(encoding="utf-8")) for p in sorted((self.folder / "orders").glob("*.json"))}
            except (OSError, ValueError) as e:
                print("the class cannot be read:", type(e).__name__, e, flush=True)
                raise Refused(503, "د ښوونې صندوق اوس نه لوستل کېږي. څو دقیقې وروسته بیا هڅه وکړئ.") from e
            self.rules, self.people, self.lines, self.clips, self.orders, self.read = rules, people, lines, clips, orders, True

    def _load(self, name: str):
        p = self.folder / name
        return json.loads(p.read_text(encoding="utf-8")) if p.exists() else None

    def _content(self, name: str):
        if name in ("class", "people", "lines"):
            return dict(self.rules if name == "class" else self.people if name == "people" else self.lines)
        kind, _, key = name.partition("/")
        return self.orders.get(key) if kind == "orders" else {k: c for k, c in self.clips.items() if c["who"] == key}

    def keep(self, *names: str):
        """Returns when these are written. Whoever changes the same file meanwhile shares the next writing."""
        for name in dict.fromkeys(names):
            with self.lock:
                self._want[name] += 1
                mine, turn = self._want[name], self._writing[name]
            with turn:
                if self._have[name] >= mine:
                    continue
                with self.lock:
                    now, data = self._want[name], json.dumps(self._content(name), ensure_ascii=False)
                self.write(f"{name}.json", data.encode())
                self._have[name] = now

    def write(self, name: str, data: bytes):
        p = self.folder / name
        try:
            p.parent.mkdir(parents=True, exist_ok=True)
            with open(p, "wb") as f:
                f.write(data)
        except OSError as e:
            print("not kept:", name, type(e).__name__, e, flush=True)
            raise Refused(503, "صندوق اوس نه ډکېږي. لږ وروسته بیا هڅه وکړئ.") from e

    def remove(self, name: str):
        try:
            (self.folder / name).unlink(missing_ok=True)
        except OSError as e:
            print("not removed:", name, type(e).__name__, e, flush=True)

    def sound(self, clip: dict) -> str:
        return f"sound/{clip['who']}/{clip['id']}.flac"

    # -- clips
    def add(self, who: str, many: list[tuple[np.ndarray, dict]]) -> list[dict]:
        """Clips to be corrected. A piece of sound somebody has already worked on is left out."""
        new, marks = [], set()
        with self.lock:
            seen = {c["mark"] for c in self.clips.values()}
        for x, about in many:
            pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16)
            mark = hashlib.sha1(pcm.tobytes()).hexdigest()[:16]
            if mark in seen or mark in marks:
                continue
            marks.add(mark)
            new.append((pcm, dict(id=secrets.token_hex(5), who=who, state="open", mark=mark, made=int(time.time()),
                                  seconds=round(len(x) / SAMPLE_RATE, 2), db=noise(x)) | about))
        with ThreadPoolExecutor(8) as pool:  # each file is a journey to the bucket
            list(pool.map(lambda q: self.write(self.sound(q[1]), flac(q[0])), new))
        with self.lock:
            self.clips |= {c["id"]: c for _, c in new}
        if new:
            self.keep(f"book/{who}")
        return [c for _, c in new]

    def of(self, who=None, *states) -> list[dict]:
        with self.lock:
            return [c for c in self.clips.values() if (who is None or c["who"] == who) and (not states or c["state"] in states)]


    def rule(self, name: str):
        return self.rules.get(name, dict(goal=GOAL_HOURS, daily=DAILY_MINUTES, notice="", radio=True)[name])


def hours(clips) -> float:
    return round(sum(c["seconds"] for c in clips) / 3600, 3)


def told(clips: list[dict]) -> dict:
    """What the owner wants to know before he says yes or no."""
    by = lambda key: {k: hours([c for c in clips if c[key] == k]) for k in sorted({c[key] for c in clips})}
    changed = [c["change"] for c in clips if "change" in c]
    return dict(clips=len(clips), hours=hours(clips), langs=by("lang"), kinds=by("kind"),
                clean=sum(c["db"] >= 30 for c in clips), noisy=sum(c["db"] < 15 for c in clips),
                same=sum(c == 0 for c in changed), change=round(sum(changed) / len(changed), 1) if changed else 0.0)


def days(clips: list[dict], shift: int = 0, n: int = 30) -> list[float]:
    """Minutes that were sent on each of the last days, the oldest first. ``shift``: minutes the clock there is ahead of UTC."""
    today = (int(time.time()) + shift * 60) // 86400
    out = [0.0] * n
    for c in clips:
        if (at := c.get("sent")) and 0 <= (k := today - (at + shift * 60) // 86400) < n:
            out[n - 1 - k] += c["seconds"] / 60
    return [round(m, 2) for m in out]


def hard_words(clips: list[dict], most: int = 24) -> list[dict]:
    """The words people had to mend most often, and what our model had written there."""
    seen, wrote = collections.Counter(), collections.defaultdict(collections.Counter)
    for c in clips:
        if not c.get("change") or not c.get("text"):
            continue
        a, b = (score_form(c.get("draft", ""), c["lang"]).split(), clean(c["text"], c["lang"]).split())
        for how, i, j, k, l in difflib.SequenceMatcher(None, a, [score_form(w, c["lang"]) for w in b], autojunk=False).get_opcodes():
            if how == "replace" and l - k == j - i:
                for x, y in zip(a[i:j], b[k:l]):
                    seen[y, c["lang"]] += 1
                    wrote[y, c["lang"]][x] += 1
    return [dict(word=w, lang=l, n=n, heard=wrote[w, l].most_common(1)[0][0]) for (w, l), n in seen.most_common(most)]


def for_test(clip: dict) -> bool:
    """One of twenty clips is never trained on: it shows whether the class helps. The same rule as for radio."""
    if clip["kind"] == "radio":
        from .radio import held

        return held(clip["piece"])
    if clip.get("line"):  # the same sentence is read by many: all of them stay out, or none
        return zlib.crc32(clip["line"].encode()) % 20 == 7
    return zlib.crc32(clip["id"].encode()) % 20 == 7


# ---------------------------------------------------------------- radio to correct
class Radio:
    """What ``radio.py`` heard: the clips two models wrote differently are the ones a person can teach most with."""

    def __init__(self, folder):
        self.folder = Path(folder)
        self._names: list[str] = []
        self._at = 0.0
        self._last: tuple[str, np.ndarray] | None = None
        self.lock = threading.Lock()

    def names(self) -> list[str]:
        """``STATION/PIECE`` of everything that was written down."""
        if time.time() - self._at > 1800 or not self._names:
            heard = self.folder / "heard"
            try:
                self._names = [f"{s.name}/{p.stem}" for s in heard.iterdir() if s.is_dir() for p in s.glob("*.jsonl")]
            except OSError:
                self._names = []
            self._at = time.time()
        return self._names

    def some(self, n: int, lang: str | None, taken: set[str], said=(), rng=random, patience: float = 25.0) -> list[tuple[np.ndarray, dict]]:
        from .audio import read_audio
        from .radio import MAX_CER

        with self.lock:
            stations = collections.defaultdict(list)
            for name in self.names():
                stations[name.split("/")[0]].append(name)
            out, began, said = [], time.time(), set(said)
            while stations and len(out) < n and time.time() - began < patience:
                station = rng.choice(sorted(stations))
                name = stations[station].pop(rng.randrange(len(stations[station])))
                if not stations[station]:
                    del stations[station]
                try:
                    rows = [json.loads(l) for l in (self.folder / f"heard/{name}.jsonl").read_text(encoding="utf-8").splitlines()]
                    good = [r for r in rows if r["text"] not in said and (not lang or r["lang"] == lang) and MAX_CER[r["lang"]] < r["cer"] <= 45
                            and 3 <= (r["end"] - r["start"]) / SAMPLE_RATE <= 14 and f"{name}@{r['start']}" not in taken]
                    if not good:
                        continue
                    x = read_audio(self.folder / f"air/{name}.ogg")
                except (OSError, ValueError, KeyError, RuntimeError, sf.LibsndfileError) as e:
                    print("radio:", name, type(e).__name__, e, flush=True)
                    continue
                for r in rng.sample(good, min(len(good), 4, n - len(out))):
                    if r["text"] in said:  # a jingle
                        continue
                    said.add(r["text"])
                    out.append((x[r["start"] : r["end"]], dict(kind="radio", title=station, lang=r["lang"], draft=r["text"],
                                                               piece=f"air/{name}.ogg", place=f"{name}@{r['start']}")))
            return out


# ---------------------------------------------------------------- sound that somebody sends
class Desk:
    """Files on their way in, and the one that our model is writing down."""

    def __init__(self, book: Book, write, folder):
        self.book, self.write, self.folder = book, write, Path(folder)
        self.jobs: dict[str, dict] = {}
        self.todo: queue.Queue = queue.Queue()
        self.lock = threading.Lock()
        shutil.rmtree(self.folder, ignore_errors=True)
        self.folder.mkdir(parents=True, exist_ok=True)
        threading.Thread(target=self._work, daemon=True).start()

    def take(self, who: str, name: str, size: int, langs: tuple, kind: str, **more) -> dict:
        if not 0 < size <= MOST_BYTES:
            raise Refused(413, "دا فایل ډېر لوی دی: تر ۳۰۰ میګابایټو پورې منل کېږي. ویډیو په غږیز فایل واړوئ، یا یې ووېشئ.")
        with self.lock:
            for k, j in list(self.jobs.items()):
                if time.time() - j["at"] > 6 * 3600:
                    self._drop(k)
            if sum(j["who"] == who and j["state"] in ("coming", "waiting", "working") for j in self.jobs.values()) >= 5:
                raise Refused(429, "پنځه فایلونه لا روان دي. لومړی دوی پای ته پرېږدئ.")
            if shutil.disk_usage(self.folder).free < size * 4 + 1_000_000_000:
                raise Refused(503, "سرور اوس ډېر بوخت دی. لږ وروسته بیا هڅه وکړئ.")
            job = dict(id=secrets.token_hex(8), who=who, name=name[:120], size=size, got=0, langs=langs, kind=kind, state="coming", done=0.0, clips=0,
                       at=time.time(), **more)
            self.jobs[job["id"]] = job
        return job

    def _drop(self, key: str):
        self.jobs.pop(key, None)
        (self.folder / key).unlink(missing_ok=True)

    def get(self, who: str, key: str) -> dict:
        job = self.jobs.get(key)
        if not job or job["who"] != who:
            raise Refused(404, "سرور له سره پیل شوی، او دا فایل یې نه دی خوندي کړی. بیا یې ولېږئ.")
        return job

    def put(self, who: str, key: str, at: int, data: bytes) -> dict:
        """The next bytes. The same ones sent twice (the answer was lost on the way) do no harm."""
        job = self.get(who, key)
        with self.lock:
            if job["state"] == "coming" and at == job["got"] and data:
                if job["got"] + len(data) > job["size"]:
                    raise Refused(400, "فایل بدل شوی دی. بیا یې ولېږئ.")
                with open(self.folder / key, "ab") as f:
                    f.write(data)
                job["got"] += len(data)
                job["at"] = time.time()
                if job["got"] == job["size"]:
                    job["state"] = "waiting"
                    self.todo.put(key)
        return job

    def _work(self):
        while True:
            key = self.todo.get()
            job = self.jobs.get(key)
            if not job:
                continue
            try:
                job["state"] = "working"
                job["clips"] = self._hear(job)
                job["state"] = "done"
            except Refused as e:
                job.update(state="failed", error=e.words)
            except Exception as e:  # the next file must not wait for ever
                print("file:", type(e).__name__, e, flush=True)
                job.update(state="failed", error="دا فایل ونه لوستل شو. د غږ یا ویډیو بل فایل وازمویئ.")
            finally:
                (self.folder / key).unlink(missing_ok=True)

    def _hear(self, job: dict) -> int:
        from .audio import read_audio

        x = read_audio(self.folder / job["id"])
        if len(x) > MOST_SECONDS * SAMPLE_RATE:
            raise Refused(413, "دا غږ له یو نیم ساعته اوږد دی. لومړی یې ووېشئ.")
        if len(x) < SHORTEST * SAMPLE_RATE:
            raise Refused(400, "دا غږ ډېر لنډ دی. لږ تر لږه درې ثانیې خبرې وکړئ.")

        def tick(part):
            job["done"] = round(0.95 * part, 3)

        words, long = self.write(x, job["langs"], tick), len(x) / SAMPLE_RATE
        if job["kind"] == "try":
            job["words"] = [[w.text, round(w.start, 2), round(w.end, 2), round(w.prob, 2)] for w in words]
            return 0
        if job.get("read"):
            return self._read_aloud(job, x, words)
        found = cut(words, long)
        if not found:
            raise Refused(400, "په دې غږ کې مې خبرې ونه موندلې. نږدې او لوړ غږ وکاروئ.")
        room = OPEN_CLIPS - len(self.book.of(job["who"], "open"))
        if room <= 0:
            raise Refused(429, "تاسو لا ډېرې ناسمې شوې ټوټې لرئ. لومړی هغه سمې کړئ.")
        found = found[:room]
        given = [""] * len(found)
        if job.get("text"):
            lang = job["langs"][0] if len(job["langs"]) == 1 else tongue(job["text"])
            given = shared_out(job["text"], [text for *_, text in found], lang)
        many = []
        for (a, b, text), mine in zip(found, given):
            here = [w for w in words if a <= (w.start + w.end) / 2 < b]
            about = dict(kind=job["kind"], title=job["name"], lang=tongue(text), draft=text)
            if " ".join(w.text for w in here) == text:
                about["at"] = times(here, a, b)
            if unsure := doubts(here):
                about["doubt"] = unsure
            # A text that says something else there would only teach mistakes.
            if mine and not reject_reason(mine, lang) and disagreement(mine, text, lang) <= 50:
                about |= dict(text=mine, lang=lang)
            many.append((x[int(a * SAMPLE_RATE) : int(b * SAMPLE_RATE)], about))
        new = self.book.add(job["who"], many)
        if not new:
            raise Refused(409, "دا غږ مخکې هم راغلی دی.")
        return len(new)


    def _read_aloud(self, job: dict, x: np.ndarray, words: list) -> int:
        """One sentence of which the text is known. It goes to the owner as it is, when our model heard about the same."""
        text, lang = job["read"], job["langs"][0]
        if not words:
            raise Refused(400, "غږ مو نه و اورېدل شوی. جمله یو ځل بیا ولولئ.")
        a, b = max(0.0, words[0].start - 0.3), min(len(x) / SAMPLE_RATE, words[-1].end + 0.4)
        if b - a > LONGEST_READ:
            raise Refused(413, "دا جمله ډېره اوږده لوستل شوې. لږه لنډه یې کړئ.")
        heard = " ".join(w.text for w in words)
        job["heard"] = heard
        far = round(disagreement(text, heard, lang), 1)
        if far > 65:
            raise Refused(409, "سمّاع بله خبره واورېده. هماغه جمله یو ځل بیا ولولئ.")
        about = dict(kind="read", title="لوستل شوې جمله", lang=lang, draft=heard, text=text, change=far, sent=int(time.time()), state=job["state_after"],
                     at=times(words, a, b))
        if job.get("line"):
            about["line"] = job["line"]
        return len(self.book.add(job["who"], [(x[int(a * SAMPLE_RATE) : int(b * SAMPLE_RATE)], about)]))


# ---------------------------------------------------------------- who asks
def asks_hub(owner: str):
    """Whether a token belongs to the owner of this Space, as Hugging Face says it."""
    known: dict[str, float] = {}

    def check(token: str) -> bool:
        mark = hashlib.sha256(token.encode()).hexdigest()
        if known.get(mark, 0) > time.time():
            return True
        ask = urllib.request.Request("https://huggingface.co/api/whoami-v2", headers={"Authorization": f"Bearer {token}"})
        try:
            with urllib.request.urlopen(ask, timeout=15) as r:
                name = json.loads(r.read()).get("name", "")
        except urllib.error.HTTPError as e:
            if e.code in (401, 403):
                return False
            raise Refused(503, "Hugging Face اوس ځواب نه ورکوي. لږ وروسته بیا هڅه وکړئ.") from e
        except OSError as e:
            raise Refused(503, "Hugging Face ته ونه رسېدو. لږ وروسته بیا هڅه وکړئ.") from e
        if name.lower() != owner.lower():
            return False
        known[mark] = time.time() + 1800
        return True

    return check


class Room:
    """Everything the pages of the app ask for. ``me`` is always who asks: OWNER or the id of a person."""

    def __init__(self, folder, write, owner_name: str, is_owner, radio=None, runs=None, tmp="/tmp/class", host: str = "", follow=None):
        self.held: dict[str, tuple[str, float]] = {}  # clips that one is judging, and since when
        self.follow = follow  # (sound, words) -> when each of them is said
        self.can = [*CAN, *(["words"] if follow else [])]
        self.book = Book(folder)
        self.desk = Desk(self.book, write, tmp)
        self.radio = Radio(radio) if radio else None
        self.runs = Path(runs) if runs else None
        self.owner_name, self.is_owner, self.host = owner_name, is_owner, host

    def enter(self, key: str) -> str:
        key = key.strip()
        if not key:
            raise Refused(401, "لومړی د بلنې کوډ ولیکئ.")
        if key.startswith("hf_"):
            if not self.is_owner(key):
                raise Refused(401, "دا ټوکن د دې ښوونځي د مدیر نه دی.")
            self.book.open()
            return OWNER
        self.book.open()
        code = "".join(c for c in key.upper() if c in LETTERS)
        for p in list(self.book.people.values()):
            if secrets.compare_digest(p["code"], code):
                if not p["on"]:
                    raise Refused(403, "مدیر ستاسو کوډ بند کړی دی.")
                return p["id"]
        raise Refused(401, "دا کوډ سم نه دی. له مدیر څخه یې بیا وغواړئ.")

    @staticmethod
    def only_owner(me: str):
        if me != OWNER:
            raise Refused(403, "دا کار یوازې مدیر کولای شي.")

    def name_of(self, who: str) -> str:
        return self.owner_name if who == OWNER else self.book.people.get(who, {}).get("name", "؟")

    def may(self, me: str, right: str) -> bool:
        return me == OWNER or bool(self.book.people.get(me, {}).get(right))

    def need(self, me: str, right: str):
        if not self.may(me, right):
            raise Refused(403, "مدیر تاسو ته د دې کار واک نه دی درکړی.")

    def believed(self, me: str) -> bool:
        """What the owner writes himself needs nobody's yes; and he may trust others as himself."""
        return self.may(me, "trust")

    def judges(self, me: str) -> bool:
        """The owner may let others say yes and no to the work of everybody but themselves."""
        return self.may(me, "judge")

    def may_change(self, me: str, c: dict) -> bool:
        """What was accepted stays, except for the owner and for whoever accepted it, until it is learnt."""
        return me == OWNER or c["state"] != "yes" or (c.get("by") == me and c["who"] != me and self.judges(me) and "order" not in c)

    # -- judging: a clip is with one judge at a time
    def with_whom(self, key: str) -> str | None:
        who, since = self.held.get(key, (None, 0.0))
        return who if time.time() - since < HELD else None

    def at_work(self, me: str):
        """Whoever does something with his clips keeps them all."""
        now = time.time()
        with self.book.lock:
            self.held = {k: (w, now if w == me else t) for k, (w, t) in self.held.items() if now - t < HELD}

    def free(self, me: str):
        with self.book.lock:
            self.held = {k: v for k, v in self.held.items() if v[0] != me}

    def waits_for(self, me: str, who: str | None = None) -> list[dict]:
        """Nobody judges himself, and nobody what is with another judge."""
        return [c for c in self.book.of(who or None, "waiting") if (me == OWNER or c["who"] != me) and self.with_whom(c["id"]) in (None, me)]

    def review(self, me: str, who: str | None, n: int) -> dict:
        with self.book.lock:
            self.at_work(me)
            found = self.waits_for(me, who)
            found.sort(key=lambda c: (c.get("sent", 0), c["made"]))
            some, now = found[: max(1, min(n, 200))], time.time()
            self.held |= {c["id"]: (me, now) for c in some}
        return dict(clips=[self.view(c) for c in some], of=len(found), hours=hours(found))

    def queue(self, me: str) -> dict:
        """Whose work waits for a judge, and what is with the other judges now."""
        with self.book.lock:
            waiting = [c for c in self.book.of(None, "waiting") if me == OWNER or c["who"] != me]
            mine = {c["id"] for c in self.waits_for(me)}
        by, others = collections.defaultdict(list), collections.Counter()
        for c in waiting:
            if c["id"] in mine:
                by[c["who"]].append(c)
            else:
                others[self.with_whom(c["id"])] += 1
        rows = [dict(id=w, name=self.name_of(w), waiting=told(v), last=max(c.get("sent", 0) for c in v)) for w, v in by.items()]
        return dict(people=sorted(rows, key=lambda p: -p["waiting"]["clips"]), of=len(mine), hours=hours([c for v in by.values() for c in v]),
                    busy=[dict(id=w, name=self.name_of(w), clips=n) for w, n in others.most_common() if w])

    def judge(self, ids: list[str], who: str | None, yes: bool, note: str, me: str = OWNER, seen: dict | None = None) -> dict:
        """Yes or no. ``seen`` tells which text he judged ({id: sent}); of what has changed since then nothing is touched."""
        if not self.judges(me) or (who and not self.may(me, "people")):
            raise Refused(403, "دا کار یوازې مدیر کولای شي.")
        many, late = [], []
        with self.book.lock:
            self.at_work(me)
            for c in self.book.of(who, "waiting") if who else map(self.book.clips.get, ids):
                if not c or c["state"] not in ("waiting", "yes", "no") or (me != OWNER and c["who"] == me):
                    continue
                judged, other = c["state"] != "waiting", self.with_whom(c["id"])
                if not judged and other not in (None, me):
                    late.append((c, "busy", other))
                elif judged and c.get("by") != me and (me != OWNER or seen is not None):
                    late.append((c, c["state"], c.get("by", OWNER)))
                elif seen is not None and seen.get(c["id"], c.get("sent")) != c.get("sent"):
                    late.append((c, "anew", c["who"]))
                elif self.may_change(me, c):
                    many.append(c)
            for c in many:
                c.update(state="yes" if yes else "no", by=me, judged=int(time.time()))
                self.held.pop(c["id"], None)
                c.pop("note", None)
                if note and not yes:
                    c["note"] = note[:200]
        self.book.keep(*(f"book/{w}" for w in {c["who"] for c in many}))
        return dict(clips=len(many), hours=hours(many), late=[dict(id=c["id"], what=what, name=self.name_of(w)) for c, what, w in late])

    # -- one's own work
    def take(self, me: str, q: dict) -> dict:
        """A sound that is on its way."""
        langs = tuple(l for l in LANGS if l in (q.get("langs") or LANGS)) or LANGS
        kind, more = "mic" if q.get("from") == "mic" else "file", {}
        if q.get("try"):
            kind = "try"
        elif read := " ".join(str(q.get("read") or "").split())[:1000]:
            if len(langs) != 1:
                langs = (tongue(read),)
            if why := wrong_with(read, langs[0], len(clean(read, langs[0])) / 10):
                raise Refused(422, why)
            line = str(q.get("line") or "")
            more = dict(read=read, line=line if line in self.book.lines else "", state_after="yes" if self.believed(me) else "waiting")
        elif text := " ".join(str(q.get("text") or "").split()):
            more = dict(text=text[:200_000])
        return self.desk.take(me, str(q.get("name") or "غږ"), int(q.get("size") or 0), langs, kind, **more)

    def about(self, me: str, shift: int = 0) -> dict:
        mine = self.book.of(me)
        count = {s: dict(clips=len(c), hours=hours(c)) for s in ("open", "waiting", "yes", "no") for c in [[x for x in mine if x["state"] == s]]}
        day = time.time() - 86400
        return dict(id=me, role=OWNER if me == OWNER else "worker", rights=[r for r in RIGHTS if self.may(me, r)], name=self.name_of(me), owner=self.owner_name, langs=list(LANGS), **count,
                    today=hours([c for c in mine if c.get("sent", 0) > day and c["state"] != "open"]),
                    radio=bool(self.radio and self.radio.names()) and (me == OWNER or bool(self.book.rule("radio"))),
                    can=self.can, days=days([c for c in mine if c["state"] in ("waiting", "yes", "no")], shift), daily=self.book.rule("daily"),
                    notice=self.book.rule("notice"), trusted=self.believed(me), lines=self.unread(me), judge=self.judges(me),
                    waiting_for_me=len(self.waits_for(me)) if self.judges(me) else 0)

    def places(self, some: list[dict]) -> dict:
        """The number each clip has in its file, and how many that file gave; those left out are counted too."""
        with self.book.lock:
            every, who = list(self.book.clips.values()), {c["who"] for c in some}
        files = {}
        for c in every:
            if c["who"] in who and c["kind"] == "file":
                rows = files.setdefault((c["who"], c["title"]), [])
                if not rows or abs(c["made"] - rows[-1][0]["made"]) > 90:
                    rows.append([])
                rows[-1].append(c)
        return {c["id"]: (i, len(one)) for rows in files.values() for one in rows for i, c in enumerate(one, 1)}

    def view(self, c: dict) -> dict:
        out = {k: c[k] for k in ("id", "who", "state", "seconds", "lang", "draft", "text", "kind", "title", "made", "sent", "note", "db", "change", "order", "doubt", "at") if k in c}
        if (busy := self.with_whom(c["id"])) and c["state"] == "waiting":
            out["busy"] = busy
            out["busy_name"] = self.name_of(busy)
        return out | dict(name=self.name_of(c["who"]), **(dict(by=self.name_of(c["by"])) if c.get("by", OWNER) != OWNER else {}))

    def clips(self, me: str, who: str | None, states: tuple, first: int, n: int, q: str = "", lang: str = "", kind: str = "", about: str = "",
              sort: str = "", by: str = "", pack: str = "") -> dict:
        if me != OWNER and not self.may(me, "people"):
            who, by = me, ""
        elif me != OWNER:  # who looks after people must say so to see the work of all
            who = None if who == "all" or by else who or me
        found = self.book.of(who or None, *states)
        packs = self.packs(found) if not first else None
        if by:
            found = [c for c in found if c.get("by") == by]
        if pack:
            found = [c for c in found if c["state"] == "yes" and c.get("order", "next") == pack]
        if words := score_form(q, "ps").split() or q.lower().split():
            both = lambda c: f"{score_form(c.get('text') or c.get('draft', ''), 'ps')} {score_form(c.get('title', ''), 'ps')} {score_form(self.name_of(c['who']), 'ps')}"
            found = [c for c in found if all(w in both(c) for w in words)]
        if lang:
            found = [c for c in found if c["lang"] == lang]
        if kind:
            found = [c for c in found if c["kind"] == kind]
        if about:
            rule = dict(noisy=lambda c: c["db"] < 15, clean=lambda c: c["db"] >= 30, same=lambda c: c.get("change") == 0, changed=lambda c: c.get("change", 0) > 0,
                        much=lambda c: c.get("change", 0) >= 25, learnt=lambda c: "order" in c, fresh=lambda c: "order" not in c).get(about, lambda c: True)
            found = [c for c in found if rule(c)]
        when = lambda c: (c.get("sent", 0), c["made"])
        # What is to be done comes in the order it was spoken; what is done, newest first.
        if sort in ("new", "old") or not sort and states != ("open",):
            found.sort(key=when, reverse=sort != "old" and (sort == "new" or states != ("waiting",)))
        elif sort:
            found.sort(key=dict(long=lambda c: -c["seconds"], short=lambda c: c["seconds"], changed=lambda c: -c.get("change", 0),
                                noisy=lambda c: c["db"]).get(sort, when))
        some = found[first : first + min(n, 200)]
        at = self.places(some)
        return dict(clips=[self.view(c) | dict(zip(("place", "places"), at.get(c["id"], ()))) for c in some], of=len(found), hours=hours(found),
                    **(dict(packs=packs) if packs is not None else {}))

    def clip(self, me: str, key: str, look: bool = False) -> dict:
        """``look``: only to hear and see it, as whoever looks after the people may."""
        c = self.book.clips.get(key)
        if not c or c["state"] == "skip" or (me != OWNER and c["who"] != me and not (self.judges(me) and (c["state"] == "waiting" or c.get("by") == me))
                                             and not (look and self.may(me, "people"))):
            raise Refused(404, "دا ټوټه نور نشته.")
        return c

    def sound(self, me: str, key: str) -> bytes:
        c = self.clip(me, key, look=True)
        if self.with_whom(key) == me:
            self.at_work(me)
        try:
            return (self.book.folder / self.book.sound(c)).read_bytes()
        except OSError as e:
            raise Refused(404, "د دې ټوټې غږ ونه موندل شو.") from e

    def words(self, me: str, key: str) -> list[int]:
        """When each word of the draft is said. A clip from before this was kept is followed word by word now."""
        c = self.clip(me, key, look=True)
        if "at" not in c:
            if not self.follow:
                raise Refused(404, "دا سرور د کلمو وختونه نه پېژني.")
            x, _ = sf.read(io.BytesIO(self.sound(me, key)), dtype="float32")
            found = self.follow(x, c["draft"].split(), c["lang"])
            # Written down with the next change of this person's book: nobody waits for the bucket here.
            c["at"] = [round(100 * t) for ab in found for t in ab]
        return c["at"]

    def correct(self, me: str, key: str, text: str, lang: str) -> dict:
        c = self.clip(me, key)
        if lang not in LANGS:
            raise Refused(400, "ژبه سمه نه ده.")
        if not self.may_change(me, c):
            raise Refused(409, "دا ټوټه منل شوې ده؛ نور نه بدلېږي.")
        if c["who"] != me:
            self.not_with_another(me, c)
        text = " ".join(text.split())[:1000]
        if why := wrong_with(text, lang, c["seconds"]):
            raise Refused(422, why)
        with self.book.lock:
            if c["who"] == me:
                c.update(sent=int(time.time()), state="yes" if self.believed(me) else "waiting")
                c.pop("by", None)
                self.held.pop(key, None)  # whoever judged the old text is not shown the new one behind his back
            else:  # whoever judges it has mended it
                c.update(state="yes", by=me, judged=int(time.time()))
                self.held.pop(key, None)
            c.update(text=text, lang=lang, change=round(disagreement(text, c["draft"], lang), 1))
            c.pop("note", None)
        self.book.keep(f"book/{c['who']}")
        return self.view(c)

    def not_with_another(self, me: str, c: dict):
        if c["state"] == "waiting" and (other := self.with_whom(c["id"])) not in (None, me):
            raise Refused(409, f"دا ټوټه همدا اوس {self.name_of(other)} ګوري.")

    def leave(self, me: str, key: str):
        """The clip goes; only a mark stays, so that it is not offered again."""
        c = self.clip(me, key)
        if me != OWNER and (c["who"] != me or c["state"] == "yes"):
            raise Refused(409, "دا ټوټه تاسو نه شئ لرې کولای.")
        with self.book.lock:
            for k in ("draft", "text", "note"):
                c.pop(k, None)
            c["state"] = "skip"
        self.book.keep(f"book/{c['who']}")
        self.book.remove(self.book.sound(c))

    def cut(self, me: str, key: str, a: float, b: float) -> dict:
        """Only these seconds of a clip stay: a word was cut in half there, or somebody coughs."""
        c = self.clip(me, key)
        if not self.may_change(me, c):
            raise Refused(409, "دا ټوټه منل شوې ده؛ نور نه بدلېږي.")
        if c["who"] != me:
            self.not_with_another(me, c)
        x, _ = sf.read(io.BytesIO(self.sound(me, key)), dtype="float32")
        a, b = max(0.0, a), min(len(x) / SAMPLE_RATE, b)
        if b - a < SHORTEST:
            raise Refused(400, "لږ تر لږه یوه ثانیه باید پاتې شي.")
        x = x[int(a * SAMPLE_RATE) : int(b * SAMPLE_RATE)]
        self.book.write(self.book.sound(c), flac(x))
        with self.book.lock:
            c.update(seconds=round(len(x) / SAMPLE_RATE, 2), db=noise(x))
            c.pop("doubt", None)
            if "at" in c:
                c["at"] = [round(min(max(t - 100 * a, 0), 100 * (b - a))) for t in c["at"]]
        self.book.keep(f"book/{c['who']}")
        return self.view(c)

    def unread(self, me: str) -> int:
        return len(self.book.lines.keys() - self.read_by(me))

    def read_by(self, me: str | None) -> collections.Counter:
        return collections.Counter(c["line"] for c in self.book.of(me, "waiting", "yes") if c.get("line"))

    def some_lines(self, me: str, n: int, lang: str = "") -> dict:
        """Sentences this person has not read yet; first those nobody has read."""
        mine, all_of_us = self.read_by(me), self.read_by(None)
        todo = [l for l in list(self.book.lines.values()) if l["id"] not in mine and (not lang or l["lang"] == lang)]
        random.shuffle(todo)
        todo.sort(key=lambda l: all_of_us[l["id"]])
        return dict(lines=[dict(id=l["id"], text=l["text"], lang=l["lang"]) for l in todo[: max(1, min(n, 100))]], of=len(todo))

    def more_radio(self, me: str, n: int, lang: str | None) -> dict:
        if not self.radio or not (me == OWNER or self.book.rule("radio")):
            raise Refused(404, "چمتو غږونه لا نشته.")
        n = max(1, min(n, 20))
        if len(self.book.of(me, "open")) + n > OPEN_CLIPS:
            raise Refused(429, "تاسو لا ډېرې ناسمې شوې ټوټې لرئ. لومړی هغه سمې کړئ.")
        with self.book.lock:
            old = [c for c in self.book.clips.values() if "place" in c]
        found = self.radio.some(n, lang if lang in LANGS else None, {c["place"] for c in old}, {c.get("draft") for c in old})
        if not found:
            raise Refused(404, "اوس نور چمتو غږونه نشته. لږ وروسته بیا وګورئ.")
        return dict(clips=len(self.book.add(me, found)))

    # -- the owner's
    def leave_many(self, ids: list[str]) -> dict:
        for k in (many := [k for k in ids if self.book.clips.get(k, {}).get("state", "skip") != "skip"]):
            self.leave(OWNER, k)
        return dict(clips=len(many))

    def overview(self, shift: int = 0) -> dict:
        """What goes on in the class: the numbers and the days, who came, and which words are hard."""
        with self.book.lock:
            every = [c for c in self.book.clips.values() if c["state"] in ("waiting", "yes", "no")]
        by = {s: [c for c in every if c["state"] == s] for s in ("waiting", "yes", "no")}
        news = []
        for c in sorted(every, key=lambda c: -c.get("sent", 0))[:600]:
            last = next((n for n in news[-6:] if n["who"] == c["who"]), None)
            if last and last["first"] - c.get("sent", 0) < 3600:  # one sitting
                last["clips"] += 1
                last["seconds"] += c["seconds"]
                last["first"] = c.get("sent", 0)
            else:
                news.append(dict(who=c["who"], name=self.name_of(c["who"]), at=c.get("sent", 0), first=c.get("sent", 0), clips=1, seconds=c["seconds"]))
        day = time.time() - 86400
        return dict(**{s: told(v) for s, v in by.items()}, days={s: days(v, shift) for s, v in by.items()}, hard=hard_words(by["yes"] + by["waiting"]),
                    people=len(self.book.people), active=len({c["who"] for c in every if c.get("sent", 0) > day}), lines=len(self.book.lines),
                    news=[{k: n[k] for k in ("who", "name", "at", "clips")} | dict(hours=round(n["seconds"] / 3600, 3)) for n in news[:12]])

    def set_rules(self, q: dict) -> dict:
        with self.book.lock:
            if "goal" in q:
                self.book.rules["goal"] = min(200.0, max(0.5, float(q["goal"])))
            if "daily" in q:
                self.book.rules["daily"] = min(240, max(1, int(q["daily"])))
            if "notice" in q:
                self.book.rules["notice"] = " ".join(str(q["notice"] or "").split())[:300]
            if "radio" in q:
                self.book.rules["radio"] = bool(q["radio"])
        self.book.keep("class")
        return self.all_rules()

    def all_rules(self) -> dict:
        return {k: self.book.rule(k) for k in ("goal", "daily", "notice", "radio")}

    def all_lines(self) -> dict:
        read = self.read_by(None)
        return dict(lines=sorted((l | dict(read=read[l["id"]]) for l in list(self.book.lines.values())), key=lambda l: -l["made"]))

    def add_lines(self, text: str, lang: str) -> dict:
        """New sentences to read aloud, out of any text. What nobody could learn from is left out, and is said."""
        if lang not in LANGS:
            raise Refused(400, "ژبه سمه نه ده.")
        found = sentences(text)
        if not found:
            raise Refused(400, "لږ تر لږه یوه جمله ولیکئ چې دوه کلمې ولري.")
        good = [s for s in found if not reject_reason(s, lang)]
        with self.book.lock:
            have = {score_form(l["text"], l["lang"]) for l in self.book.lines.values()}
            new = [s for s in good if score_form(s, lang) not in have][: max(0, MOST_LINES - len(have))]
            for s in new:
                key = secrets.token_hex(4)
                self.book.lines[key] = dict(id=key, text=s, lang=lang, made=int(time.time()))
        if new:
            self.book.keep("lines")
        return dict(added=len(new), had=len(good) - len(new), bad=len(found) - len(good))

    def drop_lines(self, ids: list[str]) -> dict:
        with self.book.lock:
            gone = [self.book.lines.pop(k) for k in ids if k in self.book.lines]
        self.book.keep("lines")
        return dict(lines=len(gone))

    def invite(self, p: dict) -> str:
        """What a person types into the app: where this Space is, and who they are."""
        code = f"{p['code'][:5]}-{p['code'][5:]}"
        return f"{self.host.split('.')[0]}.{code}" if self.host else code

    def above(self, me: str, p: dict) -> bool:
        """Whether somebody may do what ``me`` may not, or looks after people too: only the owner touches those."""
        return me != OWNER and any(p.get(r) and (r == "people" or not self.may(me, r)) for r in RIGHTS)

    def all_people(self, shift: int = 0, me: str = OWNER) -> dict:
        out = []
        with self.book.lock:
            every = list(self.book.clips.values())
        for p in [dict(id=OWNER, name=self.owner_name, on=True, made=0), *self.book.people.values()]:
            mine = self.book.of(p["id"])
            sent = [c for c in mine if c["state"] in ("waiting", "yes", "no")]
            if p["id"] == OWNER and not sent:
                continue
            row = dict(id=p["id"], name=p["name"], on=p["on"], made=p["made"], trust=self.believed(p["id"]), judge=self.judges(p["id"]),
                       rights=[r for r in RIGHTS if self.may(p["id"], r)], judged=sum(c.get("by", OWNER) == p["id"] for c in every) if p["id"] != OWNER else 0, open=sum(c["state"] == "open" for c in mine),
                       days=days(sent, shift), last=max((c["sent"] for c in sent), default=0),
                       **{s: told([c for c in sent if c["state"] == s]) for s in ("waiting", "yes", "no")})
            out.append(row | (dict(invite=self.invite(p)) if p["id"] != OWNER and not self.above(me, p) else {}))
        return dict(people=sorted(out, key=lambda p: (-p["waiting"]["clips"], -p["last"], p["name"])))

    def add_person(self, name: str) -> dict:
        name = " ".join(name.split())[:40]
        if not name:
            raise Refused(400, "نوم ولیکئ.")
        with self.book.lock:
            if any(p["name"] == name for p in self.book.people.values()):
                raise Refused(409, f"«{name}» لا دمخه شته. بل نوم ولیکئ.")
            p = dict(id="p" + secrets.token_hex(4), name=name, code="".join(secrets.choice(LETTERS) for _ in range(10)), on=True, made=int(time.time()))
            self.book.people[p["id"]] = p
        self.book.keep("people")
        return dict(id=p["id"], name=name, invite=self.invite(p))

    def person(self, key: str) -> dict:
        if not (p := self.book.people.get(key)):
            raise Refused(404, "دا کس نشته.")
        return p

    def change_person(self, key: str, on: bool | None, new_code: bool, name: str | None = None, rights: dict | None = None, me: str = OWNER) -> dict:
        p = self.person(key)
        rights = {r: bool(v) for r, v in (rights or {}).items() if r in RIGHTS and v is not None}
        if self.above(me, p) or (rights and me != OWNER):
            raise Refused(403, "دا کار یوازې مدیر کولای شي.")
        with self.book.lock:
            if name is not None and (name := " ".join(name.split())[:40]):
                if any(o["name"] == name and o["id"] != key for o in self.book.people.values()):
                    raise Refused(409, f"«{name}» لا دمخه شته. بل نوم ولیکئ.")
                p["name"] = name
            p.update(rights)
            if on is not None:
                p["on"] = on
            if new_code:
                p["code"] = "".join(secrets.choice(LETTERS) for _ in range(10))
        if not p["on"] or not p.get("judge"):
            self.free(key)
        self.book.keep("people")
        return dict(id=key, name=p["name"], on=p["on"], trust=bool(p.get("trust")), judge=bool(p.get("judge")),
                    rights=[r for r in RIGHTS if p.get(r)], invite=self.invite(p))

    def forget_person(self, key: str) -> dict:
        """The person and every sound they sent: a voice belongs to whoever it is of."""
        self.person(key)
        with self.book.lock:
            many = self.book.of(key)
            for c in many:
                del self.book.clips[c["id"]]
            del self.book.people[key]
        self.book.keep("people")
        self.book.remove(f"book/{key}.json")
        for c in many:
            self.book.remove(self.book.sound(c))
        return dict(clips=len(many))

    # -- training
    def result(self, order: dict) -> dict:
        """What Kaggle has said of an order."""
        try:
            got = json.loads((self.book.folder / f"trained/{order['id']}.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return dict(state="ready")
        if "ended" in got:
            return got | dict(state="done")
        if "stopped" in got:  # it ended before it had learnt anything
            return got | dict(state="stopped")
        return got | dict(state="training" if time.time() - got.get("started", 0) < SESSION else "stopped")

    def machine(self) -> dict | None:
        """Whoever trains the model now, with an order or without."""
        try:
            mark = json.loads((self.runs / "logs/training.json").read_text(encoding="utf-8"))
            return dict(machine=mark["machine"]) if mark["at"] and time.time() - mark["at"] < STALE else None
        except (TypeError, OSError, ValueError, KeyError):
            return None

    def numbers(self) -> dict[str, int]:
        """Every order is a package with a number, the first one 1."""
        return {k: i for i, k in enumerate(sorted(self.book.orders, key=lambda k: self.book.orders[k]["made"]), 1)}

    def packs(self, clips: list[dict]) -> list[dict]:
        """How many of these clips went into which package, the newest first; ``next`` is the one that is being filled."""
        n = self.numbers()
        by = collections.Counter(c.get("order", "next") for c in clips if c["state"] == "yes")
        rows = [dict(id=k, n=n.get(k, len(n) + 1), clips=v) for k, v in by.items() if k == "next" or k in n]
        return sorted(rows, key=lambda r: -r["n"])

    def training(self) -> dict:
        yes = self.book.of(None, "yes")
        fresh = [c for c in yes if "order" not in c]
        people = [dict(id=w, name=self.name_of(w), **told([c for c in fresh if c["who"] == w])) for w in {c["who"] for c in fresh}]
        orders = []
        n = self.numbers()
        for o in sorted(self.book.orders.values(), key=lambda o: -o["made"])[:30]:
            seen = {k: v for k, v in o.items() if k != "clips"} | self.result(o) | dict(n=n[o["id"]])
            orders.append(seen)
        return dict(goal=self.book.rule("goal"), fresh=told(fresh), learnt=hours([c for c in yes if "order" in c]), waiting=len(self.book.of(None, "waiting")),
                    people=sorted(people, key=lambda p: -p["hours"]), orders=orders, next=len(n) + 1, busy=self.machine())

    def order(self, who: list[str] | None) -> dict:
        """Everything accepted of these people goes into the next session, with what earlier sessions had: nothing is unlearnt."""
        with self.book.lock:
            for o in self.book.orders.values():
                if self.result(o)["state"] in ("ready", "training"):
                    raise Refused(409, "یوه روزنه لا دمخه چمتو یا روانه ده. لومړی هغه پای ته ورسوئ یا یې لغوه کړئ.")
            yes = self.book.of(None, "yes")
            fresh = [c for c in yes if "order" not in c and (who is None or c["who"] in who)]
            if not fresh:
                raise Refused(400, "لا هېڅ نوې منل شوې ټوټه نشته.")
            now = time.time()
            o = dict(id=time.strftime("t%Y%m%d-%H%M%S", time.gmtime(now)), made=int(now), clips=[c["id"] for c in yes if "order" in c] + [c["id"] for c in fresh],
                     people=sorted({self.name_of(c["who"]) for c in fresh}), **{k: v for k, v in told(fresh).items() if k in ("hours", "langs")}, fresh=len(fresh))
            self.book.orders[o["id"]] = o
            for c in fresh:
                c["order"] = o["id"]
        self.book.keep(f"orders/{o['id']}", *(f"book/{w}" for w in {c["who"] for c in fresh}))
        return {k: v for k, v in o.items() if k != "clips"} | dict(state="ready")

    def cancel(self) -> dict:
        with self.book.lock:
            ready = [o for o in self.book.orders.values() if self.result(o)["state"] in ("ready", "stopped")]
            if not ready:
                raise Refused(409, "داسې روزنه نشته چې لغوه شي.")
            o = max(ready, key=lambda o: o["made"])
            many = [c for c in self.book.clips.values() if c.get("order") == o["id"]]
            for c in many:
                del c["order"]
            del self.book.orders[o["id"]]
        self.book.remove(f"orders/{o['id']}.json")
        self.book.keep(*(f"book/{w}" for w in {c["who"] for c in many}))
        return dict(clips=len(many))


def owner_name() -> str:
    return os.getenv("SPACE_AUTHOR_NAME") or os.getenv("SPACE_ID", "/").split("/")[0]

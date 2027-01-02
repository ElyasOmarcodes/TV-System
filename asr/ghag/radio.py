"""Makes training clips of the stations that ``record.py`` has recorded.

    python -m ghag.radio hear --repo NAME/ghag-radio --model CKPT --second ps=whisper:PATH --second others=whisper:PATH --out data/radio --part 1/2
    python -m ghag.radio pack --repo NAME/ghag-radio --out data/radio --packs data/packs

``hear`` needs a graphics card. It cuts every recording at its pauses, leaves out music and noise, tells the
languages apart and lets two different models write what was said. Dari is written by the model ours began as
(``--first``): ours has forgotten how Kabul speaks, and learns it again from this. Both texts of every clip go to
``heard/STATION/PIECE.jsonl`` beside the recordings, so no session writes them twice.

``pack`` needs none. It keeps the clips about which the two models agree, takes advertisements that come again and
again only twice, lets no station and no language take over, and writes packs as ``packs.py`` does.

Every twentieth recording is never trained on (``held``): a person checks some of its clips, and that is the test.
"""

from __future__ import annotations

import argparse
import collections
import json
import os
import shutil
import time
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

from . import SAMPLE_RATE
from .metrics import disagreement
from .text import clean, score_form

LONGEST, SHORTEST = 14.0, 4.0  # seconds of a clip
MIN_PROB = 0.6  # below this it is music, noise, or not understood at all
MAX_CER = {"ps": 10.0, "fa": 16.0, "ar": 8.0, "en": 8.0}  # how far the two texts may be apart, in letters; Whisper spells Dari badly
DRAFTS = "drafts/"  # texts written down first of all to be corrected; ``pack`` reads them as well, and keeps only what two models agree on
SMALLEST = 500_000  # bytes: a recording of ten minutes that is smaller is silence


def held(name: str) -> bool:
    """``air/STATION/PIECE.ogg``: whether this recording is for tests only."""
    return zlib.crc32(name.encode()) % 20 == 7


def in_turn(files: list[str]) -> list[str]:
    """One recording of every station after the other, so that whoever stops early has heard them all."""
    by = collections.defaultdict(list)
    for f in sorted(files):
        by[f.split("/")[1]].append(f)
    for v in by.values():
        v.sort(key=lambda f: zlib.crc32(f.encode()))  # not only the first hours of the night
    return [v[k] for k in range(max(map(len, by.values()), default=0)) for v in by.values() if k < len(v)]


def heard_name(air: str) -> str:
    return "heard/" + air.split("/", 1)[1].rsplit(".", 1)[0] + ".jsonl"


# ---------------------------------------------------------------- what was said
def listen(model, x: np.ndarray, memory: dict, batch_seconds: float = 120.0) -> list[dict]:
    """The clips of a recording in which somebody speaks: from, to, language, how sure our model is, and its text."""
    from .align import words_from_ids
    from .hear import SILENCE_DB, holes, letters_heard, level, pieces, turns
    from .words import only, plain

    todo = [(a, b) for a, b in pieces(x, LONGEST, SHORTEST) if b - a >= SAMPLE_RATE and level(x[a:b]) >= SILENCE_DB]
    todo.sort(key=lambda c: c[1] - c[0])
    out = []
    while todo:
        n = max(1, int(batch_seconds * SAMPLE_RATE / (todo[-1][1] - todo[-1][0])))
        part, todo = todo[-n:], todo[:-n]
        logits, frames = model.logits([x[a:b] for a, b in part])
        top = logits.softmax(-1).max(-1)
        for row, n, (a, b), ids, sure in zip(logits, frames, part, top.indices.tolist(), top.values.tolist()):
            frame = (b - a) / SAMPLE_RATE / n
            words = words_from_ids(ids[:n], sure[:n], frame, model.processor.tokenizer, model.model.config.blank_token_id, 0.0)
            if len(words) < 3 or np.mean([w.prob for w in words]) < MIN_PROB or holes(x[a:b], words, 2.0):
                continue
            got = letters_heard(model, row[:n])
            for lo, hi, lang in turns(got, memory, model.langs):
                own = [w for w in words if lo * frame - 1e-6 <= w.start < hi * frame - 1e-6]
                if lang is None or len(own) < 3:
                    continue
                said = got.part(lo, hi)
                text = plain(only(said.logp, said.letters, said.blank, lang) if lang == "fa" else said.logp, said.letters, said.blank)
                # Without the silence or music around the words.
                at = (a + int(max(lo * frame, own[0].start - 0.4) * SAMPLE_RATE), a + int(min(hi * frame, own[-1].end + 0.4) * SAMPLE_RATE))
                out.append(dict(start=at[0], end=at[1], lang=lang, prob=round(float(np.mean([w.prob for w in own])), 3), text=text, said=said))
    return sorted(out, key=lambda r: r["start"])


def dari(first, rows: list[dict], x: np.ndarray, memory: dict, batch: int = 12) -> None:
    """Writes the Dari clips with ``first``, also those that ours took for Pashto."""
    from .hear import ODD, as_dari
    from .words import usual

    cost = lambda text, lang: usual(text.split(), memory[lang]) if text.split() else 16.0
    many = [(r, cost(r["text"], r["lang"])) for r in rows if r["lang"] in ("ps", "fa")]
    many = sorted((q for q in many if q[0]["lang"] == "fa" or q[1] > ODD), key=lambda q: q[0]["end"] - q[0]["start"])
    for k in range(0, len(many), batch):
        part = many[k : k + batch]
        for (r, odd), words in zip(part, as_dari(first, [x[r["start"] : r["end"]] for r, _ in part], [0.0] * len(part), memory)):
            text = " ".join(w.text for w in words)
            if len(words) > 2 and (r["lang"] == "fa" or cost(text, "fa") < odd + 1):
                r.update(lang="fa", text=text, said=None)


def write_down(model, seconds: dict, x: np.ndarray, memory: dict, batch: int = 16, first=None) -> list[dict]:
    """``listen``, and beside each text the one a second model wrote. ``seconds``: language -> model, "others" for the rest."""
    from .hear import remember

    rows = listen(model, x, memory)
    if first:
        dari(first, rows, x, memory)
    for lang in sorted({r["lang"] for r in rows}):
        other = seconds.get(lang) or seconds.get("others")
        many = sorted((r for r in rows if r["lang"] == lang), key=lambda r: r["end"] - r["start"]) if other else []
        for k in range(0, len(many), batch):
            part = many[k : k + batch]
            for r, text in zip(part, other.transcribe([x[r["start"] : r["end"]] for r in part], [lang] * len(part))):
                r["second"] = text
    out = []
    for r in rows:
        said = r.pop("said")
        if "second" not in r:
            continue
        r["cer"] = round(disagreement(r["second"], r["text"], r["lang"]), 1)
        if said and r["lang"] in ("ps", "fa") and r["cer"] < 40:  # the word memory costs time: only where it may be of use
            r["text"] = remember(said, memory, r["lang"])[0]
            r["cer"] = round(disagreement(r["second"], r["text"], r["lang"]), 1)
        out.append(r)
    return out


# ---------------------------------------------------------------- what is worth training on
def choose(rows: list[dict], max_cer: dict = MAX_CER, again: int = 2, run: int = 5) -> tuple[list[dict], collections.Counter]:
    """The rows to train on, and why the others were left out.

    Advertisements, jingles and news read twice: a clip is left out when most of its runs of ``run`` words were already taken ``again`` times.
    """
    seen, kept, why = collections.Counter(), [], collections.Counter()
    for r in rows:
        text = clean(r["text"], r["lang"])
        words = score_form(text, r["lang"]).split()
        runs = {" ".join(words[k : k + run]) for k in range(max(1, len(words) - run + 1))}
        if r["cer"] > max_cer.get(r["lang"], 0):
            why["two texts"] += 1
        elif len(words) < 3:
            why["few words"] += 1
        elif 2 * sum(seen[w] >= again for w in runs) > len(runs):
            why["heard before"] += 1
        else:
            seen.update(runs)
            kept.append({**r, "text": text})
    return kept, why


def fair(rows: list[dict], station_hours: float, lang_share: dict) -> list[dict]:
    """No station gives more than ``station_hours``, and no other language more than its share of the Pashto."""
    long = lambda r: (r["end"] - r["start"]) / SAMPLE_RATE / 3600
    had, out = collections.Counter(), []
    for r in rows:
        if had[r["station"]] + long(r) <= station_hours:
            had[r["station"]] += long(r)
            out.append(r)
    ps = sum(long(r) for r in out if r["lang"] == "ps")
    had.clear()
    kept = []
    for r in out:
        if r["lang"] == "ps" or had[r["lang"]] + long(r) <= max(1.0, ps * lang_share.get(r["lang"], 0)):
            had[r["lang"]] += long(r)
            kept.append(r)
    return kept


# ---------------------------------------------------------------- the store on Hugging Face
class Store:
    def __init__(self, repo: str, folder: Path, into: str = "heard"):
        from huggingface_hub import HfApi

        self.api, self.repo, self.folder, self.into = HfApi(), repo, Path(folder), into

    def names(self) -> dict[str, int]:
        """Every file and its size."""
        return {f.path: f.size for f in self.api.list_repo_tree(self.repo, repo_type="dataset", recursive=True) if hasattr(f, "size")}

    def get(self, name: str) -> Path:
        return Path(self.api.hf_hub_download(self.repo, name, repo_type="dataset", local_dir=self.folder))

    def put(self, folder: Path):
        self.api.upload_folder(repo_id=self.repo, repo_type="dataset", folder_path=folder, path_in_repo=self.into, commit_message="what was said")


def recordings(names: dict[str, int]) -> list[str]:
    return in_turn([n for n, size in names.items() if n.startswith("air/") and n.endswith(".ogg") and size >= SMALLEST])


def hear_all(store, model, seconds, memory, out: Path, part=(1, 1), minutes=1e9, every=600.0, first=None) -> float:
    """Writes down one share of what nobody has written down yet. Returns the hours heard."""
    from .audio import read_audio

    names, began, sent, hours = store.names(), time.time(), time.time(), 0.0
    # By name, not by place in the list: the other card may have sent some already when this one asks.
    done = lambda n: heard_name(n) in names or heard_name(n).replace("heard/", DRAFTS, 1) in names
    todo = [n for n in recordings(names) if not done(n) and zlib.crc32(n[::-1].encode()) % part[1] == part[0] - 1]
    fresh, used = out / f"fresh-{part[0]}", 0
    print(f"{len(todo)} recordings to write down", flush=True)
    with ThreadPoolExecutor(2) as pool:

        def load(name):
            path = store.get(name)
            try:
                return read_audio(path)
            finally:
                path.unlink(missing_ok=True)

        ahead = collections.deque()
        for k in range(len(todo)):
            while len(ahead) < 3 and k + len(ahead) < len(todo):
                ahead.append(pool.submit(load, todo[k + len(ahead)]))
            name, one = todo[k], ahead.popleft()
            try:
                x = one.result()
                rows = write_down(model, seconds, x, memory, first=first)
            except Exception as e:  # one broken recording out of hundreds
                print(f"WARNING: {name}: {type(e).__name__}: {str(e)[:200]}", flush=True)
                continue
            dst = fresh / heard_name(name).split("/", 1)[1]
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8")
            hours, used = hours + len(x) / SAMPLE_RATE / 3600, used + 1
            if used % 5 == 1:
                good = sum(r["cer"] <= MAX_CER[r["lang"]] for r in rows)
                print(f"{name}: {len(rows)} clips, {good} good; {used} of {len(todo)}, {hours:.1f} h after {(time.time() - began) / 60:.0f} min", flush=True)
            if time.time() - sent > every:
                send(store, fresh)
                sent = time.time()
            if time.time() - began > minutes * 60:
                print("the time for this is over; the rest comes in another session", flush=True)
                break
    if used:
        send(store, fresh)
    print(f"{hours:.1f} h of radio written down", flush=True)
    return hours


def send(store, folder: Path, tries=4):
    """Two cards may write at once; then the second asks again."""
    for k in range(tries):
        try:
            return store.put(folder)
        except Exception as e:
            print(f"WARNING: upload: {type(e).__name__}: {str(e)[:200]}", flush=True)
            time.sleep(5 * 2**k)


def pack_all(store, out: Path, packs: Path, station_hours=20.0, lang_share=None, workers=4, held_texts=frozenset(), here: Path | None = None) -> dict:
    """Packs of everything written down that is worth training on. ``here``: texts of this session that may not have been sent."""
    from .audio import read_audio
    from .packs import write_pack

    names = store.names()
    mine = {"heard/" + str(p.relative_to(f)): p for f in (here or out).glob("fresh-*") for p in f.rglob("*.jsonl")}
    draft = lambda n: heard_name(n).replace("heard/", DRAFTS, 1)
    todo = [n for n in recordings(names) if not held(n) and (heard_name(n) in names or heard_name(n) in mine or draft(n) in names)]

    def texts(name):
        path = mine.get(heard_name(name)) or store.get(heard_name(name) if heard_name(name) in names else draft(name))
        return [dict(json.loads(l), air=name, station=name.split("/")[1]) for l in path.read_text(encoding="utf-8").splitlines()]

    with ThreadPoolExecutor(8) as pool:
        rows = [r for many in pool.map(texts, todo) for r in many]
    kept, why = choose(rows)
    kept = fair(kept, station_hours, lang_share or {"fa": 0.6, "ar": 0.3, "en": 0.3})
    by = collections.defaultdict(list)
    for r in kept:
        by[(r["air"], r["lang"])].append(r)

    def one(item):
        (air, lang), many = item
        path = store.get(air)
        x = (np.clip(read_audio(path), -1, 1) * 32767).astype(np.int16)
        dst = packs / f"radio-{air.split('/')[1]}-{Path(air).stem}-{lang}"
        clips = ((f"{Path(air).stem}-{r['start']}", x[r["start"] : r["end"]], r["text"]) for r in many)
        return write_pack(dst, clips, held_texts, lang, "radio", "the station's; private")

    hours = 0.0
    with ThreadPoolExecutor(workers) as pool:
        for r in pool.map(one, by.items()):
            hours += r["hours"]
    shutil.rmtree(store.folder / "air", ignore_errors=True)
    long = collections.Counter()
    for r in kept:
        long[r["lang"]] += (r["end"] - r["start"]) / SAMPLE_RATE / 3600
        long[r["station"]] += (r["end"] - r["start"]) / SAMPLE_RATE / 3600
    print(f"radio: {len(kept)} of {len(rows)} clips, {hours:.1f} h; left out: {dict(why)}; hours: { {k: round(v, 1) for k, v in long.most_common()} }", flush=True)
    return dict(clips=len(kept), hours=hours)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    h, k = sub.add_parser("hear"), sub.add_parser("pack")
    for q in (h, k):
        q.add_argument("--repo", required=True)
        q.add_argument("--out", type=Path, required=True)
    h.add_argument("--model", required=True)
    h.add_argument("--second", action="append", required=True, help="LANG=kind:path; LANG may be others")
    h.add_argument("--first", help="the model ours began as")
    h.add_argument("--part", default="1/1")
    h.add_argument("--into", choices=("heard", "drafts"), default="heard", help="drafts: another folder, for texts that are to be corrected")
    h.add_argument("--minutes", type=float, default=1e9)
    k.add_argument("--packs", type=Path, required=True)
    k.add_argument("--station-hours", type=float, default=20.0)
    k.add_argument("--held", action="append", default=[], help="manifests whose texts must not be trained on")
    a = p.parse_args(argv)
    store = Store(a.repo, a.out / f"store-{a.cmd}-{os.getpid()}", getattr(a, "into", "heard"))
    if a.cmd == "hear":
        from .models import load
        from .words import memories

        seconds = {s.split("=", 1)[0]: load(s.split("=", 1)[1]) for s in a.second}
        hear_all(store, load(a.model), seconds, memories(), a.out, tuple(map(int, a.part.split("/"))), a.minutes, first=load(a.first) if a.first else None)
    else:
        from .packs import held_texts

        pack_all(store, a.out, a.packs, a.station_hours, held_texts=frozenset(held_texts(a.held)))


if __name__ == "__main__":
    main()

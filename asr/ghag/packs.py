"""Speech in bulk: thousands of short clips in one file, with a manifest beside it.

    python -m ghag.packs --out data/packs --cv26 web --cv24 300 --libri 14

``NAME.bin`` holds FLAC clips one after another and ``NAME.jsonl`` the usual
manifest rows, whose ``audio`` is an address inside the .bin
(``audio.slice_of``). Packs are finished one by one and in parallel, so a
training run may start on the first ones while the rest are still coming.

Eight public collections, all without a daily limit:

- ``cv26``: Common Voice 26 Pashto, the official split: 247,000 different
  sentences, 302 hours (kaggle.com/datasets/karimnaimy/pashto-common-voice-26-0-preprocessed).
- ``cv24``: a million clips of Common Voice 24 Pashto, up to 1,136 hours
  (huggingface.co/datasets/Adnan666/pashto-cv24-1m-processed). It carries no
  names of clips or speakers, so its text alone keeps it apart from our tests.
- ``libri``: LibriSpeech's first hundred hours of English
  (huggingface.co/datasets/openslr/librispeech_asr). Without it eight hours of
  English would be repeated until the model knows them by heart.
- ``neyshekar``: 90 hours of Persian, written with care (CC0, huggingface.co/datasets/shekar-ai/Neyshekar).
- ``facv``: up to 324 hours of Common Voice 25 Persian (huggingface.co/datasets/Peacockery/farsi-asr-corpus-v4;
  its other parts are left alone, because a commercial service wrote their texts).
- ``arcv``: Arabic of Common Voice 18 that more people approved than refused
  (huggingface.co/datasets/MohamedRashad/common-voice-18-arabic).
- ``encv``: up to 1,800 hours of Common Voice 17 English in all accents of the world, checked by two listeners;
  ``arcv17``: the 28,000 checked clips of its Arabic (huggingface.co/datasets/fixie-ai/common_voice_17_0;
  its column ``continuation`` was written by a machine and is left alone).
"""

from __future__ import annotations

import argparse
import collections
import io
import json
import os
import random
import shutil
import time
import urllib.request
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path

import numpy as np

from .text import clean, reject_reason

CV26 = "https://www.kaggle.com/api/v1/datasets/download/karimnaimy/pashto-common-voice-26-0-preprocessed/"
CV26_PARTS = {"train": 60, "dev": 6, "test": 6}
CV24 = "hf://Adnan666/pashto-cv24-1m-processed/"
LIBRI = [f"hf://openslr/librispeech_asr/clean/train.100/{i:04d}.parquet" for i in range(14)]
NEYSHEKAR = [f"hf://shekar-ai/Neyshekar/data/train-{i:05d}-of-00022.parquet" for i in range(22)]
FACV = [f"hf://Peacockery/farsi-asr-corpus-v4/version=0/corpus=common_voice_25_0/split=train/language=fas_Arab/part-{i:05d}.parquet" for i in range(287)]
ARCV = [f"hf://MohamedRashad/common-voice-18-arabic/data/other-{i:05d}-of-00003.parquet" for i in range(3)]
ENCV = [f"hf://fixie-ai/common_voice_17_0/en/validated-{i:05d}-of-00138.parquet" for i in range(138)]
ARCV17 = [f"hf://fixie-ai/common_voice_17_0/ar/train-{i:05d}-of-00008.parquet" for i in range(8)]
CV24_PARTS = [f"chunk_refined_1m_v1_{c}/train-{i:05d}-of-00006.parquet" for i in range(6) for c in range(50)]
WHISPER_TOKENIZER = "https://huggingface.co/openai/whisper-small/resolve/main/tokenizer.json"  # public, needs no token
MIN_S, MAX_S = 0.8, 20.0


def flac(x: np.ndarray) -> bytes:
    import soundfile as sf

    f = io.BytesIO()
    sf.write(f, x, 16000, format="FLAC", subtype="PCM_16", compression_level=0.0)
    return f.getvalue()


def fetch(url: str, dst: Path, tries: int = 4) -> Path:
    """Downloads to a file that only gets its name when it is whole. ``hf://owner/dataset/file`` is on Hugging Face."""
    if dst.exists():
        return dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp = dst.with_name(dst.name + ".part")
    for k in range(tries):
        try:
            if url.startswith("hf://"):
                from huggingface_hub import hf_hub_download

                owner, name, file = url[5:].split("/", 2)
                # Its own folder, or a finished download would stay in the cache as well.
                Path(hf_hub_download(f"{owner}/{name}", file, repo_type="dataset", local_dir=tmp)).rename(dst)
                shutil.rmtree(tmp, ignore_errors=True)
                return dst
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "ghag"}), timeout=60) as r, open(tmp, "wb") as f:
                shutil.copyfileobj(r, f, 1 << 20)
                size = r.headers.get("Content-Length")
            if size and tmp.stat().st_size != int(size):
                raise OSError(f"{tmp.stat().st_size} of {size} bytes")
            tmp.rename(dst)
            return dst
        except OSError as e:  # what Hugging Face's library raises is one as well
            if k == tries - 1:
                raise
            print(f"{dst.name}: {type(e).__name__}: {str(e)[:200]}; trying again", flush=True)
            time.sleep(5 * 2**k)


def write_pack(dst: Path, clips, held: frozenset, lang: str, source: str, license: str) -> dict:
    """``clips`` gives (name, int16 sound at 16 kHz, text as published)."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp, rows, dropped, at = dst.with_suffix(".tmp"), [], collections.Counter(), 0
    with open(tmp, "wb") as f:
        for name, x, raw in clips:
            why, dur = reject_reason(raw, lang), len(x) / 16000
            text = clean(raw, lang)
            if not why and text in held:
                why = "in a test set"
            if not why and not MIN_S <= dur <= MAX_S:
                why = "length"
            if not why and not 1.5 < len(text) / dur < 30:
                why = "pace"
            if not why and np.abs(x).max(initial=0) < 200:
                why = "silent"
            if why:
                dropped[why] += 1
                continue
            data = flac(x)
            f.write(data)
            rows.append(dict(audio=f"{dst.with_suffix('.bin').resolve()}#{at}+{len(data)}", duration=round(dur, 3), text=text,
                             lang=lang, source=source, split="train", speaker=None, license=license, clip=name))
            at += len(data)
    tmp.rename(dst.with_suffix(".bin"))
    listing = dst.with_suffix(".jsonl.tmp")
    listing.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8")
    listing.rename(dst.with_suffix(".jsonl"))  # last, so that a pack with a listing is whole
    return dict(pack=dst.name, clips=len(rows), hours=round(sum(r["duration"] for r in rows) / 3600, 2), dropped=dict(dropped))


# ---------------------------------------------------------------- the collections
def arrow_clips(path):
    import pyarrow as pa

    with pa.memory_map(str(path)) as m:
        for b in pa.ipc.open_stream(m):
            for name, x, text in zip(b.column("clip_id").to_pylist(), b.column("audio"), b.column("sentence").to_pylist()):
                yield name, np.frombuffer(x.as_buffer(), np.int16), text or ""


def whisper_text(tokenizer: Path):
    """The texts of ``cv24`` are stored as numbers of Whisper's tokenizer."""
    t = json.loads(Path(tokenizer).read_text(encoding="utf-8"))
    names = {i: s for s, i in t["model"]["vocab"].items()}
    skip = {a["id"] for a in t["added_tokens"]}
    keep = list(range(33, 127)) + list(range(161, 173)) + list(range(174, 256))
    back = {chr(b): b for b in keep} | {chr(256 + n): b for n, b in enumerate(b for b in range(256) if b not in keep)}

    def decode(ids):
        return bytes(back[c] for i in ids if i not in skip for c in names[i]).decode("utf-8", "replace")

    return decode


def parquet_clips(path, tokenizer):
    import pyarrow.parquet as pq

    decode = whisper_text(tokenizer)
    n = 0
    for b in pq.ParquetFile(path).iter_batches(batch_size=200):
        x = b.column("input_values")
        sound, at = x.values.to_numpy(), x.offsets.to_numpy()
        for i, ids in enumerate(b.column("labels").to_pylist()):
            yield f"{Path(path).stem}-{n}", sound[at[i] : at[i + 1]], decode(ids)
            n += 1


def libri_clips(path):
    import pyarrow.parquet as pq

    from .audio import read_audio

    for b in pq.ParquetFile(path).iter_batches(batch_size=100, columns=["audio", "text", "id"]):
        for r in b.to_pylist():
            yield r["id"], (read_audio(r["audio"]["bytes"]) * 32767).astype(np.int16), r["text"].lower()


def sound_clips(path, columns=("audio", "text"), wanted=lambda r: True, votes=()):
    """Any parquet file with sound files and their texts. A clip that cannot be read is left out."""
    import pyarrow.parquet as pq

    from .audio import read_audio

    n = 0
    for b in pq.ParquetFile(path).iter_batches(batch_size=100, columns=[*columns, *votes]):
        for r in b.to_pylist():
            n += 1
            if not wanted(r):
                continue
            data = r[columns[0]]
            data = data["bytes"] if isinstance(data, dict) else np.array(data, np.int8).tobytes()
            try:
                x = read_audio(data)
            except Exception:
                continue
            yield f"{Path(path).stem}-{n}", (np.clip(x, -1, 1) * 32767).astype(np.int16), r[columns[1]] or ""


def persian_clips(path):
    """The texts of ``facv`` have lost the thin spaces inside the words."""
    from .words import apart, memory

    words = memory("fa")
    for name, x, text in sound_clips(path, ("audio_bytes", "text")):
        yield name, x, apart(clean(text, "fa"), words) if not reject_reason(text, "fa") else text


def make(job: dict) -> dict:
    """One file of a collection into one pack."""
    dst, src, held = Path(job["dst"]), job["src"], job["held"]
    held = frozenset(Path(held).read_text(encoding="utf-8").split("\n")) if held else frozenset()
    if dst.with_suffix(".jsonl").exists():
        return dict(pack=dst.name, clips=0, hours=0, dropped={"done before": 1})
    mine = None
    if "://" in src:
        src = mine = fetch(src, dst.with_suffix(".src"))
    try:
        if job["kind"] == "cv26":
            return write_pack(dst, arrow_clips(src), held, "ps", "cv26", "CC-BY-SA-4.0")
        if job["kind"] == "libri":
            return write_pack(dst, libri_clips(src), held, "en", "libri", "CC-BY-4.0")
        if job["kind"] == "neyshekar":
            return write_pack(dst, sound_clips(src), held, "fa", "neyshekar", "CC0-1.0")
        if job["kind"] == "facv":
            return write_pack(dst, persian_clips(src), held, "fa", "facv", "CC0-1.0")
        if job["kind"] == "arcv":
            liked = sound_clips(src, ("audio", "sentence"), lambda r: r["up_votes"] > r["down_votes"], ("up_votes", "down_votes"))
            return write_pack(dst, liked, held, "ar", "arcv", "CC0-1.0")
        if job["kind"] in ("encv", "arcv17"):
            liked = sound_clips(src, ("audio", "sentence"), lambda r: r["up_votes"] > r["down_votes"], ("up_votes", "down_votes"))
            return write_pack(dst, liked, held, job["kind"][:2], job["kind"], "CC0-1.0")
        return write_pack(dst, parquet_clips(src, job["tokenizer"]), held, "ps", "cv24", "CC0-1.0")
    finally:
        if mine:
            mine.unlink(missing_ok=True)


def size(folder) -> float:
    """What a folder holds, in GB. Files may come and go meanwhile."""
    whole = 0
    for here, _, names in os.walk(folder):
        for n in names:
            try:
                whole += os.lstat(os.path.join(here, n)).st_size
            except OSError:
                pass
    return whole / 1e9


def run(jobs: list[dict], workers: int, room_gb: float = 5.0, rounds: int = 4, rest: float = 60.0, most: tuple[Path, float] | None = None) -> None:
    """Works the jobs off. Files that failed get another round after a while: a server that has had enough of us calms down."""
    for k in range(rounds):
        jobs = once(jobs, workers, room_gb, most)
        if not jobs or k == rounds - 1:
            break
        print(f"WARNING: {len(jobs)} files failed, once more in {rest * 2**k:.0f} s", flush=True)
        time.sleep(rest * 2**k)


def once(jobs: list[dict], workers: int, room_gb: float, most: tuple[Path, float] | None = None) -> list[dict]:
    """Returns the jobs that failed. Stops early rather than fill the disk.

    ``most`` is a folder and how many GB it may hold: Kaggle ends a notebook that uses more
    than its share of a disk, while the disk itself still shows two thousand free.
    """
    t, hours, dropped, failed = time.time(), 0.0, collections.Counter(), []
    with ProcessPoolExecutor(workers) as pool:
        waiting, todo = {}, iter(jobs)
        out = Path(jobs[0]["dst"]).parent if jobs else Path(".")
        out.mkdir(parents=True, exist_ok=True)

        def more():
            if shutil.disk_usage(out).free < (room_gb + 0.9 * (len(waiting) + 1)) * 1e9:
                return False
            if most and size(most[0]) + 0.9 * (len(waiting) + 1) > most[1]:
                return False
            job = next(todo, None)
            if job:
                waiting[pool.submit(make, job)] = job
            return job is not None

        while len(waiting) < workers and more():
            pass
        while waiting:
            f = next(as_completed(waiting))
            job = waiting.pop(f)
            try:
                r = f.result()
                hours += r["hours"]
                dropped.update(r["dropped"])
                print(f"{r['pack']}: {r['clips']} clips, {r['hours']} h; together {hours:.0f} h after {time.time() - t:.0f} s", flush=True)
            except Exception as e:  # one bad file out of hundreds
                failed.append(job)
                print(f"WARNING: {Path(job['dst']).name} failed: {type(e).__name__}: {str(e)[:300]}", flush=True)
            while len(waiting) < workers and more():
                pass
    print(f"{hours:.0f} h of speech in packs; left out: {dict(dropped)}", flush=True)
    return failed


def held_texts(manifests) -> set[str]:
    out = set()
    for m in manifests:
        if Path(m).exists():
            out |= {json.loads(l)["text"] for l in open(m, encoding="utf-8") if l.strip()}
    return out


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--out", type=Path, default=Path("data/packs"))
    p.add_argument("--cv26", nargs="?", const="web", help="folder of the Kaggle dataset; downloads it when no folder is given")
    p.add_argument("--cv24", type=int, default=0, metavar="N", help="how many of its 300 files, 3.8 h each")
    p.add_argument("--cv24-from", type=int, default=0, metavar="N", help="the first of them; after the last comes the first again")
    p.add_argument("--libri", type=int, default=0, metavar="N", help="how many of its 14 files, 7 h each")
    p.add_argument("--neyshekar", type=int, default=0, metavar="N", help="how many of its 22 files, 4 h each")
    p.add_argument("--facv", type=int, default=0, metavar="N", help="how many of its 287 files, 1.1 h each")
    p.add_argument("--facv-from", type=int, default=0, metavar="N")
    p.add_argument("--arcv", type=int, default=0, metavar="N", help="how many of its 3 files")
    p.add_argument("--encv", type=int, default=0, metavar="N", help="how many of its 138 files, 18 h each")
    p.add_argument("--encv-from", type=int, default=0, metavar="N")
    p.add_argument("--arcv17", type=int, default=0, metavar="N", help="how many of its 8 files, 4 h each")
    p.add_argument("--room", type=float, default=5.0, metavar="GB", help="stop when the disk has no more than this left")
    p.add_argument("--most", type=float, metavar="GB", help="stop when the folder --within holds this much")
    p.add_argument("--within", type=Path, help="the folder counted for --most; by default the one of the packs")
    p.add_argument("--held", action="append", default=[], help="manifests of dev and test sets, whose texts must stay out")
    p.add_argument("--workers", type=int, default=os.cpu_count() or 4)
    p.add_argument("--rounds", type=int, default=4, help="how often to try the files that failed")
    a = p.parse_args(argv)
    a.out.mkdir(parents=True, exist_ok=True)
    jobs, held = [], a.out / "held.txt"
    held.write_text("\n".join(sorted(held_texts(a.held))), encoding="utf-8")
    if a.cv26:
        n = CV26_PARTS["train"]
        names = [f"train/data-{i:05d}-of-{n:05d}.arrow" for i in range(n)]
        root = None
        if a.cv26 != "web":
            root = next((q.parent.parent for q in sorted(Path(a.cv26).rglob("data-00000-of-00060.arrow"))), None)
            if root is None:
                print(f"no Common Voice 26 under {a.cv26}; downloading it", flush=True)
        jobs += [dict(kind="cv26", src=str(root / x) if root else CV26 + x.replace("/", "%2F"), dst=str(a.out / f"cv26-{i:03d}"), held=str(held))
                 for i, x in enumerate(names)]
    if a.cv24:
        tok = str(fetch(WHISPER_TOKENIZER, a.out / "whisper-tokenizer.json"))
        names = [(k % len(CV24_PARTS), CV24_PARTS[k % len(CV24_PARTS)]) for k in range(a.cv24_from, a.cv24_from + min(a.cv24, len(CV24_PARTS)))]
        jobs += [dict(kind="cv24", src=CV24 + x, dst=str(a.out / f"cv24-{i:03d}"), held=str(held), tokenizer=tok) for i, x in names]
    jobs += [dict(kind="libri", src=x, dst=str(a.out / f"libri-{i:03d}"), held=str(held)) for i, x in enumerate(LIBRI[: a.libri])]
    jobs += [dict(kind="neyshekar", src=x, dst=str(a.out / f"neyshekar-{i:03d}"), held=str(held)) for i, x in enumerate(NEYSHEKAR[: a.neyshekar])]
    jobs += [dict(kind="facv", src=FACV[k % len(FACV)], dst=str(a.out / f"facv-{k % len(FACV):03d}"), held=str(held))
             for k in range(a.facv_from, a.facv_from + min(a.facv, len(FACV)))]
    jobs += [dict(kind="arcv", src=x, dst=str(a.out / f"arcv-{i:03d}"), held=str(held)) for i, x in enumerate(ARCV[: a.arcv])]
    jobs += [dict(kind="encv", src=ENCV[k % len(ENCV)], dst=str(a.out / f"encv-{k % len(ENCV):03d}"), held=str(held))
             for k in range(a.encv_from, a.encv_from + min(a.encv, len(ENCV)))]
    jobs += [dict(kind="arcv17", src=x, dst=str(a.out / f"arcv17-{i:03d}"), held=str(held)) for i, x in enumerate(ARCV17[: a.arcv17])]
    random.Random(0).shuffle(jobs)  # some of each from the start
    run(jobs, a.workers, a.room, a.rounds, most=(a.within or a.out, a.most) if a.most else None)


if __name__ == "__main__":
    main()

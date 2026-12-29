"""Downloads open speech data and writes training manifests.

    python -m ghag.data --out data --sources fleurs,omni,cv22
    python -m ghag.data --out data --mozilla small        # needs MDC_API_KEY, about 3 GB
    python -m ghag.data --out data --mozilla small,full   # full Common Voice, 106 GB packed
    python -m ghag.data --out data --folder tv=/my/clips  # your own clips and texts

One JSON line per clip:
{"audio": path, "duration": s, "text": label, "raw": as published, "lang", "source",
 "split": train|dev|test|unchecked, "speaker", "license"}
"""

from __future__ import annotations

import argparse
import collections
import csv
import io
import json
import os
import tarfile
import time
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from .bigcv import RemoteFile, spread, take_part
from .text import clean, reject_reason

FLEURS = {"ps": "ps_af", "fa": "fa_ir", "ar": "ar_eg", "en": "en_us"}
FLEURS_SPLITS = {"train": "train", "validation": "dev", "test": "test"}
# Southern, Northern and Central Pashto: spontaneous answers, 25-45 s each.
OMNI = ("pbt_Arab", "pbu_Arab", "pst_Arab")
MIN_S, MAX_S = 0.5, 60.0
LONG_S = 600.0  # a long answer to train on is cut at its pauses later (``align.py``)


def hf_file(repo: str, name: str) -> str:
    from huggingface_hub import hf_hub_download

    return hf_hub_download(repo, name, repo_type="dataset")


def hf_list(repo: str, prefix: str) -> list[str]:
    from huggingface_hub import HfApi

    tree = HfApi().list_repo_tree(repo, prefix, repo_type="dataset", recursive=True)
    names = sorted(f.path for f in tree if hasattr(f, "size"))
    if not names:
        raise FileNotFoundError(f"nothing under {repo}/{prefix}")
    return names


class Writer:
    """Checks each clip, stores it and counts what was dropped and why."""

    def __init__(self, out: Path):
        self.out, self.rows, self.dropped = out, [], collections.Counter()

    def label(self, raw, lang, source):
        why = reject_reason(raw, lang)
        if why:
            self.dropped[f"{source}/{lang}: {why}"] += 1
            return None
        return clean(raw, lang)

    def add(self, path, duration, raw, lang, source, split, speaker, license):
        text = self.label(raw, lang, source)
        if text is None:
            return
        if not MIN_S <= duration <= (LONG_S if split == "train" else MAX_S):
            self.dropped[f"{source}/{lang}: length"] += 1
            return
        if len(text) / duration > 30:  # nobody speaks 30 letters a second
            self.dropped[f"{source}/{lang}: too fast"] += 1
            return
        self.rows.append(
            dict(audio=str(path), duration=round(duration, 3), text=text, raw=raw, lang=lang,
                 source=source, split=split, speaker=speaker, license=license)
        )

    def store(self, name, data: bytes):
        """Saves clip bytes as 16 kHz FLAC and returns (path, seconds)."""
        import soundfile as sf

        from .audio import read_audio

        path = (self.out / "audio" / f"{name}.flac").resolve()
        if path.exists():
            return path, sf.info(str(path)).duration
        path.parent.mkdir(parents=True, exist_ok=True)
        x = read_audio(data)
        tmp = path.with_suffix(".tmp")
        sf.write(str(tmp), x, 16000, format="FLAC", subtype="PCM_16")
        tmp.rename(path)
        return path, len(x) / 16000


def parquet_rows(path, limit=None):
    import pyarrow.parquet as pq

    n = 0
    for batch in pq.ParquetFile(path).iter_batches(batch_size=32):
        for r in batch.to_pylist():
            if limit is not None and n >= limit:
                return
            n += 1
            yield r


def add_fleurs(w: Writer, langs, splits, limit):
    for lang in langs:
        for name in hf_list("google/fleurs", f"parquet-data/{FLEURS[lang]}"):
            theirs = Path(name).name.split("-")[0]
            split = FLEURS_SPLITS[theirs]
            if split not in splits:
                continue
            for i, r in enumerate(parquet_rows(hf_file("google/fleurs", name), limit)):
                raw = r["raw_transcription"]
                if reject_reason(raw, lang):
                    w.label(raw, lang, "fleurs")
                    continue
                path, dur = w.store(f"fleurs/{lang}/{split}/{Path(name).stem}_{i:05d}", r["audio"]["bytes"])
                w.add(path, dur, raw, lang, "fleurs", split, None, "CC-BY-4.0")


def add_omni(w: Writer, langs, splits, limit):
    if "ps" not in langs:
        return
    for code in OMNI:
        for name in hf_list("facebook/omnilingual-asr-corpus", f"data/{code}"):
            split = Path(name).name.split("-")[0]
            if split not in splits:
                continue
            for i, r in enumerate(parquet_rows(hf_file("facebook/omnilingual-asr-corpus", name), limit)):
                raw = r["raw_text"] or ""
                if reject_reason(raw, "ps"):
                    w.label(raw, "ps", "omni")
                    continue
                path, dur = w.store(f"omni/{code}/{split}/{Path(name).stem}_{i:05d}", r["audio"]["bytes"])
                w.add(path, dur, raw, "ps", f"omni-{code[:3]}", split, f"{code}-{r['speaker_id']}", "CC-BY-4.0")


def read_tsv(path):
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def cv_split(tsv_dir: Path, lang: str, with_other=False) -> dict[str, tuple[str, dict]]:
    """clip name -> (split, row).

    Common Voice's own ``train`` keeps one recording per sentence and throws the
    rest away. Many voices saying one sentence is what an acoustic model needs, so
    every validated clip is used, minus any that shares a speaker or a sentence
    with dev or test. ``with_other`` adds clips nobody has voted on yet, as split
    ``unchecked``; run them through ``ghag.label check`` before training.
    """
    dev, test = read_tsv(tsv_dir / "dev.tsv"), read_tsv(tsv_dir / "test.tsv")
    held = dev + test
    speakers = {r["client_id"] for r in held}
    sentences = {clean(r["sentence"], lang) for r in held}
    out = {r["path"]: ("dev", r) for r in dev} | {r["path"]: ("test", r) for r in test}
    parts = [("train", "validated.tsv")] + ([("unchecked", "other.tsv")] if with_other else [])
    for split, name in parts:
        for r in read_tsv(tsv_dir / name):
            if r["path"] in out or r["client_id"] in speakers or clean(r["sentence"], lang) in sentences:
                continue
            out[r["path"]] = (split, r)
    return out


def separate(rows: list[dict]) -> list[dict]:
    """Drops training clips whose text or recording is in any dev or test set.

    Needed across sources: Common Voice 28 trains on clips that 22 tests with.
    """
    held = [r for r in rows if r["split"] in ("dev", "test")]
    texts = {(r["lang"], r["text"]) for r in held}
    files = {Path(r["audio"]).name for r in held if r["source"].startswith("cv")}
    return [r for r in rows if r["split"] in ("dev", "test")
            or ((r["lang"], r["text"]) not in texts and Path(r["audio"]).name not in files)]


def cap_repeats(rows: list[dict], most: int) -> list[dict]:
    """At most ``most`` recordings of one sentence, so few texts cannot dominate."""
    seen, out = collections.Counter(), []
    for r in rows:
        key = (r["lang"], r["text"])
        seen[key] += 1
        if r["split"] != "train" or seen[key] <= most:
            out.append(r)
    return out


def cv_durations(tsv_dir: Path) -> dict[str, float]:
    rows = read_tsv(tsv_dir / "clip_durations.tsv")
    return {r["clip"]: float(next(v for k, v in r.items() if k.startswith("duration"))) / 1000 for r in rows} if rows else {}


def add_cv_dir(w: Writer, root: Path, lang: str, splits, limit, source="cv"):
    """An unpacked Common Voice language folder (tsv files and ``clips/``)."""
    durs = cv_durations(root)
    n = collections.Counter()
    for name, (split, r) in cv_split(root, lang, (root / "other.tsv").exists()).items():
        path = root / "clips" / name
        if split not in splits or (limit is not None and n[split] >= limit) or not path.exists():
            continue
        n[split] += 1
        w.add(path.resolve(), durs[name], r["sentence"], lang, source, split, r["client_id"][:16], "CC0-1.0")


def add_cv22(w: Writer, langs, splits, limit):
    """Common Voice 22 from a public mirror that needs no account.

    The mirror packs only the official splits and ``other``; the remaining
    validated clips are in Mozilla's own archive (``--mozilla full``).
    """
    repo = "fsicoli/common_voice_22_0"
    for lang in langs:
        if lang == "en":  # tens of GB, and the base model already knows English
            continue
        root = w.out / "cv22" / lang
        (root / "clips").mkdir(parents=True, exist_ok=True)
        tables = ["dev", "test", "validated", "clip_durations"] + (["other"] if lang == "ps" else [])
        for t in tables:
            if not (root / f"{t}.tsv").exists():
                (root / f"{t}.tsv").write_bytes(Path(hf_file(repo, f"transcript/{lang}/{t}.tsv")).read_bytes())
        wanted = {name for name, (s, _) in cv_split(root, lang, lang == "ps").items() if s in splits}
        need = {"train": "train", "dev": "dev", "test": "test", "other": "unchecked"}
        for tar in hf_list(repo, f"audio/{lang}"):
            part = tar.split("/")[2]
            if need.get(part) not in splits or (part == "other" and lang != "ps"):
                continue
            with tarfile.open(hf_file(repo, tar)) as tf:
                for m in tf:
                    name = Path(m.name).name
                    dst = root / "clips" / name
                    if m.isfile() and name in wanted and not dst.exists():
                        dst.write_bytes(tf.extractfile(m).read())
        add_cv_dir(w, root, lang, splits, limit, "cv22")


# ---------------------------------------------------------------- Mozilla Data Collective
# All CC0. Free account, one click on each dataset's page to accept its terms.
# Most useful first, in case the server allows only some of them today.
MOZILLA_SMALL = {
    "presenters": "cmvgn9zo7000x07o4w7lexs8z",  # 8.9 h, five regions, report style
    "vlog": "cmw55bnm300vs07nukjj2iykd",  # 1.9 h, street noise, spontaneous
    "av": "cmuzrhfbd006l07nxoe3inrzq",  # 12.7 h, nine speakers
    "books": "cmvgn8l8u000t08nwtq4u9tr6",  # 5.5 h, narration
    "spontaneous": "cmxnwwv3n00he06mn3uug53ec",  # Common Voice, answers to questions
    "poetry": "cmw24dnk8000q08mqbqk2x6kz",  # 0.6 h, recited poems
}
MOZILLA_FULL = "cmxnwyrtq00hl06mnd2vqupqy"  # Common Voice Scripted Speech 28.0 - Pashto, 98 GB
FULL_HOURS = 3400  # validated in it


def retry_after(response) -> float | None:
    """Seconds the server asks us to wait, from the header or the JSON body."""
    if response is None:
        return None
    try:
        body = response.json()
    except ValueError:
        body = {}
    for v in (response.headers.get("Retry-After"), body.get("retryAfter") if isinstance(body, dict) else None):
        try:
            return max(0.0, float(v))
        except (TypeError, ValueError):
            pass
    return None


class Mozilla:
    """Downloads that survive the server's rate limit.

    ``fetch`` may be called again for what is still missing. All waiting
    together stays under ``patience`` seconds: a rented GPU idles meanwhile.
    """

    def __init__(self, store: Path, patience: float):
        self.store, self.patience, self.got = store, patience, {}
        store.mkdir(parents=True, exist_ok=True)

    def unpack(self, id: str) -> str:
        from datacollective import download_dataset

        return download_dataset(id, str(self.store), extract=True, show_progress=False)

    def fetch(self, names: dict[str, str], wait: bool, get=None) -> dict[str, str]:
        """Returns what could not be had, and why. ``get`` maps an id to a folder."""
        try:
            from datacollective import RateLimitError
        except ImportError:
            return dict.fromkeys(names, "the library datacollective is not installed")

        get = get or self.unpack
        missing, pause = {}, 60.0
        for name, id in names.items():
            while name not in self.got:
                try:
                    self.got[name] = Path(get(id))
                    print(f"{name}: downloaded", flush=True)
                except PermissionError as e:
                    missing[name] = str(e)
                    break
                except RateLimitError as e:
                    said = e.response.text[:300] if e.response is not None else ""
                    need = max(retry_after(e.response) or pause, 5.0)
                    if not wait or need > self.patience:
                        missing[name] = f"rate limit, asked to wait {need:.0f} s. {said}"
                        if not wait:  # the others would be refused as well
                            return missing | {n: "not tried" for n in names if n not in self.got and n not in missing}
                        break
                    print(f"{name}: rate limit, waiting {need:.0f} s. {said}", flush=True)
                    time.sleep(need)
                    self.patience -= need
                    pause = min(pause * 2, 600)
                except Exception as e:  # a wrong key, a broken archive: the other sources are still worth training on
                    missing[name] = f"{type(e).__name__}: {str(e)[:300]}"
                    break
        return missing


def small_sets(which: set[str]) -> dict[str, str]:
    """The small sets that were asked for: ``small`` is all of them."""
    return {name: id for name, id in MOZILLA_SMALL.items() if name in which or "small" in which}


def add_mozilla(w: Writer, m: Mozilla, which: set[str], splits, limit, full_hours=400.0, full_minutes=75.0):
    small = small_sets(which)
    if small:
        missing = m.fetch(small, wait=True)
        for name in small:
            if name in m.got:
                try:
                    add_folder(w, m.got[name], name, "ps", splits, limit)
                except Exception as e:
                    missing[name] = f"{type(e).__name__}: {str(e)[:300]}"
        for name, why in missing.items():
            print(f"WARNING: going on without {name}: {why}", flush=True)
    if "full" in which:
        hours, root = full_hours, m.store / "cv28"

        def part(id):
            from datacollective.download import _get_download_plan

            plan = _get_download_plan(id, m.store / "cv28.tar.gz")
            # Twice what we want, to choose speakers and sentences from.
            take_part(RemoteFile(plan.download_url, plan.size_bytes), root, min(1, 2 * hours / FULL_HOURS), full_minutes)
            return root

        try:
            missing = m.fetch({"full": MOZILLA_FULL}, wait=True, get=part)
        except Exception as e:  # hours of rented GPU should not end for this
            missing = {"full": f"{type(e).__name__}: {e}"}
        if missing:
            print(f"WARNING: going on without Common Voice 28: {missing['full']}", flush=True)
            return
        have = {Path(r["audio"]).name for r in w.rows if r["source"] == "cv22"}
        before = len(w.rows)
        add_cv_dir(w, root, "ps", splits, limit, "cv28")
        new = [r for r in w.rows[before:] if Path(r["audio"]).name not in have]
        train = [r for r in new if r["split"] == "train"]
        w.rows[before:] = [r for r in new if r["split"] != "train"] + spread(cap_repeats(train, 12), hours)


# ---------------------------------------------------------------- any folder
AUDIO = {".wav", ".flac", ".mp3", ".ogg", ".opus", ".m4a", ".webm", ".mp4"}


def read_table(path: Path) -> list[dict]:
    text = path.read_text(encoding="utf-8-sig")
    if path.suffix == ".jsonl":
        return [json.loads(l) for l in text.split("\n") if l.strip()]  # splitlines() would also cut inside a text
    if path.suffix == ".json":
        d = json.loads(text)
        return d if isinstance(d, list) and d and isinstance(d[0], dict) else []
    head = text.split("\n", 1)[0]
    sep = max("\t,|;", key=head.count)
    quoting = csv.QUOTE_NONE if sep == "\t" else csv.QUOTE_MINIMAL
    return list(csv.DictReader(io.StringIO(text, newline=""), delimiter=sep, quoting=quoting))


def folder_pairs(root: Path, lang: str) -> list[tuple[Path, str]]:
    """Finds (audio file, transcript) pairs in a folder of unknown layout.

    Either a text file beside each clip, or a table with one column that names
    the clips and one that holds sentences in the language's script.
    """
    files = {p.name: p for p in sorted(root.rglob("*")) if p.suffix.lower() in AUDIO}
    stems = {p.stem: p for p in files.values()}
    beside = [(p, p.with_suffix(".txt")) for p in files.values()]
    beside = [(p, t.read_text(encoding="utf-8-sig")) for p, t in beside if t.exists()]
    best = beside
    for table in sorted(p for p in root.rglob("*") if p.suffix in (".tsv", ".csv", ".jsonl", ".json")):
        try:
            rows = read_table(table)
        except (UnicodeDecodeError, json.JSONDecodeError, csv.Error):
            continue
        if not rows:
            continue

        def clip(v):
            n = Path(str(v)).name
            return files.get(n) or stems.get(n) or stems.get(Path(n).stem)

        cols, probe = [k for k in rows[0] if k], rows[:200]
        hits = {c: sum(clip(r.get(c)) is not None for r in probe if r.get(c)) for c in cols}
        audio = max(hits, key=hits.get)
        if hits[audio] < len(probe) / 2:
            continue
        words = {c: sum(len(clean(str(r.get(c) or ""), lang).split()) for r in probe) for c in cols if c != audio}
        # Prefer a column that calls itself the text; a "source title" may be longer.
        named = [c for c in words if words[c] and any(k in c.lower() for k in ("text", "transcript", "sentence"))]
        text = max(named or words, key=words.get, default=None)
        if text is None or words[text] == 0:
            continue
        pairs = {clip(r[audio]): str(r[text] or "") for r in rows if r.get(audio) and clip(r[audio])}
        if len(pairs) > len(best):
            best = list(pairs.items())
    if not best:
        raise ValueError(f"no clip and transcript pairs recognised under {root}")
    return best


def seconds(path: Path) -> float:
    import soundfile as sf

    try:
        return sf.info(str(path)).duration
    except sf.LibsndfileError:
        from .audio import read_audio

        return len(read_audio(path)) / 16000


def add_folder(w: Writer, root: Path, name: str, lang: str, splits, limit):
    """Your own data, or a community corpus. 4 % goes to dev and 4 % to test."""
    pairs = folder_pairs(root, lang)
    print(f"{name}: {len(pairs)} clips with text; for example {pairs[0][0].name}: {pairs[0][1][:60]!r}")

    def length(pair):
        try:
            return seconds(pair[0])
        except RuntimeError:  # a video without sound, a broken file
            return None

    with ThreadPoolExecutor(os.cpu_count() or 1) as pool:  # videos are decoded whole
        lengths = list(pool.map(length, pairs[:limit]))
    for (path, raw), long in zip(pairs[:limit], lengths):
        bucket = zlib.crc32(clean(raw, lang).encode()) % 100
        split = "test" if bucket < 4 else "dev" if bucket < 8 else "train"
        if split in splits:
            if long is None:
                w.dropped[f"{name}/{lang}: no sound"] += 1
                continue
            w.add(path.resolve(), long, raw, lang, name, split, None, "see source")


ADDERS = {"fleurs": add_fleurs, "omni": add_omni, "cv22": add_cv22}


def summary(rows) -> str:
    h, n = collections.Counter(), collections.Counter()
    for r in rows:
        k = (r["lang"], r["source"], r["split"])
        h[k] += r["duration"] / 3600
        n[k] += 1
    lines = [f"{'lang':5}{'source':12}{'split':7}{'clips':>8}{'hours':>9}"]
    lines += [f"{k[0]:5}{k[1]:12}{k[2]:7}{n[k]:8}{h[k]:9.2f}" for k in sorted(h)]
    return "\n".join(lines)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--out", type=Path, default=Path("data"))
    p.add_argument("--sources", default="fleurs,omni,cv22", help="from: " + ",".join(ADDERS))
    p.add_argument("--langs", default="ps,fa,ar,en")
    p.add_argument("--splits", default="train,dev,test,unchecked")
    p.add_argument("--cv-dir", action="append", default=[], metavar="[LANG=]DIR", help="unpacked Common Voice folder")
    p.add_argument("--mozilla", default="", help=f"small, full, or some of {','.join(MOZILLA_SMALL)}; reads MDC_API_KEY")
    p.add_argument("--mozilla-wait", type=float, default=25, metavar="MINUTES", help="how long to sit out rate limits")
    p.add_argument("--full-hours", type=float, default=400, help="how much of Common Voice 28 to train on")
    p.add_argument("--full-minutes", type=float, default=75, help="longest time to spend on its download")
    p.add_argument("--folder", action="append", default=[], metavar="NAME[:LANG]=DIR", help="clips with their texts")
    p.add_argument("--max-repeats", type=int, default=12, help="recordings kept per sentence (train)")
    p.add_argument("--limit", type=int, help="clips per file, for a quick try")
    a = p.parse_args(argv)
    langs, splits = a.langs.split(","), set(a.splits.split(","))
    a.out.mkdir(parents=True, exist_ok=True)
    w = Writer(a.out)
    which = set(filter(None, a.mozilla.split(",")))
    if which - {"small", "full", *MOZILLA_SMALL}:
        p.error(f"--mozilla does not know {sorted(which - {'small', 'full', *MOZILLA_SMALL})}")
    m = Mozilla(a.out / "mozilla", a.mozilla_wait * 60) if which else None
    if small_sets(which):
        # First, so that a limit can pass while the other sources download.
        m.fetch(small_sets(which), wait=False)
    for s in filter(None, a.sources.split(",")):
        ADDERS[s](w, langs, splits, a.limit)
    for d in a.cv_dir:
        lang, _, path = d.rpartition("=")
        add_cv_dir(w, Path(path), lang or "ps", splits, a.limit)
    if which:
        add_mozilla(w, m, which, splits, a.limit, a.full_hours, a.full_minutes)
    for d in a.folder:
        name, eq, path = d.partition("=")
        if not eq:
            p.error("--folder needs NAME=DIR")
        name, _, lang = name.partition(":")
        add_folder(w, Path(path), name, lang or "ps", splits, a.limit)
    rows = cap_repeats(separate(w.rows), a.max_repeats)
    for split in sorted(splits):
        part = [r for r in rows if r["split"] == split]
        tmp = a.out / f"{split}.jsonl.tmp"  # a training that is already running may be looking
        tmp.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in part), encoding="utf-8")
        tmp.rename(a.out / f"{split}.jsonl")
    print(summary(rows))
    print("dropped:", dict(w.dropped))


if __name__ == "__main__":
    main()

"""Collects written Dari from the web and makes ``ghag/fa_words.bin`` from it (``ghag/words.py``).

    python tools/collect_dari.py /somewhere/with/10GB

The text is HPLT 2.0's Dari. Most of it was written in Iran, so all pages from Afghanistan
or about it are taken and count three times, beside three files of everything. Only words
and their counts are kept, no text.
"""

from __future__ import annotations

import argparse
import collections
import re
import sys
import unicodedata
from multiprocessing import Pool
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(HERE), str(HERE / "tools")]
from collect_words import SOFT, SPACE, grams, number  # noqa: E402
from ghag import text as T  # noqa: E402
from ghag.packs import fetch  # noqa: E402
from ghag.words import BITS, EDGE, FIRST, write  # noqa: E402

FILES, WHOLE = 38, (3, 17, 30)
URL = "hf://HPLT/HPLT2.0_cleaned/prs_Arab/train-{:05}-of-00038.parquet"
AFGHAN = re.compile("افغان|طالبان|کابل|کندهار|قندهار|ولسوال")
CUT = re.compile(f"[^{re.escape(T._LETTERS['fa'])} {SOFT}\u200c]+")
MOST_WORDS, PAIR, THREE, TIMES = 100_000, 12, 25, 3


def lines(page: str):
    page = T._MARKS.sub("", T._HIDDEN.sub("", unicodedata.normalize("NFKC", page))).translate(T._TABLES["fa"])
    for s in CUT.split(page):
        s = SPACE.sub(" ", s).strip()
        if " " in s:
            yield s


def extract(job) -> str:
    """One file's pages: those of Afghanistan, and all of them for a few files."""
    import pyarrow.parquet as pq

    i, work = job
    src, n = fetch(URL.format(i), work / f"h{i:02}.parquet"), [0, 0]
    with open(work / f"af{i:02}.txt", "w", encoding="utf-8") as af, open(work / f"all{i:02}.txt", "w", encoding="utf-8") as rest:
        for b in pq.ParquetFile(src).iter_batches(batch_size=500, columns=["text", "u"]):
            for page, url in zip(b.column(0).to_pylist(), b.column(1).to_pylist()):
                afghan = ".af/" in url or len(AFGHAN.findall(page)) > 2
                if afghan or i in WHOLE:
                    for l in lines(page):
                        (af if afghan else rest).write(l + "\n")
                    n[afghan] += 1
    src.unlink()
    return f"{i}: {n[1]} pages of Afghanistan, {n[0]} others"


def apart(found: collections.Counter, pairs: collections.Counter) -> dict[str, str]:
    """میشود -> می شود, as the training's labels have it."""
    out = {}
    for w in found:
        for p in ("نمی", "می"):
            if w.startswith(p) and len(w) > len(p) + 1 and pairs[p, w[len(p):]] >= 8:
                out[w] = f"{p} {w[len(p):]}"
                break
    return out


def count(path) -> tuple[collections.Counter, collections.Counter]:
    words, after = collections.Counter(), collections.Counter()
    for l in open(path, encoding="utf-8"):
        ws = l.split()
        words.update(ws)
        after.update((a, b) for a, b in zip(ws, ws[1:]) if a in ("می", "نمی"))
    return collections.Counter({w: n for w, n in words.items() if n > 1}), after


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("work", type=Path, help="folder for the downloads")
    p.add_argument("--out", type=Path, default=HERE / "ghag/fa_words.bin")
    p.add_argument("--workers", type=int, default=2)
    a = p.parse_args(argv)
    a.work.mkdir(parents=True, exist_ok=True)
    with Pool(a.workers) as pool:
        for said in pool.imap_unordered(extract, [(i, a.work) for i in range(FILES) if not (a.work / f"af{i:02}.txt").exists()]):
            print(said, flush=True)
        groups = [sorted(a.work.glob("af??.txt")), [p for p in sorted(a.work.glob("all??.txt")) if p.stat().st_size]]
        words, after = collections.Counter(), collections.Counter()
        for g, times in zip(groups, (TIMES, 1)):
            for w, two in pool.imap_unordered(count, g):
                for total, part in ((words, w), (after, two)):
                    for k, n in part.items():
                        total[k] += n * times
        rules = apart(words, after)
        for w, r in rules.items():
            for q in r.split():
                words[q] += words[w]
            del words[w]
        names = [w for w, _ in words.most_common(MOST_WORDS)]
        files = [f for f, _ in pool.imap(number, [(g, a.work / f"n{i}.npy", rules, names) for i, g in enumerate(groups)])]
    files = [files[0]] * TIMES + [files[1]]
    one = sum(np.bincount(np.load(f, mmap_mode="r"), minlength=1 << BITS) for f in files)
    print(f"{one[FIRST:].sum() / 1e6:.0f} million words, {len(rules)} verbs taken apart, for example", dict(list(rules.items())[:4]), flush=True)
    pairs, pair = grams(files, 2, PAIR, 4)
    threes, three = grams(files, 3, THREE, 8)
    print(write(a.out, names, one, pairs, pair, threes, three))


if __name__ == "__main__":
    main()

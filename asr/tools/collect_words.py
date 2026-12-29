"""Collects written Pashto from the web, and makes from it the files that know how Pashto is spelled.

    python tools/collect_words.py /somewhere/with/20GB

- ``ghag/ps_spelling.tsv``: one spelling for every word, for labels, captions and scores
- ``ghag/ps_words.bin``: which words exist, and which follow each other (``ghag/words.py``)
- ``data/ps_lexicon.bin``: the same for the radio app, smaller (``assets/`` and ``lib/captions/spelling.dart`` of its branch)

The text is FineWeb-2, HPLT 2.0, CC-100 and Wikipedia; only pages that tell the letters
ی ي ې ۍ ئ apart are counted, 474 million words without repeated lines. Only words and
their counts are kept, no text. Needs 16 GB of memory and about an hour.
"""

from __future__ import annotations

import argparse
import collections
import lzma
import math
import re
import struct
import sys
import unicodedata
from multiprocessing import Pool
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
from ghag import text as T  # noqa: E402
from ghag.packs import fetch  # noqa: E402
from ghag.words import BITS, EDGE, FIRST, write  # noqa: E402

HPLT = "hf://HPLT/HPLT2.0_cleaned/pbt_Arab/train-0000{}-of-00006.parquet"
SOURCES = {
    "fineweb": "hf://HuggingFaceFW/fineweb-2/data/pbt_Arab/train/000_00000.parquet",
    **{f"hplt{i}": HPLT.format(i) for i in range(6)},
    "wiki": "hf://wikimedia/wikipedia/20231101.ps/train-00000-of-00001.parquet",
    "cc100": "https://data.statmt.org/cc-100/ps.txt.xz",
}
GROUPS = [["fineweb"], ["hplt0", "hplt1", "hplt2", "hplt3", "hplt4", "hplt5", "wiki"], ["cc100"]]  # counted together
MOST_WORDS, PAIR, THREE = 200_000, 20, 40  # what ps_words.bin keeps: words, and how often a pair and a three must occur
APP_WORDS, APP_PAIR = 60_000, 50

# ---------------------------------------------------------------- pages to lines
SOFT = r"،,()\[\]{}\"'«»“”‘’\-–—_ـ/\\*•…"
CUT = re.compile(f"[^{re.escape(T._LETTERS['ps'])} {SOFT}\u200c]+")
SPACE = re.compile(f"[{SOFT}\u200c ]+")
# Pages that write these do not tell the five ye letters apart.
CARELESS = re.compile("(?:^| )(کي|چي|چى|دئ|ئې|چی|کی|وایی|کوی|دی چي)(?= |$)")


def pieces(page: str) -> list[str]:
    page = T._MARKS.sub("", T._HIDDEN.sub("", unicodedata.normalize("NFKC", page))).translate(T._TABLES["ps"])
    return [s for s in (SPACE.sub(" ", c).strip() for c in CUT.split(page)) if " " in s]


def pages(path: Path):
    if path.suffix == ".xz":  # pages are divided by an empty line
        page = []
        with lzma.open(path, "rt", encoding="utf-8") as f:
            for l in f:
                if l.strip():
                    page.append(l)
                elif page:
                    yield "\n".join(page)
                    page = []
        if page:
            yield "\n".join(page)
        return
    import pyarrow.parquet as pq

    for b in pq.ParquetFile(path).iter_batches(batch_size=500, columns=["text"]):
        yield from filter(None, b.column(0).to_pylist())


def extract(job) -> str:
    """One well-spelled piece of Pashto per line."""
    src, dst = job
    words, tmp = 0, dst.with_suffix(".part")
    with open(tmp, "w", encoding="utf-8") as f:
        for page in pages(src):
            lines = pieces(page)
            whole = " ".join(lines)
            n = whole.count(" ") + 1
            if not lines or sum(whole.count(c) for c in T.PASHTO_ONLY) < 0.12 * n:
                continue
            if whole.count("ې") >= 0.08 * n and len(CARELESS.findall(whole)) < 0.01 * n:
                f.write("\n".join(lines) + "\n")
                words += n
    tmp.rename(dst)
    return f"{dst.stem}: {words / 1e6:.0f} million words"


def count(paths) -> collections.Counter:
    c = collections.Counter()
    for p in paths:
        for l in open(p, encoding="utf-8"):
            c.update(l.split())
    return collections.Counter({w: n for w, n in c.items() if n > 1})


# ---------------------------------------------------------------- one spelling
SAME = str.maketrans({"ې": "ی", "ئ": "ی", "ي": "ی", "ۍ": "ی"})
YE = "یيېۍئ"
# Two words that many write as one, and spellings the count cannot decide.
JOINED = """پدې په دې|ددې د دې|ددغه د دغه|پدغه په دغه|ددغو د دغو|پدغو په دغو|ددغې د دغې|پدغې په دغې|ددوی د دوی|دهغه د هغه|دهغې د هغې|دهغو د هغو|
دهغوی د هغوی|پهغه په هغه|پدوی په دوی|ندی نه دی|نده نه ده|ندي نه دي|نشي نه شي|نشو نه شو|نشوای نه شوای|نشم نه شم|نشې نه شې|نشئ نه شئ|نشوه نه شوه|
نشول نه شول|نشوې نه شوې|نشوی نه شوی|نشوي نه شوي|نلري نه لري|نلرم نه لرم|نلرو نه لرو|نلرئ نه لرئ|نلرې نه لرې|نلرل نه لرل|نلرله نه لرله|نلرلې نه لرلې|
نکوي نه کوي|نکوم نه کوم|نکوو نه کوو|نکوئ نه کوئ|نکوې نه کوې|نکړي نه کړي|نکړه نه کړه|نکړ نه کړ|نکړل نه کړل|نکړم نه کړم|نکړو نه کړو|نکړئ نه کړئ|نکړې نه کړې|
نغواړي نه غواړي|نغواړم نه غواړم|نغواړو نه غواړو|نکېږي نه کېږي|نکیږي نه کېږي|نکېدل نه کېدل|یواځې یوازې|یواځینی یوازینی|یواځینۍ یوازینۍ|یواځنی یوازنی|
یواځنۍ یوازنۍ|کښې کې|پکښې پکې|پکښي پکې"""
JOINED = dict(p.strip().split(" ", 1) for p in JOINED.split("|"))
ONE_WORD = {"دباندې", "دباندنی", "دباندني", "دباندنۍ", "دباندنیو", "دستوري", "دستورې", "دوالي", "دننه", "دلته", "دننني"}
SHORT = {"دریم", "لیست", "شیخ", "ویب", "لیږد"}


def canon(w: str) -> str:
    """Inside a word ي looks like ی; which one was typed says nothing."""
    return w[:-1].replace("ي", "ی") + w[-1] if len(w) > 1 else w


def spelling(found: collections.Counter) -> tuple[dict, collections.Counter]:
    """(what to write instead, how often each word occurs then) from the counts of the words as found."""
    c = collections.Counter()
    for w, n in found.items():
        c[canon(w)] += n
    skeleton = lambda w: w[:-1].translate(SAME) + ("ی" if w[-1] in YE else w[-1])
    # Inside a word: ې where a fair share of the careful pages has it, else what most write.
    ways = collections.defaultdict(collections.Counter)
    for w, n in c.items():
        if len(w) > 1:
            ways[skeleton(w)][w[:-1]] += n
    inside = {}
    for s, p in ways.items():
        if len(p) > 1:
            most = p.most_common(1)[0][0]
            share, best = max(((n / sum(p.values()), b) for b, n in p.items() if "ې" in b), default=(0, most))
            inside[s] = best if best != most and share >= (0.12 if len(s) > 4 or s in SHORT else 0.3) else most
    middle = lambda w: inside.get(skeleton(w), w[:-1]) + w[-1] if len(w) > 1 else w

    # The last letter: only what is rare beside one clear majority is a mistake; ی and ي often are two forms.
    d = collections.Counter()
    for w, n in c.items():
        d[middle(w)] += n
    ends = collections.defaultdict(collections.Counter)
    for w, n in d.items():
        if len(w) > 1 and w[-1] in YE:
            ends[w[:-1]][w[-1]] += n
    last, confused = {}, {"ې": "يی", "ي": "ی", "ی": "ي", "ۍ": "يی", "ئ": ""}
    for b, p in ends.items():
        whole, (most, n) = sum(p.values()), p.most_common(1)[0]
        if whole >= 20 and n > 0.6 * whole:
            last |= {b + e: b + most for e in confused[most] if 0 < p[e] < 0.12 * whole}

    # آ and ا, ؤ and و: what seven of ten write.
    e, bare = collections.Counter(), str.maketrans({"آ": "ا", "أ": "ا", "ؤ": "و"})
    for w, n in d.items():
        e[last.get(w, w)] += n
    alike, alef = collections.defaultdict(collections.Counter), {}
    for w, n in e.items():
        alike[w.translate(bare)][w] += n
    for p in alike.values():
        whole, (most, n) = sum(p.values()), p.most_common(1)[0]
        if len(p) > 1 and whole >= 20 and n >= 0.7 * whole:
            alef |= {w: most for w in p if w != most}

    def fix(w):
        w = middle(w)
        w = last.get(w, w)
        return alef.get(w, w)

    fixed, after = {w: fix(w) for w in c}, collections.Counter()
    for w, n in c.items():
        after[fixed[w]] += n
    # «د» written onto the next word.
    split = {w: "د " + w[1:] for w, n in after.items()
             if len(w) > 4 and w[0] == "د" and n >= 20 and w not in ONE_WORD and w not in JOINED and after.get(w[1:], 0) > 12 * n}
    apart = split | JOINED
    rules = {}
    for w, n in c.items():
        r = fixed[w] if n >= 3 else w
        r = apart.get(r, r)
        if n >= 8 and r != w:
            rules[w] = r
    rules = apart | rules
    words = collections.Counter()
    for w, n in c.items():
        for q in rules.get(w, fixed[w] if n >= 3 else w).split():
            words[q] += n
    return {w: " ".join(rules.get(q, q) for q in r.split()) for w, r in rules.items()}, words


# ---------------------------------------------------------------- which words follow each other
def number(job) -> tuple[Path, int]:
    """The words of some files as numbers; a long line that occurs again is left out."""
    paths, dst, rules, words = job
    ids = {w: i for i, w in enumerate(words, FIRST)}

    class Numbers(dict):
        def __missing__(self, w):
            c = canon(w)
            self[w] = [ids.get(q, 0) for q in rules.get(c, c).split()]
            return self[w]

    known, seen, parts, line = Numbers(), set(), [], []
    for p in paths:
        for l in open(p, encoding="utf-8"):
            ws = l.split()
            if len(ws) > 7:
                if hash(l) in seen:
                    continue
                seen.add(hash(l))
            line += [i for w in ws for i in known[w]]
            line.append(EDGE)
            if len(line) > 5_000_000:
                parts.append(np.array(line, np.uint32))
                line = []
    a = np.concatenate([*parts, np.array(line, np.uint32)])
    np.save(dst, a)
    return dst, len(a)


def grams(files, n: int, least: int, turns: int):
    """(sorted keys, counts) of ``n`` words in a row, for a share of the first words at a time."""
    keys, counts, u64 = [], [], np.uint64
    for turn in range(turns):
        found = []
        for f in files:
            a = np.load(f, mmap_mode="r")
            for i in range(0, len(a), 40_000_000):
                x = np.asarray(a[max(0, i - n + 1) : i + 40_000_000]).astype(u64)
                if len(x) < n:
                    continue
                row = [x[k : len(x) - n + 1 + k] for k in range(n)]
                ok = (row[0] % u64(turns) == u64(turn)) & (row[-1] != 0)  # an unknown word is never predicted
                ok &= (row[0] != EDGE) | (row[1] != EDGE) if n == 2 else row[1] != EDGE
                key = row[0]
                for r in row[1:]:
                    key = key << u64(BITS) | r
                found.append(key[ok])
        k = np.sort(np.concatenate(found))
        at = np.flatnonzero(np.append(True, k[1:] != k[:-1])) if len(k) else np.zeros(0, int)
        c = np.diff(np.append(at, len(k)))
        keys.append(k[at][c >= least])
        counts.append(c[c >= least].astype(np.uint32))
    k, c = np.concatenate(keys), np.concatenate(counts)
    order = np.argsort(k)
    return k[order], c[order]


def app_lexicon(path: Path, words: list[str], one, pairs, pair) -> str:
    """The app's format: words by frequency, and for each of them the words that follow it."""
    n = min(APP_WORDS, len(words))
    first, second = (pairs >> np.uint64(BITS)).astype(np.int64) - FIRST, (pairs & np.uint64((1 << BITS) - 1)).astype(np.int64) - FIRST
    ok = (first >= 0) & (first < n) & (second >= 0) & (second < n) & (pair >= APP_PAIR)
    first, second, pair = first[ok], second[ok], pair[ok]
    log = lambda c: np.minimum(255, np.round(12 * np.log(np.maximum(c, 1)))).astype(np.uint8).tobytes()
    text = "\n".join(words[:n]).encode()
    data = struct.pack("<4sIIId", b"PSL1", n, len(text), len(second), float(np.sum(one[FIRST:]))) + text + b"\0" * (-len(text) % 4)
    data += np.searchsorted(first, np.arange(n + 1)).astype("<u4").tobytes() + second.astype("<u2").tobytes()
    path.write_bytes(data + log(one[FIRST : FIRST + n]) + log(pair))
    return f"{path.name}: {n} words, {len(second)} pairs, {path.stat().st_size / 1e6:.1f} MB"


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("work", type=Path, help="folder for the downloads")
    p.add_argument("--only", default=",".join(SOURCES), help="some of the sources, for a quick try")
    p.add_argument("--out", type=Path, help="folder for the three files; their own places when left out")
    p.add_argument("--workers", type=int, default=3)
    a = p.parse_args(argv)
    only = a.only.split(",")
    a.work.mkdir(parents=True, exist_ok=True)
    text = {k: a.work / f"{k}.txt" for k in only}
    with Pool(a.workers) as pool:
        jobs = [(fetch(SOURCES[k], a.work / f"{k}{'.xz' if k == 'cc100' else '.parquet'}"), text[k]) for k in only if not text[k].exists()]
        for said in pool.imap_unordered(extract, jobs):
            print(said, flush=True)
        groups = [g for g in ([text[k] for k in g if k in text] for g in GROUPS) if g]
        found = collections.Counter()
        for c in pool.imap_unordered(count, groups):
            found.update(c)
        rules, words = spelling(found)
        words = [w for w, _ in words.most_common(MOST_WORDS)]
        print(f"{len(rules)} words get another spelling, for example", dict(list(rules.items())[:5]), flush=True)
        files = [f for f, _ in pool.imap_unordered(number, [(g, a.work / f"n{i}.npy", rules, words) for i, g in enumerate(groups)])]
    one = sum(np.bincount(np.load(f, mmap_mode="r"), minlength=1 << BITS) for f in files)
    pairs, pair = grams(files, 2, PAIR, 4)
    threes, three = grams(files, 3, THREE, 8)
    print(f"{one[FIRST:].sum() / 1e6:.0f} million words in {one[EDGE] / 1e6:.1f} million lines", flush=True)
    here = lambda usual: a.out / usual.name if a.out else usual
    (HERE / "data").mkdir(exist_ok=True)
    here(HERE / "ghag/ps_spelling.tsv").write_text("".join(f"{w}\t{r}\n" for w, r in sorted(rules.items())), encoding="utf-8")
    print(write(here(HERE / "ghag/ps_words.bin"), words, one, pairs, pair, threes, three))
    print(app_lexicon(here(HERE / "data/ps_lexicon.bin"), words, one, pairs, pair))


if __name__ == "__main__":
    main()

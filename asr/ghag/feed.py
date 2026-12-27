"""Feeds a TPU: many processes that read, augment and batch speech without end.

A TPU compiles its program once for every shape of input, so clips are sorted
into a few lengths (``BUCKETS``) and every batch of one length has the same size.
No JAX in here: the feeding processes must not touch the chips.
"""

from __future__ import annotations

import collections
import glob
import json
import os
import queue as queues
import time
from pathlib import Path

import numpy as np

from . import SAMPLE_RATE

BUCKETS = (3.0, 4.0, 5.0, 6.5, 8.0, 10.0, 13.0, 16.0, 20.0, 27.0, 36.0, 45.0)  # seconds
LETTERS_PER_SECOND = 24  # room for text; faster clips are left out
MOST = 0.25  # weight per hour: a source below 16 hours is not repeated more often than one of 16


def shape(bucket: float, seconds: float) -> tuple[int, int, int]:
    """(clips, samples, letters) of one chip's batch of ``seconds`` of sound.

    Attention needs memory for every pair of moments, so clips longer than 20 s
    come in smaller batches.
    """
    n = seconds / bucket * min(1.0, 20.0 / bucket)
    return max(1, int(n + 1e-9)), int(bucket * SAMPLE_RATE), int(bucket * LETTERS_PER_SECOND)


def letter_ids(base) -> dict[str, int]:
    """letter -> number, as the model's tokenizer has them."""
    v = json.loads((Path(base) / "tokenizer.json").read_text(encoding="utf-8"))["model"]["vocab"]
    pairs = v.items() if isinstance(v, dict) else ((k[0], i) for i, k in enumerate(v))
    return {k: i for k, i in pairs if len(k) == 1}


def find(patterns: list[str]) -> list[str]:
    return sorted({p for q in patterns for p in glob.glob(q)})


class Shelf:
    """The manifests that are ready now, and a fair draw from them.

    A source's weight is its hours to the power ``even``: 1 follows the hours,
    0 gives every source the same. Without it a thousand hours of read sentences
    would drown ten hours of real conversation. A very small source gets no more
    than ``MOST`` for each of its hours, or it would be learned by heart. ``held`` are the manifests of the
    dev and test sets: no clip with one of their texts is ever drawn.
    """

    def __init__(self, patterns: list[str], share: dict[str, float], even: float, max_seconds: float, held: list[str] = (), keep: int = 24):
        self.patterns, self.share, self.even, self.max_seconds, self.keep = patterns, share, even, max_seconds, keep
        self.held, self.tests, self.texts = held, None, frozenset()
        self.sizes, self.cache, self.looked = {}, collections.OrderedDict(), 0.0
        self.refresh()

    def rows(self, path: str) -> list[tuple]:
        if path in self.cache:
            self.cache.move_to_end(path)
            return self.cache[path]
        rows = []
        with open(path, encoding="utf-8") as f:
            for l in f:
                r = json.loads(l)
                if r["duration"] <= self.max_seconds and (r["lang"], r["text"]) not in self.texts:
                    rows.append((r["audio"], r["text"], r["lang"], r["source"], r["duration"]))
        self.cache[path] = rows
        while len(self.cache) > self.keep:
            self.cache.popitem(last=False)
        return rows

    def refresh(self) -> None:
        """Packs may appear while the training runs, and so may tests."""
        self.looked = time.time()
        tests = [(p, os.path.getmtime(p)) for p in find(self.held)]
        if tests != self.tests:
            rows = (json.loads(l) for p, _ in tests for l in open(p, encoding="utf-8"))
            self.tests, self.texts = tests, frozenset((r["lang"], r["text"]) for r in rows)
            self.sizes.clear()
            self.cache.clear()
        for path in find(self.patterns):
            if path not in self.sizes:
                hours = collections.Counter()
                for _, _, lang, source, d in self.rows(path):
                    hours[lang, source] += d / 3600
                self.sizes[path] = hours
        total = collections.Counter()
        for h in self.sizes.values():
            total.update(h)
        self.hours = dict(total)
        by_lang = collections.defaultdict(dict)
        for (lang, source), h in total.items():
            if h > 0 and self.share.get(lang):
                by_lang[lang][source] = min(h**self.even, MOST * h)
        whole = sum(self.share[l] for l in by_lang)
        self.chance = {(l, s): self.share[l] / whole * w / sum(ws.values()) for l, ws in by_lang.items() for s, w in ws.items()}

    def draw(self, rng: np.random.Generator, n: int) -> list[tuple]:
        """``n`` clips of one source from one manifest."""
        if time.time() - self.looked > 60:
            self.refresh()
        keys = list(self.chance)
        key = keys[rng.choice(len(keys), p=np.array([self.chance[k] for k in keys]))]
        paths = [p for p, h in self.sizes.items() if h[key] > 0]
        w = np.array([self.sizes[p][key] for p in paths])
        rows = [r for r in self.rows(paths[rng.choice(len(paths), p=w / w.sum())]) if (r[2], r[3]) == key]
        return [rows[i] for i in rng.integers(len(rows), size=n)]


def feed(number: int, cfg: dict, queue, stop) -> None:
    """One process: puts (bucket, sound, samples, letters, how many) into ``queue`` until ``stop`` is set."""
    os.environ.setdefault("OMP_NUM_THREADS", "1")
    from .audio import lift, read_audio
    from .augment import AugmentConfig, Augmenter, one_after_the_other
    from .train import drop_spans

    rng = np.random.default_rng([cfg["seed"], number])
    aug = Augmenter(AugmentConfig(music_dir=cfg.get("music_dir"), noise_dir=cfg.get("noise_dir"))) if cfg["augment"] else None
    shelf = Shelf(cfg["packs"], cfg["share"], cfg["even"], cfg["max_seconds"], cfg["held"])
    ids = letter_ids(cfg["base"])
    waiting = {b: [] for b in cfg.get("buckets", BUCKETS)}
    complained, trainer, latest = 0, os.getppid(), {}

    def wanted():
        return not stop.is_set() and os.getppid() == trainer  # a trainer that was killed cannot stop us

    while wanted():
        if not shelf.chance:  # the first pack is still being made
            time.sleep(5)
            shelf.refresh()
            continue
        for audio, text, lang, *_ in shelf.draw(rng, 16):
            try:
                x = lift(read_audio(audio))
                y = [ids[c] for c in text]
            except Exception as e:  # one bad clip must not end hours of training
                complained += 1
                if complained <= 3:
                    print(f"feeder {number}: left out {audio}: {type(e).__name__}: {e}", flush=True)
                continue
            heard, latest[lang] = [v for l, v in latest.items() if l != lang], (x, y)
            if heard and " " in ids and rng.random() < cfg.get("join", 0):
                u, v = heard[rng.integers(len(heard))]  # a speaker of another language came before
                if (len(u) + len(x)) / SAMPLE_RATE + 0.4 < max(waiting):
                    x, y = one_after_the_other(u, x, rng), [*v, ids[" "], *y]
            if aug:
                x = drop_spans(aug(x, rng), rng)
            b = next((b for b in waiting if len(x) <= b * SAMPLE_RATE and len(y) <= b * LETTERS_PER_SECOND), None)
            if b is None or not y:
                continue
            waiting[b].append(((np.clip(x, -1, 1) * 32767).astype(np.int16), y))
            if len(waiting[b]) == shape(b, cfg["chip_seconds"])[0]:
                batch, waiting[b] = (b, *pad(waiting[b], b, cfg["chip_seconds"])), []
                while wanted():
                    try:
                        queue.put(batch, timeout=5)
                        break
                    except queues.Full:
                        pass
    if hasattr(queue, "cancel_join_thread"):
        queue.cancel_join_thread()  # nobody will read what is still in it


def pad(clips: list[tuple], bucket: float, seconds: float):
    """A batch of the bucket's full shape; clips that are missing have no letters."""
    n, samples, letters = shape(bucket, seconds)
    x, y = np.zeros((n, samples), np.int16), np.zeros((n, letters), np.int32)
    many, long = np.full(n, 400, np.int32), np.zeros(n, np.int32)
    for i, (s, t) in enumerate(clips):
        x[i, : len(s)], y[i, : len(t)] = s, t
        many[i], long[i] = len(s), len(t)
    return x, many, y, long

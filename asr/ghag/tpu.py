"""Trains our model on the free TPU of Kaggle (v5e-8: eight chips of 16 GB).

    python -m ghag.tpu --config configs/kaggle-tpu.json --set base=out/base --set max_hours=8

A session there lasts nine hours and ends without asking, so everything follows
the clock: the learning rate falls to nothing by ``max_hours``, however fast the
machine turns out to be, and ``best/`` always holds the best model so far, in
the format ``transformers`` opens. Speech may still arrive while it trains: new
manifests are found by themselves, and the chips compile their programs while
the first ones are being made.

The weights kept for evaluation are a running mean of the trained ones, which
is steadier than any single step. The optimizer's numbers lie spread over the
chips; that, and fetching the weights of one layer at a time,
is what makes a model of three billion weights fit.
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import math
import multiprocessing as mp
import os
import queue as queues
import random
import threading
import time
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

from . import LANGS
from .evaluate import distort, pick, read_manifest
from .feed import BUCKETS, feed, find, letter_ids, pad, shape
from .metrics import error_rates
from .text import letters
from .train import dev_score, fair_score, pick_dev, replace_dir


@dataclass
class TpuConfig:
    base: str = "out/base"
    out: str = "out/ps-3b"
    # Manifests, by name or pattern. Clips with a text of ``dev`` or ``test`` are never trained on.
    packs: list = field(default_factory=lambda: ["data/packs/*.jsonl", "data/train.jsonl", "data/*/train.jsonl"])
    dev: list = field(default_factory=lambda: ["data/dev.jsonl", "data/*/dev.jsonl"])
    test: list = field(default_factory=lambda: ["data/test.jsonl", "data/*/test.jsonl"])
    share: dict = field(default_factory=lambda: {"ps": 0.80, "fa": 0.08, "ar": 0.06, "en": 0.06})
    even: float = 0.5  # feed.Shelf
    max_hours: float = 8.0
    max_steps: int = 60000
    lr: float = 4e-5
    warmup: int = 500
    weight_decay: float = 0.01
    clip_grad: float = 1.0
    dropout: float = 0.1
    layerdrop: float = 0.05
    ema: float = 0.9995
    # Sound per chip and step; the first of these that fits is used.
    chip_seconds: list = field(default_factory=lambda: [240, 160, 120, 80, 40, 20])
    max_seconds: float = 45.0
    augment: bool = True
    music_dir: str | None = None
    noise_dir: str | None = None
    workers: int = 40
    eval_minutes: float = 45.0
    dev_clips: int = 400  # per language
    test_clips: int = 100  # per source, for the last report; 0 leaves it out
    scenes: list = field(default_factory=lambda: ["clean", "phone", "field", "music", "nasheed", "radio"])
    patience: float = 60.0  # minutes to wait for the first speech
    first: int = 1  # so many manifests of ``dev`` should be there before it begins
    log_every: int = 50
    precision: str = "bfloat16"
    # At every measuring also so much of the training, the rest from the model it began with:
    # what the other languages lose comes back sooner than what Pashto has won.
    mixes: list = field(default_factory=lambda: [1.0, 0.75, 0.5])
    seed: int = 13


def cosine(done: float) -> float:
    """Factor of the learning rate after this share of the training."""
    return 0.02 + 0.98 * 0.5 * (1 + math.cos(math.pi * min(1.0, max(0.0, done))))


def full(error: Exception) -> bool:
    text = str(error).lower()
    return "resource_exhausted" in text or "out of memory" in text or "ran out of memory" in text


class Machine:
    """The compiled programs, and where every number lives."""

    def __init__(self, cfg: TpuConfig, model: dict):
        import jax
        from jax.sharding import Mesh, NamedSharding, PartitionSpec as P

        self.jax, self.cfg, self.model = jax, cfg, model
        self.n = len(jax.devices())
        self.mesh = Mesh(np.array(jax.devices()), ("chip",))
        self.everywhere = NamedSharding(self.mesh, P())
        self.clips = NamedSharding(self.mesh, P("chip"))
        self.programs = {}

    def spread(self, name: str, a):
        """Big arrays are cut along their longest side, never along the layers."""
        from jax.sharding import NamedSharding, PartitionSpec as P

        first = 1 if name.startswith("layers.") else 0
        sides = [i for i in range(first, a.ndim) if a.shape[i] % self.n == 0]
        if a.size < 1 << 20 or not sides:
            return self.everywhere
        side = max(sides, key=lambda i: a.shape[i])
        return NamedSharding(self.mesh, P(*[None] * side, "chip"))

    def begin(self, params: dict):
        """(state, frozen): the convolutions are not trained."""
        jax, np32 = self.jax, np.float32
        frozen = {k: jax.device_put(v, self.everywhere) for k, v in params.items() if "conv_layers" in k}
        train = {k: v for k, v in params.items() if k not in frozen}
        self.where = {k: self.spread(k, v) for k, v in train.items()}
        put = self.put = lambda k, v: jax.device_put(v, self.where[k])
        # .copy(): two names for one buffer would be given away twice.
        state = dict(
            w={k: put(k, v) for k, v in train.items()},
            m={k: put(k, np.zeros(v.shape, jax.numpy.dtype(self.cfg.precision) if v.ndim > 2 else np32)) for k, v in train.items()},
            v={k: put(k, np.zeros(v.shape, np32)) for k, v in train.items()},
            ema={k: put(k, v.copy()) for k, v in train.items()},
            count=jax.device_put(np.int32(0), self.everywhere),
        )
        return state, frozen

    def ready(self, p):
        """Weights for computing: whole on every chip, the big ones in half precision. Those of the layers wait for ``fetch``."""
        import jax.numpy as jnp

        dt = jnp.dtype(self.cfg.precision)
        half = {k: v.astype(dt) if v.ndim > 2 else v for k, v in p.items()}
        return {k: v if k.startswith("layers.") else self.jax.lax.with_sharding_constraint(v, self.everywhere) for k, v in half.items()}

    def fetch(self, layer):
        """One layer, whole on every chip for as long as it computes; its gradient goes back spread.

        All layers at once would need 6 GB on every chip for three billion weights, and as much for the gradients.
        """
        jax = self.jax
        from jax.sharding import NamedSharding, PartitionSpec as P

        def one(k, v):
            home = NamedSharding(self.mesh, P(*self.where["layers." + k].spec[1:]))
            whole = jax.custom_vjp(lambda a: jax.lax.with_sharding_constraint(a, self.everywhere))
            whole.defvjp(lambda a: (jax.lax.with_sharding_constraint(a, self.everywhere), None),
                         lambda _, g: (jax.lax.with_sharding_constraint(g, home),))
            return whole(v)

        return {k: one(k, v) for k, v in layer.items()}

    def step(self, state, frozen, batch, lr, key):
        import jax.numpy as jnp

        from .jaxmodel import ctc_loss, forward

        jax, cfg = self.jax, self.cfg
        x, samples, y, long = batch

        def loss_of(w):
            p = {**self.ready(w), **frozen}
            scores, frames = forward(p, x, samples, self.model, key=key, dropout=cfg.dropout, layerdrop=cfg.layerdrop,
                                     dtype=jnp.dtype(cfg.precision), remat=True, fetch=self.fetch)
            each = ctc_loss(jax.nn.log_softmax(scores, -1), frames, y, long, self.model["blank"])
            ok = (each < 1e20) & (long > 0)
            # Mean over the letters of each clip, then over the clips, as in PyTorch.
            return jnp.sum(jnp.where(ok, each / jnp.maximum(long, 1), 0)) / jnp.maximum(ok.sum(), 1)

        loss, g = jax.value_and_grad(loss_of)(state["w"])
        g = {k: jax.lax.with_sharding_constraint(v.astype(jnp.float32), self.where[k]) for k, v in g.items()}
        norm = jnp.sqrt(sum(jnp.sum(jnp.square(v)) for v in g.values()))
        fine = jnp.isfinite(norm) & jnp.isfinite(loss)
        scale = jnp.where(fine, jnp.minimum(1.0, cfg.clip_grad / (norm + 1e-6)), 0.0)
        t = state["count"] + 1
        b1, b2 = 0.9, 0.98
        decay = jnp.minimum(cfg.ema, (1.0 + t) / (10.0 + t))
        new = dict(w={}, m={}, v={}, ema={}, count=jnp.where(fine, t, state["count"]))
        for k, a in state["w"].items():
            d = jnp.where(fine, g[k], 0) * scale
            m = b1 * state["m"][k].astype(jnp.float32) + (1 - b1) * d
            v = b2 * state["v"][k] + (1 - b2) * jnp.square(d)
            change = (m / (1 - b1**t)) / (jnp.sqrt(v / (1 - b2**t)) + 1e-8)
            if k.endswith(".weight") and "norm" not in k:
                change = change + cfg.weight_decay * a
            w = a - lr * change
            e = decay * state["ema"][k] + (1 - decay) * w
            for name, was, now in (("w", a, w), ("m", state["m"][k], m.astype(state["m"][k].dtype)), ("v", state["v"][k], v), ("ema", state["ema"][k], e)):
                new[name][k] = jax.lax.with_sharding_constraint(jnp.where(fine, now, was), self.where[k])
        return new, loss, norm

    def hear(self, w, frozen, x, samples, allowed):
        """ln chances of the ``allowed`` letters only."""
        import jax.numpy as jnp

        from .jaxmodel import forward

        scores, frames = forward({**self.ready(w), **frozen}, x, samples, self.model, dtype=jnp.dtype(self.cfg.precision), fetch=self.fetch)
        return self.jax.nn.log_softmax(scores[..., allowed], -1).astype(jnp.float16), frames

    # -------------------------------------------------------- compiling
    def shapes(self, b, seconds):
        S = self.jax.ShapeDtypeStruct
        n, samples, long = shape(b, seconds)
        n *= self.n
        at = self.clips
        return (S((n, samples), np.int16, sharding=at), S((n,), np.int32, sharding=at),
                S((n, long), np.int32, sharding=at), S((n,), np.int32, sharding=at))

    def build(self, state, frozen, seconds, buckets=BUCKETS, allowed=None):
        """Compiles one training and one listening program per bucket. A TPU
        refuses here, before anything runs, what will not fit its memory."""
        jax = self.jax
        like = lambda t: jax.tree.map(lambda a: jax.ShapeDtypeStruct(a.shape, a.dtype, sharding=a.sharding), t)
        s, f = like(state), like(frozen)
        key = jax.device_put(jax.random.key_data(jax.random.key(0)), self.everywhere)
        lr = jax.device_put(np.float32(0), self.everywhere)

        def raw_step(state, frozen, batch, lr, key):
            return self.step(state, frozen, batch, lr, jax.random.wrap_key_data(key))

        train = jax.jit(raw_step, donate_argnums=(0,))
        listen = jax.jit(self.hear)

        def one(job):
            kind, b = job
            batch = self.shapes(b, seconds)
            t = time.time()
            if kind == "train":
                program = train.lower(s, f, batch, like(lr), like(key)).compile()
            else:
                program = listen.lower(s["ema"], f, batch[0], batch[1], like(allowed)).compile()
            print(f"compiled {kind} for {b:.0f} s in {time.time() - t:.0f} s", flush=True)
            return job, program

        def need(b):  # memory: the sound, and every pair of moments within a clip
            n = shape(b, seconds)[0]
            return n * b * (30 + b)

        biggest = ("train", max(buckets, key=need))
        self.programs = dict([one(biggest)])
        rest = [(k, b) for b in buckets for k in ("train", "listen") if (k, b) != biggest]
        with ThreadPoolExecutor(max(1, min(6, (os.cpu_count() or 1) // 4))) as pool:
            self.programs.update(pool.map(one, rest))


class Feeders:
    """The reading processes, and a thread that has the next batches on the chips in time."""

    def __init__(self, cfg: TpuConfig, seconds: float, buckets, machine: Machine):
        ctx = mp.get_context("spawn")  # a fork would inherit the chips
        self.stop, self.inbox = ctx.Event(), ctx.Queue(maxsize=max(16, 2 * machine.n))
        self.batches = queues.Queue(maxsize=3)
        plain = dict(seed=cfg.seed + int(time.time()) % 100000, augment=cfg.augment, music_dir=cfg.music_dir, noise_dir=cfg.noise_dir,
                     packs=cfg.packs, held=[*cfg.dev, *cfg.test], share=cfg.share, even=cfg.even, max_seconds=cfg.max_seconds,
                     base=cfg.base, chip_seconds=seconds, buckets=buckets)
        self.all = [ctx.Process(target=feed, args=(i, plain, self.inbox, self.stop), daemon=True) for i in range(cfg.workers)]
        for p in self.all:
            p.start()
        self.machine = machine
        threading.Thread(target=self.gather, daemon=True).start()

    def gather(self):
        waiting = {}
        while not self.stop.is_set():
            try:
                b, *parts = self.inbox.get(timeout=5)
            except queues.Empty:
                continue
            row = waiting.setdefault(b, [])
            row.append(parts)
            if len(row) == self.machine.n:
                whole = [np.concatenate(p) for p in zip(*row)]
                waiting[b] = []
                on = tuple(self.machine.jax.device_put(a, self.machine.clips) for a in whole)
                while not self.stop.is_set():
                    try:
                        self.batches.put((b, on, float(whole[1].sum()) / 16000), timeout=5)
                        break
                    except queues.Full:
                        pass

    def next(self, patience: float):
        end = time.time() + patience
        while True:
            try:
                return self.batches.get(timeout=5)
            except queues.Empty:
                if not any(p.is_alive() for p in self.all):
                    raise RuntimeError("every feeding process has died; see the messages above") from None
                if time.time() > end:
                    raise RuntimeError(f"no batch in {patience:.0f} s") from None

    def close(self):
        self.stop.set()
        for p in self.all:
            p.terminate()


# ---------------------------------------------------------------- measuring
def sound_of(job) -> np.ndarray:
    """A clip as it is, or in another scene (``evaluate.distort``)."""
    from .audio import read_audio

    path, scene = job
    x = read_audio(path)
    if scene != "clean":
        x = distort(x, scene, Path(path).name)
    return (np.clip(x, -1, 1) * 32767).astype(np.int16)


def listen(machine: Machine, w, frozen, clips: list[np.ndarray], seconds, allowed) -> list[np.ndarray]:
    """ln chances [frames, letters] of every clip."""
    by, out, put = {}, [None] * len(clips), lambda a: machine.jax.device_put(a, machine.clips)
    for i, x in enumerate(clips):
        b = next((b for b in BUCKETS if len(x) <= b * 16000 and ("listen", b) in machine.programs), None)
        by.setdefault(b or max(b for k, b in machine.programs if k == "listen"), []).append(i)
    for b, group in sorted(by.items()):
        each = shape(b, seconds)[0]
        n = each * machine.n
        for i in range(0, len(group), n):
            part = group[i : i + n]
            whole = [pad([(clips[k][: int(b * 16000)], [0]) for k in part[j : j + each]], b, seconds) for j in range(0, n, each)]
            x, many = (put(np.concatenate([p[j] for p in whole])) for j in (0, 1))
            logp, frames = machine.programs["listen", b](w, frozen, x, many, allowed)
            for k, row, t in zip(part, np.asarray(logp), np.asarray(frames)):
                out[k] = row[:t].copy()
    return out


def plain(logp: np.ndarray, names: list[str], blank: int) -> str:
    """The likeliest letter of every frame, as the model alone writes."""
    ids = logp.argmax(-1)
    ids = ids[np.append(True, ids[1:] != ids[:-1])]
    return "".join(names[i] for i in ids if i != blank).strip()


def recalled(job) -> str:
    """The same with the word memory, for Pashto."""
    from .words import is_pashto, memory, read

    logp, names, blank = job
    text, words = plain(logp, names, blank), memory()
    return read(logp.astype(np.float32), names, blank, words) if is_pashto(text.split(), words) else text


def rates(rows, texts) -> dict:
    """Wrong words and letters of each language and source."""
    out = {}
    for lang, source in sorted({(r["lang"], r.get("source", "")) for r in rows}):
        pairs = [(r["text"], h) for r, h in zip(rows, texts) if (r["lang"], r.get("source", "")) == (lang, source)]
        out[f"{lang}/{source}"] = error_rates([a for a, _ in pairs], [b for _, b in pairs], lang)
    return out


def report(machine: Machine, models: dict, rows, seconds, allowed, names, blank, cfg) -> dict:
    """Every model in every scene, with and without the word memory. ``models`` gives (weights, frozen) by name."""
    out = {}
    with ProcessPoolExecutor(max(1, cfg.workers), mp_context=mp.get_context("spawn")) as pool:
        for scene in cfg.scenes:
            clips = list(pool.map(sound_of, [(r["audio"], scene) for r in rows], chunksize=4))
            for name, (w, frozen) in models.items():
                logp = listen(machine, w, frozen, clips, seconds, allowed)
                for how, texts in (("letters", [plain(l, names, blank) for l in logp]),
                                   ("words", list(pool.map(recalled, [(l, names, blank) for l in logp], chunksize=4)))):
                    got = rates(rows, texts)
                    out[f"{scene}/{name}/{how}"] = dict(score=dev_score(got), **{k: v["wer"] for k, v in got.items()})
                    print(f"{scene:8} {name:7} {how:8}", out[f"{scene}/{name}/{how}"], flush=True)
    return out


def train(cfg: TpuConfig) -> dict:
    started = time.time()
    import jax

    from .jaxmodel import load_params, read_config, save_params

    jax.config.update("jax_default_prng_impl", "rbg")  # quick on a TPU
    out = Path(cfg.out)
    out.mkdir(parents=True, exist_ok=True)
    print(f"{len(jax.devices())} x {jax.devices()[0].device_kind}, jax {jax.__version__}", flush=True)
    model, params = read_config(cfg.base), load_params(cfg.base)
    machine = Machine(cfg, model)
    state, frozen = machine.begin(params)
    first = {k: jax.device_put(params[k].astype(np.float16), machine.where[k]) for k in state["w"]}  # what we began with
    blend = jax.jit(lambda new, old, a: {k: old[k].astype(np.float32) * (1 - a) + v * a for k, v in new.items()},
                    out_shardings={k: machine.where[k] for k in state["w"]})
    print(f"{sum(v.size for v in params.values()) / 1e6:.0f}M weights on the chips after {time.time() - started:.0f} s", flush=True)
    ids = letter_ids(cfg.base)
    ours = sorted((letters(LANGS) | {" "}) & ids.keys())
    names, blank = ["", *ours], 0  # what the listening programs return
    allowed = jax.device_put(np.array([model["blank"], *(ids[c] for c in ours)], np.int32), machine.everywhere)
    del params
    buckets = tuple(b for b, shorter in zip(BUCKETS, (0, *BUCKETS)) if shorter < cfg.max_seconds)  # the last one holds the longest clip
    sizes = list(cfg.chip_seconds)
    if (jax.devices()[0].memory_stats() or {}).get("bytes_limit", 0) > 24e9:  # a v6e has twice the memory of a v5e
        sizes.insert(0, 2 * sizes[0])
    for seconds in sizes:
        try:
            machine.build(state, frozen, seconds, buckets, allowed)
            break
        except Exception as e:
            if not full(e) or seconds == sizes[-1]:
                raise
            print(f"{seconds} s of sound per chip do not fit, trying less", flush=True)
    print(f"{seconds} s of sound per chip, {seconds * machine.n} s per step", flush=True)

    def rows_of(patterns):
        return [r for p in find(patterns) for r in read_manifest(p) if r["duration"] <= cfg.max_seconds]

    waited = 0.0
    while len(ready := find(cfg.dev)) < cfg.first and not (ready and waited > cfg.patience / 3):
        if waited > cfg.patience:
            raise SystemExit(f"none of {cfg.dev} after {cfg.patience:.0f} minutes")
        time.sleep(5)
        waited += 5 / 60
    best, dev, sounds, start = None, [], [], {}
    log_file = open(out / "log.jsonl", "a", encoding="utf-8")

    def log(**kw):
        kw = dict(step=done, hours=round((time.time() - started) / 3600, 3), **kw)
        log_file.write(json.dumps(kw) + "\n")
        log_file.flush()
        print(kw, flush=True)

    def check():
        nonlocal best, dev, sounds, start
        t = time.time()
        now = pick_dev(rows_of(cfg.dev), cfg.dev_clips, cfg.seed)
        if [r["audio"] for r in now] != [r["audio"] for r in dev]:
            # More tests have arrived. A score only compares with scores on the same clips.
            dev, best, start = now, None, {}
            with ThreadPoolExecutor(min(16, cfg.workers + 1)) as pool:
                sounds = list(pool.map(sound_of, [(r["audio"], "clean") for r in dev]))

        def measure(w):
            return rates(dev, [plain(l, names, blank) for l in listen(machine, w, frozen, sounds, seconds, allowed)])

        if not start:
            start = measure(blend(state["ema"], first, np.float32(0)))
        found = {}
        for a in cfg.mixes if done else ():
            metrics = measure(blend(state["ema"], first, np.float32(a)))
            found[a] = fair_score(metrics, start), metrics
        mix = min(found, key=lambda a: found[a][0], default=0.0)
        score, metrics = found.get(mix, (dev_score(start), start))
        log(score=score, mix=mix, pashto=dev_score(metrics), dev={k: v["wer"] for k, v in metrics.items()}, clips=len(dev),
            others={a: s for a, (s, _) in found.items()}, took=round(time.time() - t))
        if best is None:
            best = dev_score(start)  # to be beaten, also on clips that came later
        if score < best:
            best = score
            t = time.time()
            if done:  # the untouched base is on the Hub already
                whole = {**jax.device_get(blend(state["ema"], first, np.float32(mix))), **jax.device_get(frozen)}
                tmp = out / "best.tmp"
                save_params(whole, cfg.base, tmp)
                replace_dir(tmp, out / "best")
                print(f"saved best/ in {time.time() - t:.0f} s", flush=True)

    done = 0
    check()  # the model we start from, to compare against
    feeders = Feeders(cfg, seconds, buckets, machine)
    begin, end = time.time(), started + cfg.max_hours * 3600 - 300
    keys = jax.random.key(cfg.seed)
    losses, sound, waited, mark, checked = [], 0.0, 0.0, time.time(), time.time()
    try:
        while done < cfg.max_steps and time.time() < end:
            t = time.time()
            b, batch, s = feeders.next(900 if done else cfg.patience * 60)
            waited += time.time() - t
            sound += s
            share = max(done / cfg.max_steps, (time.time() - begin) / max(1.0, end - begin))
            lr = cfg.lr * min(1.0, (done + 1) / cfg.warmup) * cosine(share)
            key = jax.device_put(jax.random.key_data(jax.random.fold_in(keys, done)), machine.everywhere)
            state, loss, norm = machine.programs["train", b](
                state, frozen, batch, jax.device_put(np.float32(lr), machine.everywhere), key)
            losses.append(loss)
            done += 1
            if done % cfg.log_every == 0 or done == 1:
                values = np.array([float(l) for l in losses])
                took = time.time() - mark
                log(loss=round(float(np.nanmean(values)), 4), lr=float(f"{lr:.3g}"), norm=round(float(norm), 2),
                    speed=round(sound / took), waiting=round(waited / took, 2))
                losses, sound, waited, mark = [], 0.0, 0.0, time.time()
            if time.time() - checked > cfg.eval_minutes * 60:
                float(loss)  # what is under way counts as training
                check()
                checked = mark = time.time()
                losses, sound, waited = [], 0.0, 0.0
    finally:
        feeders.close()
    check()
    if cfg.test_clips and (out / "best").exists() and find(cfg.test):
        trained = set(state["w"])
        state.clear()  # their room is needed for the two models
        first.clear()

        def load(path):
            return {k: machine.put(k, v) for k, v in load_params(path).items() if k in trained}

        models = dict(before=(load(cfg.base), frozen), ours=(load(out / "best"), frozen))
        rows = pick(rows_of(cfg.test), cfg.test_clips, cfg.max_seconds)
        print(f"{len(rows)} clips nobody trained on: the model before, and ours", flush=True)
        result = report(machine, models, rows, seconds, allowed, names, blank, cfg)
        (out / "report.json").write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    print("done", dict(steps=done, best=best), flush=True)
    return dict(steps=done, best=best)


def load_config(path=None, sets=()) -> TpuConfig:
    raw = json.loads(Path(path).read_text(encoding="utf-8")) if path else {}
    for s in sets:
        k, _, v = s.partition("=")
        try:
            raw[k] = json.loads(v)
        except json.JSONDecodeError:
            raw[k] = v
    known = {f.name for f in dataclasses.fields(TpuConfig)}
    if raw.keys() - known:
        raise SystemExit(f"unknown settings: {sorted(raw.keys() - known)}")
    return TpuConfig(**raw)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--config")
    p.add_argument("--set", action="append", default=[], metavar="KEY=VALUE")
    a = p.parse_args(argv)
    random.seed(0)
    train(load_config(a.config, a.set))


if __name__ == "__main__":
    main()

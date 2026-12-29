"""Fine-tunes an omniASR-CTC model on our manifests.

    python -m ghag.train --config configs/kaggle-t4x2-1b.json --probe     # what fits this GPU
    accelerate launch -m ghag.train --config configs/kaggle-t4x2-1b.json
    python -m ghag.train --config configs/a100-1b.json --set lr=3e-5 --set max_hours=6

Made for short sessions: it saves ``last/`` regularly, stops by itself before
``max_hours`` and continues from ``last/`` when started again with the same
``out``. The learning rate falls with the steps or with the hours, whichever run
out first, so that a session of unknown speed still ends with a finished model.
``best/`` is the checkpoint with the lowest Pashto dev WER that has not harmed the other languages, averaged over
the data sources so that one of them cannot improve at the cost of the others.
"""

from __future__ import annotations

import argparse
import dataclasses
import itertools
import json
import math
import os
import random
import shutil
import time
import zlib
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

from . import SAMPLE_RATE
from .audio import lift, read_audio
from .augment import AugmentConfig, Augmenter, one_after_the_other
from .evaluate import read_manifest
from .metrics import error_rates


@dataclass
class TrainConfig:
    base: str = "hf-audio/omniasr-ctc-300m-v2"
    train: list = field(default_factory=lambda: ["data/train.jsonl"])
    dev: str = "data/dev.jsonl"
    out: str = "out/ps-300m"
    # Share of each language in an epoch's hours. A little of Arabic and English
    # is enough to go on telling them apart; the untouched model writes them.
    lang_share: dict = field(default_factory=lambda: {"ps": 0.60, "fa": 0.20, "ar": 0.10, "en": 0.10})
    max_steps: int = 10000
    max_hours: float = 11.0
    lr: float = 5e-5
    warmup: int = 500
    weight_decay: float = 0.01
    batch_seconds: float = 90.0  # audio per GPU per micro-step, padding included
    accumulate: int = 4
    max_seconds: float = 20.0
    clip_grad: float = 1.0
    precision: str = "fp16"  # fp16 (T4), bf16 (A100, 4090), no (CPU)
    optimizer: str = "adamw"  # adamw8bit needs bitsandbytes and halves memory
    grad_checkpoint: bool = True
    freeze_conv: bool = True
    freeze_layers: int = 0  # the lowest so many layers stay as they are
    augment: bool = True
    join: float = 0.0  # share of clips that go on with a speaker of another language
    music_dir: str | None = None
    noise_dir: str | None = None
    workers: int = 2
    eval_every: int = 1000
    save_every: int = 500  # 0: no last/, only best/
    # The mean of the weights over so many steps is what is measured and kept, also blended with the model the
    # session began with: what the other languages lose comes back sooner than what Pashto has won. 0: as they are.
    mean: float = 0.0
    mixes: list = field(default_factory=lambda: [1.0, 0.7, 0.4, 0.2])
    dev_clips: int = 300  # per language, shared equally by its sources
    log_every: int = 25
    seed: int = 13


# ---------------------------------------------------------------- data
def balance(rows: list[dict], share: dict, rng: random.Random) -> list[dict]:
    """One epoch: all Pashto, and as much of the others as ``share`` asks for.

    A language with too few hours is repeated, at most eight times.
    """
    by = {}
    for r in rows:
        by.setdefault(r["lang"], []).append(r)
    main = max(share, key=share.get)
    if main not in by:
        raise ValueError(f"no {main} clips in the training manifests")
    hours = sum(r["duration"] for r in by[main])
    out = list(by[main])
    for lang, s in share.items():
        if lang == main or lang not in by or s <= 0:
            continue
        need, pool = hours * s / share[main], by[lang]
        need = min(need, 8 * sum(r["duration"] for r in pool))
        while need > 0:
            for r in rng.sample(pool, len(pool)):
                if need <= 0:
                    break
                out.append(r)
                need -= r["duration"]
    return out


def join_languages(rows: list[dict], share: float, longest: float, rng: random.Random) -> list[dict]:
    """Some clips are followed by one in another language, so that the model learns to change with the speaker."""
    if not share:
        return rows
    by = {}
    for r in rows:
        by.setdefault(r["lang"], []).append(r)
    out = []
    for r in rows:
        others = [l for l in by if l != r["lang"]]
        if others and rng.random() < share:
            # Pashto and Dari follow each other most of the time.
            near = [l for l in others if l in ("ps", "fa")] or others
            mate = rng.choice(by[rng.choice(near if rng.random() < 0.8 else others)])
            if r["duration"] + mate["duration"] + 0.4 <= longest:
                first, then = (r, mate) if rng.random() < 0.5 else (mate, r)
                r = {**r, "audio": first["audio"], "then": then["audio"], "text": f"{first['text']} {then['text']}",
                     "duration": r["duration"] + mate["duration"] + 0.4}
        out.append(r)
    return out


def pick_dev(rows: list[dict], per_lang: int, seed: int = 0) -> list[dict]:
    """``per_lang`` clips of each language, drawn in turn from each of its sources."""
    by = {}
    for r in rows:
        by.setdefault(r["lang"], {}).setdefault(r.get("source", ""), []).append(r)
    rng, out = random.Random(seed), []
    for sources in by.values():
        for pool in sources.values():
            rng.shuffle(pool)
        turns = itertools.chain.from_iterable(itertools.zip_longest(*sources.values()))
        out += list(itertools.islice((r for r in turns if r is not None), per_lang))
    return out


def dev_score(metrics: dict, lang: str = "ps") -> float:
    """Mean WER over the sources of ``lang`` (of all languages if it has none)."""
    own = [m["wer"] for k, m in metrics.items() if k.startswith(lang + "/")]
    own = own or [m["wer"] for k, m in metrics.items() if "/" in k]
    return round(sum(own) / len(own), 2)


# Points of WER a language may lose in one session before that counts against the model, and then PRICE times.
SLACK = {"fa": 0.3, "ar": 0.5, "en": 0.5}
PRICE = 3.0
# So much may one kind of Pashto lose, or as much as chance moves its few clips.
SLACK_KIND = 0.7


def fair_score(metrics: dict, start: dict) -> float:
    """The Pashto score, and on top of it what was lost since ``start``: by another language beyond its ``SLACK``,
    and by one kind of Pashto (read aloud, conversation, ...) beyond ``SLACK_KIND``. A model that has won in one
    place and lost in another is so not kept; one with less of the training mixed in may be."""
    def of(m, lang):
        own = [v["wer"] for k, v in m.items() if k.startswith(lang + "/")]
        return sum(own) / len(own)

    others = {k.split("/")[0] for k in metrics if "/" in k and k in start} - {"ps"}
    lost = sum(max(0.0, of(metrics, l) - of(start, l) - SLACK.get(l, 0.3)) for l in others)
    for k in (k for k in metrics if k.startswith("ps/") and k in start):
        p, words = start[k]["wer"] / 100, start[k].get("words")
        chance = 100 * math.sqrt(p * max(0.0, 1 - p) / words) if words else 0.0
        lost += max(0.0, metrics[k]["wer"] - start[k]["wer"] - max(SLACK_KIND, chance))
    return round(dev_score(metrics) + PRICE * lost, 2)


def make_batches(rows: list[dict], seconds: float, rng: random.Random) -> list[list[dict]]:
    """Batches of similar length whose padded size stays under ``seconds``."""
    rows = sorted(rows, key=lambda r: r["duration"] * rng.uniform(0.9, 1.1))
    out, cur, longest = [], [], 0.0
    for r in rows:
        m = max(longest, r["duration"])
        if cur and m * (len(cur) + 1) > seconds:
            out.append(cur)
            cur, m = [], r["duration"]
        cur.append(r)
        longest = m
    if cur:
        out.append(cur)
    rng.shuffle(out)
    return out


def fits(clips: list, seconds: float) -> list[int]:
    """Indexes of the clips that keep the padded batch under ``seconds``.

    A clip far longer than its manifest says would pad all the others to its
    length and exhaust the GPU, so the longest ones go first. One always stays.
    """
    keep = sorted(range(len(clips)), key=lambda i: len(clips[i]))
    while len(keep) > 1 and len(keep) * len(clips[keep[-1]]) > seconds * SAMPLE_RATE:
        keep.pop()
    return sorted(keep)


class BatchDataset:
    """Item = one ready batch, so workers do the decoding and the augmenting."""

    def __init__(self, batches, cfg: TrainConfig, processor, epoch: int):
        self.batches, self.cfg, self.processor, self.epoch = batches, cfg, processor, epoch
        self.aug = Augmenter(AugmentConfig(music_dir=cfg.music_dir, noise_dir=cfg.noise_dir)) if cfg.augment else None

    def __len__(self):
        return len(self.batches)

    def __getitem__(self, i):
        clips, texts = [], []
        for j, r in enumerate(self.batches[i]):
            x = lift(read_audio(r["audio"]))
            rng = np.random.default_rng([self.cfg.seed, self.epoch, i, j])
            if "then" in r:
                x = one_after_the_other(x, read_audio(r["then"]), rng)
            if self.aug:
                x = drop_spans(self.aug(x, rng), rng)
            clips.append(x)
            texts.append(r["text"])
        # Slowing down adds up to 8 %; more than that is a wrong manifest.
        keep = fits(clips, 1.1 * self.cfg.batch_seconds)
        for j in set(range(len(clips))) - set(keep):
            r = self.batches[i][j]
            print(f"left out {r['audio']}: {len(clips[j]) / SAMPLE_RATE:.1f} s, manifest says {r['duration']}", flush=True)
        clips, texts = [clips[j][: int(1.1 * self.cfg.batch_seconds * SAMPLE_RATE)] for j in keep], [texts[j] for j in keep]
        b = self.processor(audio=clips, text=texts, sampling_rate=SAMPLE_RATE, return_tensors="pt", padding=True)
        return dict(b)


def drop_spans(x, rng, most=3, longest=0.15):
    """Silences a few short spans, so the model learns to use context."""
    for _ in range(int(rng.integers(0, most + 1))):
        n = int(rng.uniform(0.02, longest) * SAMPLE_RATE)
        s = int(rng.integers(max(1, len(x) - n)))
        x[s : s + n] = 0
    return x


# ---------------------------------------------------------------- run
def lr_factor(step, warmup, total, time_used=0.0):
    """Rises for ``warmup`` steps, then falls to 2 % by the last step or the end of the time."""
    done = max((step - warmup) / max(1, total - warmup), time_used)
    return min(1.0, (step + 1) / warmup) * (0.02 + 0.98 * 0.5 * (1 + math.cos(math.pi * min(1.0, max(0.0, done)))))


def freeze(model, cfg) -> None:
    """The convolutions, and the lowest layers if asked, keep their weights."""
    low = tuple(f"layers.{i}." for i in range(cfg.freeze_layers))
    frozen = 0
    for name, p in model.named_parameters():
        if (cfg.freeze_conv and "conv_layers" in name) or (low and any(f".{l}" in f".{name}" for l in low) and "conv" not in name):
            p.requires_grad_(False)
            frozen += p.numel()
    if (cfg.freeze_conv or low) and not frozen:
        raise RuntimeError("found nothing to freeze in this model")


def build(cfg, src):
    """(processor, model) ready for training."""
    import torch
    from transformers import AutoConfig, AutoModelForCTC, AutoProcessor

    config = AutoConfig.from_pretrained(src)
    config.audio_config.layerdrop = 0.0  # skipped layers would leave DDP waiting for gradients
    model = AutoModelForCTC.from_pretrained(src, config=config, dtype=torch.float32)
    model.config.ctc_zero_infinity = True
    if cfg.grad_checkpoint:
        model.gradient_checkpointing_enable(gradient_checkpointing_kwargs={"use_reentrant": False})
    freeze(model, cfg)
    return AutoProcessor.from_pretrained(src), model


def probe(cfg, shares=(1.5, 1.0, 0.75, 0.5)) -> float | None:
    """The most seconds of sound per batch that this one GPU can train on, or None.

    Two whole steps on noise, the optimizer included. The notebook asks this
    first: an hour of preparing data must not end in "out of memory".
    """
    import torch

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    if device.type == "cuda":
        free, total = torch.cuda.mem_get_info()
        # Two processes and their messages need a little that a single one does not.
        torch.cuda.set_per_process_memory_fraction(max(0.5, (free - 0.6e9) / total))
    _, model = build(cfg, cfg.base)
    model.to(device).train()
    params = [p for p in model.parameters() if p.requires_grad]
    opt = make_optimizer(cfg, params)
    kind = {"fp16": torch.float16, "bf16": torch.bfloat16}.get(cfg.precision)
    scaler = torch.amp.GradScaler(device.type, enabled=cfg.precision == "fp16")
    for share in shares:
        seconds = share * cfg.batch_seconds
        try:
            for long in (cfg.max_seconds, 4.0):
                n = max(1, int(1.1 * seconds / long))
                x = torch.randn(n, 1, int(long * SAMPLE_RATE), device=device)
                y = torch.randint(10, 60, (n, int(long * 12)), device=device)
                with torch.autocast(device.type, dtype=kind, enabled=kind is not None):
                    loss = model(input_values=x, padding_mask=torch.ones(n, x.shape[-1], dtype=torch.long, device=device), labels=y).loss
                scaler.scale(loss).backward()
                scaler.unscale_(opt)
                torch.nn.utils.clip_grad_norm_(params, cfg.clip_grad)
                scaler.step(opt)
                scaler.update()
                opt.zero_grad()
            used = torch.cuda.max_memory_allocated() / 1e9 if device.type == "cuda" else 0.0
            print(f"{seconds:.0f} s per batch fit ({used:.1f} GB)", flush=True)
            return seconds
        except RuntimeError as e:
            # Kernels from outside of torch hide the real name of the error.
            if not isinstance(e, torch.OutOfMemoryError) and "API call failed" not in str(e) and "out of memory" not in str(e):
                raise
            print(f"{seconds:.0f} s per batch do not fit", flush=True)
            opt.zero_grad(set_to_none=True)
            loss = x = y = None
            torch.cuda.empty_cache()
    return None


def make_optimizer(cfg, params):
    import torch

    decay = [p for p in params if p.ndim > 1]
    plain = [p for p in params if p.ndim <= 1]
    groups = [dict(params=decay, weight_decay=cfg.weight_decay), dict(params=plain, weight_decay=0.0)]
    if cfg.optimizer == "adamw8bit":
        import bitsandbytes as bnb

        return bnb.optim.AdamW8bit(groups, lr=cfg.lr, betas=(0.9, 0.98))
    return torch.optim.AdamW(groups, lr=cfg.lr, betas=(0.9, 0.98))


def evaluate(model, processor, rows, device, batch_seconds):
    import torch

    model.eval()
    hyps, order = [], []
    for batch in make_batches(rows, batch_seconds, random.Random(0)):
        x = processor([lift(read_audio(r["audio"])) for r in batch], sampling_rate=SAMPLE_RATE, return_tensors="pt", padding=True)
        x = {k: v.to(device) for k, v in x.items()}
        with torch.inference_mode():
            ids = model(**x).logits.argmax(-1).cpu()
        longest = max(r["duration"] for r in batch)
        for r, row in zip(batch, ids):
            n = max(1, round(len(row) * r["duration"] / longest))
            hyps.append(processor.tokenizer.decode(row[:n].tolist(), skip_special_tokens=True))
            order.append(r)
    model.train()
    out = {}
    for lang, source in sorted({(r["lang"], r.get("source", "")) for r in order}):
        pairs = [(r["text"], h) for r, h in zip(order, hyps) if (r["lang"], r.get("source", "")) == (lang, source)]
        out[f"{lang}/{source}"] = error_rates([a for a, _ in pairs], [b for _, b in pairs], lang)
    return out


class Blend:
    """The mean of the weights over the last steps, and those of the beginning, in the computer's own memory."""

    EVERY = 10  # steps between two looks: each brings four gigabytes over from the card

    def __init__(self, params: list, steps: float):
        import torch

        self.torch, self.params, self.keep, self.seen = torch, params, 1 - 1 / max(steps, 1), 0
        with torch.no_grad():
            self.mean = [p.detach().float().cpu().clone() for p in params]
            self.first = [m.half() for m in self.mean]  # as it lies in best/, so nothing is lost

    @staticmethod
    def fits(params: list) -> bool:
        """Three copies: the mean, the beginning in half, and what learns while the others are measured."""
        try:
            free = next(int(l.split()[1]) * 1024 for l in open("/proc/meminfo") if l.startswith("MemAvailable"))
        except (OSError, StopIteration):
            return True
        return free > sum(p.numel() for p in params) * 10 + 4e9

    def look(self, step: int):
        if step % self.EVERY:
            return
        self.seen += 1
        # The first steps lie near the beginning; they must not weigh for long.
        keep = min(self.keep**self.EVERY, self.seen / (self.seen + 9))
        with self.torch.no_grad():
            for m, p in zip(self.mean, self.params):
                m.lerp_(p.detach().float().cpu(), 1 - keep)

    def put(self, share: float):
        """So much of the mean, the rest from the beginning."""
        with self.torch.no_grad():
            for p, m, f in zip(self.params, self.mean, self.first):
                p.copy_(self.torch.lerp(f.float(), m, share))

    def learning(self) -> list:
        return [p.detach().cpu().clone() for p in self.params]

    def back(self, learning: list):
        with self.torch.no_grad():
            for p, w in zip(self.params, learning):
                p.copy_(w)


def replace_dir(tmp: Path, dst: Path):
    """Swaps a finished checkpoint in, so a kill never leaves half of one."""
    old = dst.with_name(dst.name + ".old")
    shutil.rmtree(old, ignore_errors=True)
    if dst.exists():
        dst.rename(old)
    tmp.rename(dst)
    shutil.rmtree(old, ignore_errors=True)


def train(cfg: TrainConfig) -> dict:
    # Batches differ in shape; without this the freed memory becomes unusable crumbs.
    os.environ.setdefault("PYTORCH_CUDA_ALLOC_CONF", "expandable_segments:True")
    import torch
    from accelerate import Accelerator
    from accelerate.utils import set_seed

    started = time.time()
    acc = Accelerator(mixed_precision=cfg.precision, gradient_accumulation_steps=cfg.accumulate, cpu=cfg.precision == "no")
    set_seed(cfg.seed)
    out = Path(cfg.out)
    last, best = out / "last", out / "best"
    if not last.exists() and (out / "last.old").exists():  # killed between two renames
        (out / "last.old").rename(last)
    resume = (last / "state.pt").exists()
    state = dict(step=0, epoch=0, batch=0, best=None)

    processor, model = build(cfg, str(last) if resume else cfg.base)
    params = [p for p in model.parameters() if p.requires_grad]
    opt = make_optimizer(cfg, params)
    # Not wrapped for several GPUs: torch's wrapper holds every gradient a second time while
    # they accumulate, 3.9 GB for the 1B model. ``share`` below does its work.
    model, opt = acc.prepare_model(model, evaluation_mode=True), acc.prepare(opt)
    if resume:
        s = torch.load(last / "state.pt", map_location="cpu", weights_only=True)
        opt.load_state_dict(s["optimizer"])
        state = s["state"]
        acc.print(f"continuing from step {state['step']}")

    rows = [r for m in cfg.train for r in read_manifest(m) if r["duration"] <= cfg.max_seconds]
    dev = pick_dev([r for r in read_manifest(cfg.dev) if r["duration"] <= cfg.max_seconds], cfg.dev_clips, cfg.seed)
    n = dict(Counter(f"{r['lang']}/{r.get('source', '')}" for r in dev))
    # A score only compares with scores on the same clips.
    dev_id = zlib.crc32("\n".join(sorted(Path(r["audio"]).name for r in dev)).encode())
    if resume and state.get("dev") != dev_id:
        acc.print("the dev clips changed; best/ is chosen anew")
        state["best"] = state["start"] = None
    state["dev"] = dev_id
    hours = {l: round(sum(r["duration"] for r in rows if r["lang"] == l) / 3600, 1) for l in {r["lang"] for r in rows}}
    acc.print(f"train hours {hours}, dev clips {n}, {sum(p.numel() for p in params) / 1e6:.0f}M trainable, {acc.num_processes} process(es)")
    out.mkdir(parents=True, exist_ok=True)

    def log(**kw):
        if acc.is_main_process:
            with open(out / "log.jsonl", "a", encoding="utf-8") as f:
                f.write(json.dumps(dict(step=state["step"], hours=round((time.time() - started) / 3600, 3), **kw)) + "\n")
        acc.print(state["step"], kw, flush=True)

    def share():
        """Every process goes on with the mean of all gradients."""
        if acc.num_processes > 1:
            for p in params:
                if p.grad is None:  # a layer that was dropped here, but maybe not elsewhere
                    p.grad = torch.zeros_like(p)
                torch.distributed.all_reduce(p.grad)
                p.grad /= acc.num_processes

    def save(dst: Path, with_state: bool):
        acc.wait_for_everyone()
        if acc.is_main_process:
            tmp = dst.with_name(dst.name + ".tmp")
            shutil.rmtree(tmp, ignore_errors=True)
            m = acc.unwrap_model(model)
            # Half precision is all that listening needs, and half the upload.
            m.save_pretrained(tmp, state_dict=None if with_state else {k: v.half() if v.is_floating_point() else v for k, v in m.state_dict().items()})
            processor.save_pretrained(tmp)
            if with_state:
                torch.save(dict(optimizer=opt.state_dict(), state=state), tmp / "state.pt")
            replace_dir(tmp, dst)
        acc.wait_for_everyone()

    # Only the first process measures, and only it keeps the mean.
    blend = None
    if cfg.mean and not resume and acc.is_main_process:
        blend = Blend(params, cfg.mean) if Blend.fits(params) else print("not enough memory for the mean of the weights", flush=True)

    def check():
        found, learning, said = {}, None, None
        if acc.is_main_process:
            measure = lambda: evaluate(acc.unwrap_model(model), processor, dev, acc.device, cfg.batch_seconds)
            if blend and state["step"]:
                learning = blend.learning()
                for a in cfg.mixes:
                    blend.put(a)
                    found[a] = measure()
            else:
                found[1.0] = measure()
            start = state.get("start") or found[1.0]
            scores = {a: fair_score(m, start) for a, m in found.items()}
            mix = min(scores, key=scores.get)
            said = dict(metrics=found[mix], score=scores[mix], mix=mix, others=scores)
        box = [said]
        if acc.num_processes > 1:
            torch.distributed.broadcast_object_list(box, 0)
        said = box[0]
        metrics, score = said["metrics"], said["score"]
        state["start"] = state.get("start") or metrics
        log(dev=metrics, score=score, pashto=dev_score(metrics), **(dict(mix=said["mix"], others=said["others"]) if cfg.mean else {}))
        if state["best"] is None or score < state["best"]:
            state["best"] = score
            if state["step"]:  # the untouched base is on the Hub already
                if learning:
                    blend.put(said["mix"])
                save(best, False)
        if learning:
            blend.back(learning)
        return metrics

    if state["step"] == 0:
        check()  # the untouched base model, to compare against
    model.train()
    losses, stop, t0, used = [], state["step"] >= cfg.max_steps, time.time(), 0.0
    while not stop:
        rng = random.Random(cfg.seed + state["epoch"])
        batches = make_batches(join_languages(balance(rows, cfg.lang_share, rng), cfg.join, cfg.max_seconds, rng), cfg.batch_seconds, rng)
        batches = batches[: len(batches) // acc.num_processes * acc.num_processes][acc.process_index :: acc.num_processes]
        if not batches:
            raise ValueError("fewer batches than GPUs; lower batch_seconds")
        ds = BatchDataset(batches, cfg, processor, state["epoch"])
        todo = list(range(state["batch"], len(batches)))
        loader = torch.utils.data.DataLoader(torch.utils.data.Subset(ds, todo), batch_size=None, num_workers=cfg.workers,
                                             prefetch_factor=4 if cfg.workers else None)
        for b in loader:
            b = {k: v.to(acc.device, non_blocking=True) for k, v in b.items()}
            with acc.accumulate(model):
                loss = model(**b).loss
                acc.backward(loss)
                if acc.sync_gradients:
                    share()
                    norm = acc.clip_grad_norm_(params, cfg.clip_grad)
                    # fp16's loss scaler skips such steps itself; the others would ruin the model.
                    if cfg.precision != "fp16" and not torch.isfinite(norm):
                        acc.print(f"step {state['step']}: gradient is not finite, skipped")
                        opt.zero_grad()
                    for g in opt.param_groups:
                        g["lr"] = cfg.lr * lr_factor(state["step"], cfg.warmup, cfg.max_steps, used)
                opt.step()
                opt.zero_grad()
            if torch.isfinite(loss):
                losses.append(loss.detach())
            state["batch"] += 1
            if not acc.sync_gradients:
                continue
            state["step"] += 1
            if blend:
                blend.look(state["step"])
            if state["step"] % cfg.log_every == 0:
                log(loss=round(torch.stack(losses).mean().item(), 4) if losses else None, lr=opt.param_groups[0]["lr"],
                    sec_per_step=round((time.time() - t0) / cfg.log_every, 2))
                losses, t0 = [], time.time()
            # All processes must see the same clock, or their learning rates drift apart.
            clock = torch.tensor((time.time() - started) / (cfg.max_hours * 3600), device=acc.device)
            used = float(acc.reduce(clock, "mean"))
            stop = state["step"] >= cfg.max_steps or used >= 1
            if stop or state["step"] % cfg.eval_every == 0:
                check()
                t0 = time.time()
            if cfg.save_every and (stop or state["step"] % cfg.save_every == 0):
                save(last, True)
            if stop:
                break
        else:
            state["epoch"] += 1
            state["batch"] = 0
    acc.print("done" if state["step"] >= cfg.max_steps else "time is up; run the same command to continue", state)
    acc.end_training()
    return state


def load_config(path=None, sets=()) -> TrainConfig:
    raw = json.loads(Path(path).read_text(encoding="utf-8")) if path else {}
    for s in sets:
        k, _, v = s.partition("=")
        try:
            raw[k] = json.loads(v)
        except json.JSONDecodeError:
            raw[k] = v
    known = {f.name for f in dataclasses.fields(TrainConfig)}
    if raw.keys() - known:
        raise SystemExit(f"unknown settings: {sorted(raw.keys() - known)}")
    return TrainConfig(**raw)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--config")
    p.add_argument("--set", action="append", default=[], metavar="KEY=VALUE")
    p.add_argument("--probe", action="store_true", help="only find the largest batch; the last line is that number")
    a = p.parse_args(argv)
    cfg = load_config(a.config, a.set)
    if a.probe:
        most = probe(cfg)
        if most is None:
            raise SystemExit("this model does not fit")
        print(int(most))
    else:
        train(cfg)


if __name__ == "__main__":
    main()

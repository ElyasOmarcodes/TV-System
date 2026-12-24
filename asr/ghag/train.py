"""Fine-tunes an omniASR-CTC model on our manifests.

    accelerate launch -m ghag.train --config configs/kaggle-t4x2-300m.json
    python -m ghag.train --config configs/a100-1b.json --set lr=3e-5 --set max_hours=6

Made for short sessions: it saves ``last/`` regularly, stops by itself before
``max_hours`` and continues from ``last/`` when started again with the same
``out``. ``best/`` is the checkpoint with the lowest Pashto dev WER, averaged over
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
from .audio import read_audio
from .augment import AugmentConfig, Augmenter
from .evaluate import read_manifest
from .metrics import error_rates


@dataclass
class TrainConfig:
    base: str = "hf-audio/omniasr-ctc-300m-v2"
    train: list = field(default_factory=lambda: ["data/train.jsonl"])
    dev: str = "data/dev.jsonl"
    out: str = "out/ps-300m"
    # Share of each language in an epoch's hours. Keeping some of the others
    # stops the model from forgetting them: at 7 % and 6 % Arabic and English
    # lost 8 to 13 points of WER in 2000 steps.
    lang_share: dict = field(default_factory=lambda: {"ps": 0.62, "fa": 0.14, "ar": 0.13, "en": 0.11})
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
    augment: bool = True
    music_dir: str | None = None
    noise_dir: str | None = None
    workers: int = 2
    eval_every: int = 1000
    save_every: int = 500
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
            x = read_audio(r["audio"])
            if self.aug:
                rng = np.random.default_rng([self.cfg.seed, self.epoch, i, j])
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
def lr_factor(step, warmup, total):
    if step < warmup:
        return (step + 1) / warmup
    return 0.02 + 0.98 * 0.5 * (1 + math.cos(math.pi * min(1.0, (step - warmup) / max(1, total - warmup))))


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
        x = processor([read_audio(r["audio"]) for r in batch], sampling_rate=SAMPLE_RATE, return_tensors="pt", padding=True)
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
    from transformers import AutoConfig, AutoModelForCTC, AutoProcessor

    started = time.time()
    acc = Accelerator(mixed_precision=cfg.precision, gradient_accumulation_steps=cfg.accumulate, cpu=cfg.precision == "no")
    set_seed(cfg.seed)
    out = Path(cfg.out)
    last, best = out / "last", out / "best"
    if not last.exists() and (out / "last.old").exists():  # killed between two renames
        (out / "last.old").rename(last)
    resume = (last / "state.pt").exists()
    state = dict(step=0, epoch=0, batch=0, best=None)

    src = str(last) if resume else cfg.base
    processor = AutoProcessor.from_pretrained(src)
    config = AutoConfig.from_pretrained(src)
    config.audio_config.layerdrop = 0.0  # skipped layers would leave DDP waiting for gradients
    model = AutoModelForCTC.from_pretrained(src, config=config, dtype=torch.float32)
    model.config.ctc_zero_infinity = True
    if cfg.grad_checkpoint:
        model.gradient_checkpointing_enable(gradient_checkpointing_kwargs={"use_reentrant": False})
    if cfg.freeze_conv:
        frozen = 0
        for name, p in model.named_parameters():
            if "conv_layers" in name:
                p.requires_grad_(False)
                frozen += p.numel()
        if not frozen:
            raise RuntimeError("freeze_conv found no convolution layers in this model")
    params = [p for p in model.parameters() if p.requires_grad]
    opt = make_optimizer(cfg, params)
    model, opt = acc.prepare(model, opt)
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
        state["best"] = None
    state["dev"] = dev_id
    hours = {l: round(sum(r["duration"] for r in rows if r["lang"] == l) / 3600, 1) for l in {r["lang"] for r in rows}}
    acc.print(f"train hours {hours}, dev clips {n}, {sum(p.numel() for p in params) / 1e6:.0f}M trainable, {acc.num_processes} process(es)")
    out.mkdir(parents=True, exist_ok=True)

    def log(**kw):
        if acc.is_main_process:
            with open(out / "log.jsonl", "a", encoding="utf-8") as f:
                f.write(json.dumps(dict(step=state["step"], hours=round((time.time() - started) / 3600, 3), **kw)) + "\n")
        acc.print(state["step"], kw, flush=True)

    def save(dst: Path, with_state: bool):
        acc.wait_for_everyone()
        if acc.is_main_process:
            tmp = dst.with_name(dst.name + ".tmp")
            shutil.rmtree(tmp, ignore_errors=True)
            acc.unwrap_model(model).save_pretrained(tmp)
            processor.save_pretrained(tmp)
            if with_state:
                torch.save(dict(optimizer=opt.state_dict(), state=state), tmp / "state.pt")
            replace_dir(tmp, dst)
        acc.wait_for_everyone()

    def check():
        metrics = None
        if acc.is_main_process:
            metrics = evaluate(acc.unwrap_model(model), processor, dev, acc.device, cfg.batch_seconds)
        box = [metrics]
        if acc.num_processes > 1:
            torch.distributed.broadcast_object_list(box, 0)
        metrics = box[0]
        score = dev_score(metrics)
        log(dev=metrics, score=score)
        if state["best"] is None or score < state["best"]:
            state["best"] = score
            save(best, False)
        return metrics

    if state["step"] == 0:
        check()  # the untouched base model, to compare against
    model.train()
    losses, stop, t0 = [], state["step"] >= cfg.max_steps, time.time()
    while not stop:
        rng = random.Random(cfg.seed + state["epoch"])
        batches = make_batches(balance(rows, cfg.lang_share, rng), cfg.batch_seconds, rng)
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
                    norm = acc.clip_grad_norm_(params, cfg.clip_grad)
                    # fp16's loss scaler skips such steps itself; the others would ruin the model.
                    if cfg.precision != "fp16" and not torch.isfinite(norm):
                        acc.print(f"step {state['step']}: gradient is not finite, skipped")
                        opt.zero_grad()
                    for g in opt.param_groups:
                        g["lr"] = cfg.lr * lr_factor(state["step"], cfg.warmup, cfg.max_steps)
                opt.step()
                opt.zero_grad()
            if torch.isfinite(loss):
                losses.append(loss.detach())
            state["batch"] += 1
            if not acc.sync_gradients:
                continue
            state["step"] += 1
            if state["step"] % cfg.log_every == 0:
                log(loss=round(torch.stack(losses).mean().item(), 4) if losses else None, lr=opt.param_groups[0]["lr"],
                    sec_per_step=round((time.time() - t0) / cfg.log_every, 2))
                losses, t0 = [], time.time()
            late = torch.tensor(float(time.time() - started > cfg.max_hours * 3600), device=acc.device)
            stop = state["step"] >= cfg.max_steps or bool(acc.reduce(late, "sum") > 0)
            if stop or state["step"] % cfg.eval_every == 0:
                check()
                t0 = time.time()
            if stop or state["step"] % cfg.save_every == 0:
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
    a = p.parse_args(argv)
    train(load_config(a.config, a.set))


if __name__ == "__main__":
    main()

"""Measures WER / CER per source and per sound condition.

    python -m ghag.evaluate --model ctc:out/ps-1b --manifest data/test.jsonl \\
        --scenes clean,phone,music,nasheed,field --out results/ps-1b.json
"""

from __future__ import annotations

import argparse
import json
import time
import zlib
from pathlib import Path

import numpy as np

from .audio import read_audio
from .augment import AugmentConfig, Augmenter
from .metrics import error_rates
from .models import load


def read_manifest(path) -> list[dict]:
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def pick(rows, per_source, max_seconds):
    """The same clips every time: ordered by a hash, first N of each source."""
    rows = [r for r in rows if r["duration"] <= max_seconds]
    rows.sort(key=lambda r: zlib.crc32(Path(r["audio"]).name.encode()))
    seen, out = {}, []
    for r in rows:
        k = (r["lang"], r["source"])
        seen[k] = seen.get(k, 0) + 1
        if per_source is None or seen[k] <= per_source:
            out.append(r)
    return out


def distort(x, scene, key):
    """Repeatable: each clip always gets the same noise, whatever the model."""
    if scene == "clean":
        return x
    rng = np.random.default_rng(zlib.crc32(f"{scene}/{key}".encode()))
    y = Augmenter(AugmentConfig(speed=0)).scene(x.astype(np.float64), scene, rng)
    return (0.5 * y / (np.abs(y).max() + 1e-9)).astype(np.float32)


def rms(x) -> float:
    return float(np.sqrt(np.mean(np.square(x)))) if len(x) else 0.0


def run(model, rows, scenes, batch_seconds=60.0, memory=None):
    out = []
    for scene in scenes:
        todo = sorted(rows, key=lambda r: r["duration"])
        while todo:
            batch = [todo.pop(0)]
            while todo and (len(batch) + 1) * todo[0]["duration"] <= batch_seconds:
                batch.append(todo.pop(0))
            clips = [distort(read_audio(r["audio"]), scene, Path(r["audio"]).name) for r in batch]
            t = time.perf_counter()
            hyps = model.transcribe(clips, [r["lang"] for r in batch], **(dict(memory=memory) if memory else {}))
            each = (time.perf_counter() - t) / len(batch)
            out += [dict(scene=scene, source=r["source"], lang=r["lang"], ref=r["text"], hyp=h,
                         seconds=r["duration"], took=each, clip=Path(r["audio"]).name, rms=round(rms(x), 6)) for r, h, x in zip(batch, hyps, clips)]
        print(f"{scene}: {len(rows)} clips done", flush=True)
    return out


def table(results) -> list[dict]:
    groups = {}
    for r in results:
        groups.setdefault((r["scene"], r["lang"], r["source"]), []).append(r)
    rows = []
    for (scene, lang, source), g in groups.items():
        e = error_rates([r["ref"] for r in g], [r["hyp"] for r in g], lang)
        rtf = sum(r["took"] for r in g) / sum(r["seconds"] for r in g)
        rows.append(dict(scene=scene, lang=lang, source=source, **e, rtf=round(rtf, 3)))
    return rows


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--model", required=True, help="[ctc|whisper]:path")
    p.add_argument("--manifest", required=True)
    p.add_argument("--scenes", default="clean")
    p.add_argument("--sources", help="only these, comma separated")
    p.add_argument("--langs")
    p.add_argument("--per-source", type=int)
    p.add_argument("--max-seconds", type=float, default=40)
    p.add_argument("--batch-seconds", type=float, default=60)
    p.add_argument("--device")
    p.add_argument("--threads", type=int)
    p.add_argument("--memory", action="store_true", help="write Pashto with the word memory (words.py)")
    p.add_argument("--out", type=Path)
    a = p.parse_args(argv)
    if a.threads:
        import torch

        torch.set_num_threads(a.threads)
    rows = read_manifest(a.manifest)
    if a.sources:
        rows = [r for r in rows if r["source"] in a.sources.split(",")]
    if a.langs:
        rows = [r for r in rows if r["lang"] in a.langs.split(",")]
    rows = pick(rows, a.per_source, a.max_seconds)
    if not rows:
        raise SystemExit("no clips match")
    memory = None
    if a.memory:
        from .words import memories as remembered

        memory = remembered()
    # Every language of ours, as on air: the model has to find out for itself which one it hears.
    results = run(load(a.model, a.device), rows, a.scenes.split(","), a.batch_seconds, memory)
    t = table(results)
    print(f"{'scene':9}{'lang':5}{'source':10}{'clips':>6}{'WER':>8}{'CER':>8}{'rtf':>7}")
    for r in t:
        print(f"{r['scene']:9}{r['lang']:5}{r['source']:10}{r['clips']:6}{r['wer']:8.2f}{r['cer']:8.2f}{r['rtf']:7.2f}")
    if a.out:
        a.out.parent.mkdir(parents=True, exist_ok=True)
        a.out.write_text(json.dumps(dict(model=a.model, table=t, clips=results), ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()

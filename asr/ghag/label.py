"""Uses a model to check labels, or to write labels for new recordings.

    python -m ghag.label check  --model CKPT --manifest data/unchecked.jsonl --out data/checked.jsonl
    python -m ghag.label pseudo --model CKPT --second OTHER --audio recordings/ --out data/tv.jsonl --clips data/audio/tv

``check`` keeps a clip when the model hears roughly its text. It is for clips that
no person has confirmed, not for tests.

``pseudo`` is how the model learns television and radio, where no transcripts
exist: it writes captions for the recordings and keeps a line only when a second,
different model writes nearly the same. Do not use the app's Gemini captions as
labels: Google's API terms bar using it to build models that compete with it.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

from . import SAMPLE_RATE
from .audio import clip_name, read_audio
from .data import AUDIO
from .evaluate import read_manifest
from .live import LiveCaptioner
from .metrics import error_rates
from .models import load
from .text import clean


def disagreement(a: str, b: str, lang: str) -> float:
    """CER of the two texts, 0 to 100 and above."""
    return error_rates([a], [b], lang)["cer"]


def check(model, rows, batch_seconds=60.0):
    """Yields (row, cer) for every clip, in batches of similar length."""
    todo = sorted(rows, key=lambda r: r["duration"])
    while todo:
        batch = [todo.pop(0)]
        while todo and (len(batch) + 1) * todo[0]["duration"] <= batch_seconds:
            batch.append(todo.pop(0))
        hyps = model.transcribe([read_audio(r["audio"]) for r in batch], [r["lang"] for r in batch])
        for r, h in zip(batch, hyps):
            yield r, disagreement(r["text"], h, r["lang"])


def pseudo(model, second, x: np.ndarray, lang: str, max_cer: float, min_prob: float):
    """Yields (start, end, text) for lines both models agree on."""
    cap = LiveCaptioner(model)
    for e in cap.feed(x) + cap.flush():
        text = clean(e.text, lang)
        if e.kind != "final" or len(text.split()) < 2 or np.mean([w.prob for w in e.words]) < min_prob:
            continue
        lo, hi = max(0.0, e.start - 0.2), min(len(x) / SAMPLE_RATE, e.end + 0.2)
        other = second.transcribe([x[int(lo * SAMPLE_RATE) : int(hi * SAMPLE_RATE)]], [lang])[0]
        if disagreement(text, other, lang) <= max_cer:
            yield lo, hi, text


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("check")
    c.add_argument("--manifest", required=True)
    c.add_argument("--max-cer", type=float, default=30)
    s = sub.add_parser("pseudo")
    s.add_argument("--second", required=True, help="another model, [kind:]path")
    s.add_argument("--audio", type=Path, required=True, help="folder of recordings")
    s.add_argument("--clips", type=Path, required=True)
    s.add_argument("--lang", default="ps")
    s.add_argument("--max-cer", type=float, default=12)
    s.add_argument("--min-prob", type=float, default=0.8)
    for q in (c, s):
        q.add_argument("--model", required=True)
        q.add_argument("--out", type=Path, required=True)
        q.add_argument("--device")
    a = p.parse_args(argv)
    model, kept, total = load(a.model, a.device), 0.0, 0.0
    a.out.parent.mkdir(parents=True, exist_ok=True)
    with open(a.out, "w", encoding="utf-8") as f:
        if a.cmd == "check":
            for r, cer in check(model, read_manifest(a.manifest)):
                total += r["duration"]
                if cer <= a.max_cer:
                    kept += r["duration"]
                    f.write(json.dumps({**r, "split": "train", "check_cer": cer}, ensure_ascii=False) + "\n")
        else:
            import soundfile as sf

            files = sorted(q for q in a.audio.rglob("*") if q.suffix.lower() in AUDIO)
            if not files:
                raise SystemExit(f"no recordings under {a.audio}")
            second = load(a.second, a.device)
            a.clips.mkdir(parents=True, exist_ok=True)
            for path in files:
                x = read_audio(path)
                total += len(x) / SAMPLE_RATE
                for k, (lo, hi, text) in enumerate(pseudo(model, second, x, a.lang, a.max_cer, a.min_prob)):
                    dst = (a.clips / clip_name(path, k)).resolve()
                    sf.write(str(dst), x[int(lo * SAMPLE_RATE) : int(hi * SAMPLE_RATE)], SAMPLE_RATE)
                    kept += hi - lo
                    f.write(json.dumps(dict(audio=str(dst), duration=round(hi - lo, 3), text=text, raw=text, lang=a.lang, source="pseudo",
                                            split="train", speaker=path.stem, license="own recording"), ensure_ascii=False) + "\n")
    print(f"kept {kept / 3600:.2f} of {total / 3600:.2f} hours")


if __name__ == "__main__":
    main()

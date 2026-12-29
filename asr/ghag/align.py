"""Finds when each word was said, and cuts long recordings into training clips.

    python -m ghag.align --model hf-audio/omniasr-ctc-1b-v2 --manifest data/train.jsonl \\
        --out data/train-cut.jsonl --clips data/audio/cut

With several manifests ``--out`` is a folder. Clips up to ``--max-seconds`` pass through. Longer ones (omni's 25-45 s answers, or a
news programme with its text) are force-aligned and cut at the pauses between words.
"""

from __future__ import annotations

import argparse
import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from . import SAMPLE_RATE
from .audio import clip_name, read_audio
from .quiet import pieces


@dataclass
class Word:
    text: str
    start: float
    end: float
    prob: float  # mean confidence of its letters, 0 to 1


def words_from_ids(path, probs, frame_s: float, tokenizer, blank: int, offset: float = 0.0) -> list[Word]:
    """Groups a CTC frame path into words with times."""
    pieces = []  # [token id, first frame, last frame, prob sum]
    prev = blank
    for i, (t, p) in enumerate(zip(path, probs)):
        if t == blank:
            prev = blank
        elif t == prev:
            pieces[-1][2] = i
        else:
            pieces.append([t, i, i, p])
            prev = t
    words, cur = [], None
    for t, a, b, p in pieces:
        s = tokenizer.convert_ids_to_tokens(t).replace("▁", " ")
        if s.strip() == "" or s.startswith("<"):
            cur = None if s.strip() == "" else cur
            continue
        if s.startswith(" "):
            cur = None
        if cur is None:
            cur = [s.strip(), a, b, [p]]
            words.append(cur)
        else:
            cur[0] += s
            cur[2] = b
            cur[3].append(p)
    return [Word(w, offset + a * frame_s, offset + (b + 1) * frame_s, float(np.mean(ps))) for w, a, b, ps in words]


def align(model, x: np.ndarray, text: str) -> list[Word] | None:
    """Word times of a known text, or None when it cannot fit the audio."""
    import torch
    import torchaudio.functional as F

    # A long answer is heard piece by piece, cut in its quietest moments, and aligned as one.
    parts = [model.logits([x[a:b]])[0][0] for a, b in (pieces(x, 30.0, 15.0) if len(x) > 45 * SAMPLE_RATE else [(0, len(x))])]
    logp = torch.cat(parts).log_softmax(-1).cpu()[None]
    tok = model.processor.tokenizer
    ids = tok(text, add_special_tokens=False)["input_ids"]
    blank = model.model.config.blank_token_id
    repeats = sum(a == b for a, b in zip(ids, ids[1:]))
    if not ids or logp.shape[1] < len(ids) + repeats:
        return None
    path, scores = F.forced_align(logp, torch.tensor([ids], dtype=torch.int32), blank=blank)
    frame = len(x) / SAMPLE_RATE / logp.shape[1]
    return words_from_ids(path[0].tolist(), scores[0].exp().tolist(), frame, tok, blank)


def cut_points(words: list[Word], target: float, longest: float) -> list[tuple[int, int]]:
    """Word ranges [a, b) for pieces up to ``longest`` seconds.

    Each piece ends at the widest pause after ``target`` seconds.
    """
    out, a = [], 0
    while a < len(words):
        if words[-1].end - words[a].start <= longest:
            out.append((a, len(words)))
            break
        best, gap = None, -1.0
        for b in range(a + 1, len(words)):
            span = words[b - 1].end - words[a].start
            if span > longest:
                break
            g = words[b].start - words[b - 1].end
            if (span >= target and g >= gap) or best is None:
                best, gap = b, g if span >= target else -1.0
            elif span < target:
                best = b
        if best is None:  # one word longer than a whole piece: here the model lost its way
            a += 1
            continue
        out.append((a, best))
        a = best
    return out


def main(argv=None):
    from .evaluate import read_manifest
    from .models import CtcModel

    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--model", required=True)
    p.add_argument("--manifest", action="append", required=True)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--part", default="1/1", metavar="K/N", help="only every N-th row from the K-th on, to share the work")
    p.add_argument("--clips", type=Path, required=True)
    p.add_argument("--target-seconds", type=float, default=6)
    p.add_argument("--max-seconds", type=float, default=15)
    p.add_argument("--min-prob", type=float, default=0.35, help="drop pieces the model does not hear")
    p.add_argument("--limit", type=int)
    p.add_argument("--device")
    a = p.parse_args(argv)
    model, first, step = CtcModel(a.model, a.device), *map(int, a.part.split("/"))
    a.clips.mkdir(parents=True, exist_ok=True)
    for manifest in a.manifest:
        out = a.out if len(a.manifest) == 1 else a.out / Path(manifest).name
        out.parent.mkdir(parents=True, exist_ok=True)
        cut_all(model, read_manifest(manifest)[first - 1 :: step], out, a)


def cut_all(model, rows, out: Path, a):
    import soundfile as sf

    kept, cut, dropped, tmp = 0, 0, 0, out.with_name(out.name + ".tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        done = 0
        for r in rows:
            if r["duration"] <= a.max_seconds:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
                kept += 1
                continue
            if a.limit is not None and done >= a.limit:
                continue
            done += 1
            x = read_audio(r["audio"])
            words = align(model, x, r["text"])
            if not words:
                dropped += 1
                continue
            for k, (i, j) in enumerate(cut_points(words, a.target_seconds, a.max_seconds)):
                part = words[i:j]
                if np.mean([w.prob for w in part]) < a.min_prob:
                    dropped += 1
                    continue
                # Half of the pause on each side, at most 0.3 s.
                lo = part[0].start - min(0.3, (part[0].start - (words[i - 1].end if i else 0)) / 2)
                nxt = words[j].start if j < len(words) else len(x) / SAMPLE_RATE
                hi = part[-1].end + min(0.3, (nxt - part[-1].end) / 2)
                y = x[int(max(0, lo) * SAMPLE_RATE) : int(hi * SAMPLE_RATE)]
                path = (a.clips / clip_name(r["audio"], k)).resolve()
                sf.write(str(path), y, SAMPLE_RATE)
                text = " ".join(w.text for w in part)
                f.write(json.dumps({**r, "audio": str(path), "duration": round(len(y) / SAMPLE_RATE, 3), "text": text, "raw": text},
                                   ensure_ascii=False) + "\n")
                cut += 1
    tmp.rename(out)
    print(f"{out.name}: kept {kept} short clips, cut {cut} new clips, dropped {dropped}", flush=True)


if __name__ == "__main__":
    main()

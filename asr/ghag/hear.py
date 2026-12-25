"""From sound to words with their times, for one clip or a whole recording."""

from __future__ import annotations

import numpy as np

from . import SAMPLE_RATE
from .align import Word, words_from_ids

MIN_PROB = 0.45  # below this the "words" are music or noise
SILENCE_DB = -75.0  # speech recorded far too softly is still understood at -60


def level(x: np.ndarray) -> float:
    """Loudness in dB, 0 for the loudest possible."""
    return 20 * float(np.log10(np.sqrt(np.mean(np.square(x))) + 1e-9)) if len(x) else -180.0


def hear(model, clips: list[np.ndarray], offsets: list[float], langs=None, min_prob=MIN_PROB, silence_db=SILENCE_DB,
         memory=None) -> list[list[Word]]:
    """The words of each clip; none where there is only silence, noise or music.

    With ``memory`` (``words.memories()``) Pashto and Dari are told apart and written with its help.
    """
    out: list[list[Word]] = [[] for _ in clips]
    ask = [i for i, x in enumerate(clips) if len(x) >= SAMPLE_RATE // 10 and level(x) >= silence_db]
    if not ask:
        return out
    logits, frames = model.logits([clips[i] for i in ask], langs)
    top = logits.softmax(-1).max(-1)
    for row, (i, n) in enumerate(zip(ask, frames)):
        words = words_from_ids(top.indices[row, :n].tolist(), top.values[row, :n].tolist(), len(clips[i]) / SAMPLE_RATE / n,
                               model.processor.tokenizer, model.model.config.blank_token_id, offsets[i])
        if words and np.mean([w.prob for w in words]) >= min_prob:
            out[i] = recall(model, logits[row, :n], words, len(clips[i]) / SAMPLE_RATE / n, offsets[i], memory, langs) if memory else words
    return out


def recall(model, logits, words: list[Word], frame: float, offset: float, memory, langs=None) -> list[Word]:
    """The same clip written again with the word memory; as it was when that is neither Pashto nor Dari."""
    from .words import follow

    text, logp, near, letters, blank_at = remember(model, logits, " ".join(w.text for w in words), memory, langs)
    path = follow(logp, [letters.index(c) for c in text], blank_at) if near is not None else None
    if path is None:
        return words
    sure = np.exp(logp[np.arange(len(path)), path])
    return words_from_ids([int(near[k]) for k in path], sure.tolist(), frame, model.processor.tokenizer, int(near[blank_at]), offset)


def remember(model, logits, plain: str, memory: dict, langs=None):
    """(text, ln chances, numbers of their letters, those letters, which one is blank).

    ``plain`` is what the model wrote alone. It is kept, without the rest, when it is neither Pashto nor Dari.
    """
    from .words import recall

    tok, blank = model.processor.tokenizer, model.model.config.blank_token_id
    logp = logits.log_softmax(-1).cpu().numpy()
    near = np.flatnonzero(logp.max(0) > -30)  # the letters that were heard at all
    near = near if blank in near else np.append(near, blank)
    letters = [tok.convert_ids_to_tokens(int(i)).replace("▁", " ") for i in near]
    blank_at = int(np.flatnonzero(near == blank)[0])
    got = recall(logp[:, near], letters, blank_at, memory, tuple(langs or model.langs))
    return (got[1], got[2], near, letters, blank_at) if got else (plain, None, None, None, None)


def pieces(x: np.ndarray, longest=20.0, shortest=8.0) -> list[tuple[int, int]]:
    """Cuts a recording in the middle of its quietest moments, so that no word is cut in two."""
    step = SAMPLE_RATE // 50
    n = len(x) // step
    power = np.square(x[: n * step]).reshape(n, step).mean(1) if n else np.zeros(0)
    # A pause is judged over a fifth of a second.
    power = np.convolve(power, np.ones(10) / 10, "same") if n >= 10 else power
    out, a = [], 0
    while len(x) - a > longest * SAMPLE_RATE:
        lo = a // step + int(shortest * 50)
        near = power[lo : a // step + int(longest * 50)]
        b = first = lo + int(np.argmin(near))
        while b + 1 < lo + len(near) and power[b + 1] <= 1.5 * power[first] + 1e-7:
            b += 1
        b = (first + b + 1) // 2 * step
        out.append((a, b))
        a = b
    return out + [(a, len(x))]


def write(model, x: np.ndarray, langs=None, batch=1, tick=None, memory=None) -> list[Word]:
    """Every word of a recording of any length. ``tick`` hears how far it is, 0 to 1."""
    cuts, words = pieces(x), []
    for i in range(0, len(cuts), batch):
        part = cuts[i : i + batch]
        for found in hear(model, [x[a:b] for a, b in part], [a / SAMPLE_RATE for a, _ in part], langs, memory=memory):
            words += found
        if tick:
            tick(min(1.0, (i + batch) / len(cuts)))
    return words

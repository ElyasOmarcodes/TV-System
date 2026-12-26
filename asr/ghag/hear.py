"""From sound to words with their times, for one clip or a whole recording."""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from . import SAMPLE_RATE
from .align import Word, words_from_ids

MIN_PROB = 0.45  # below this the "words" are music or noise
SILENCE_DB = -75.0  # speech recorded far too softly is still understood at -60


def level(x: np.ndarray) -> float:
    """Loudness in dB, 0 for the loudest possible."""
    return 20 * float(np.log10(np.sqrt(np.mean(np.square(x))) + 1e-9)) if len(x) else -180.0


def hear(model, clips: list[np.ndarray], offsets: list[float], langs=None, min_prob=MIN_PROB, silence_db=SILENCE_DB,
         memory=None, others=None) -> list[list[Word]]:
    """The words of each clip; none where there is only silence, noise or music.

    With ``memory`` (``words.memories()``) the languages are told apart, and Pashto and Dari written with its help.
    ``others`` is the model ours began as. Training ours for Pashto cost it some Arabic and English, so ``others`` writes these two.
    """
    out: list[list[Word]] = [[] for _ in clips]
    langs = tuple(langs or model.langs)
    ask = [i for i, x in enumerate(clips) if len(x) >= SAMPLE_RATE // 10 and level(x) >= silence_db]
    if not ask:
        return out
    if others and not set(langs) - {"ar", "en"}:
        model = others
    logits, frames = model.logits([clips[i] for i in ask], langs)
    top = logits.softmax(-1).max(-1)
    foreign = {}
    for row, (i, n) in enumerate(zip(ask, frames)):
        frame = len(clips[i]) / SAMPLE_RATE / n
        words = words_from_ids(top.indices[row, :n].tolist(), top.values[row, :n].tolist(), frame,
                               model.processor.tokenizer, model.model.config.blank_token_id, offsets[i])
        if not words or np.mean([w.prob for w in words]) < min_prob:
            continue
        out[i] = words
        if memory and model is not others:
            heard = letters_heard(model, logits[row, :n])
            lang = language(heard, memory, langs)
            if lang in ("ps", "fa"):
                out[i] = recall(model, heard, words, frame, offsets[i], memory, lang)
            elif lang and others:
                foreign.setdefault(lang, []).append(i)
    for lang, many in foreign.items():
        again = hear(others, [clips[i] for i in many], [offsets[i] for i in many], (lang,), min_prob, silence_db)
        for i, words in zip(many, again):
            out[i] = words or out[i]
    return out


@dataclass
class Heard:
    """What the model heard in one clip, with only the letters that had a chance at all."""

    logp: np.ndarray  # ln chances: frames x letters
    near: np.ndarray  # the numbers of these letters in the model
    letters: list[str]
    blank: int  # which of them is the blank


def letters_heard(model, logits) -> Heard:
    tok, blank = model.processor.tokenizer, model.model.config.blank_token_id
    logp = logits.log_softmax(-1).cpu().numpy()
    near = np.flatnonzero(logp.max(0) > -30)
    near = near if blank in near else np.append(near, blank)
    letters = [tok.convert_ids_to_tokens(int(i)).replace("▁", " ") for i in near]
    return Heard(logp[:, near], near, letters, int(np.flatnonzero(near == blank)[0]))


def language(heard: Heard, memory: dict, langs) -> str | None:
    from .words import language

    return language(heard.logp, heard.letters, heard.blank, memory, langs)


def remember(heard: Heard, memory: dict, lang: str) -> tuple[str, np.ndarray]:
    """The text of a Pashto or Dari clip written with the word memory, and the chances it was read from."""
    from .words import recall

    return recall(heard.logp, heard.letters, heard.blank, memory, lang)


def recall(model, heard: Heard, words: list[Word], frame: float, offset: float, memory, lang: str) -> list[Word]:
    """The words of a Pashto or Dari clip written again with the word memory."""
    from .words import follow

    text, logp = remember(heard, memory, lang)
    path = follow(logp, [heard.letters.index(c) for c in text], heard.blank)
    if path is None:
        return words
    sure = np.exp(logp[np.arange(len(path)), path])
    return words_from_ids([int(heard.near[k]) for k in path], sure.tolist(), frame, model.processor.tokenizer, int(heard.near[heard.blank]), offset)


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


def write(model, x: np.ndarray, langs=None, batch=1, tick=None, memory=None, others=None) -> list[Word]:
    """Every word of a recording of any length. ``tick`` hears how far it is, 0 to 1."""
    cuts, words = pieces(x), []
    for i in range(0, len(cuts), batch):
        part = cuts[i : i + batch]
        for found in hear(model, [x[a:b] for a, b in part], [a / SAMPLE_RATE for a, _ in part], langs, memory=memory, others=others):
            words += found
        if tick:
            tick(min(1.0, (i + batch) / len(cuts)))
    return words

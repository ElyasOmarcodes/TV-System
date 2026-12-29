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


HOLE = 1.2  # seconds of sound without a word that are heard again


def holes(x: np.ndarray, words: list[Word], shortest=HOLE) -> list[tuple[float, float]]:
    """Where a clip goes on as loud as before but nothing was written, in seconds.

    When a second speaker goes on in another language, the model often follows one of the two and leaves the other out.
    """
    long = len(x) / SAMPLE_RATE
    marks = [(0.0, 0.0), *((w.start, w.end) for w in words), (long, long)]
    out = []
    for (_, a), (b, _) in zip(marks, marks[1:]):
        # A letter is written a little after it began to sound.
        a, b = a + (0.15 if a else 0.0), b - (0.1 if b < long else 0.0)
        if b - a >= shortest and level(x[int(a * SAMPLE_RATE) : int(b * SAMPLE_RATE)]) > level(x) - 12:
            out.append((a, b))
    return out


def speakers(model, clips: list[np.ndarray], memory, langs, longest=5.0, shortest=1.6) -> list[list[tuple[int, int]]]:
    """Cuts each clip where the language changes: [(from, to)] in samples.

    A model that hears two languages in one clip often follows one of the speakers only. So short pieces are heard
    first, each on its own, to learn which language they are in; a clip in one language stays whole.
    """
    cuts = [pieces(x, longest, shortest) for x in clips]
    todo = [(i, a, b) for i, c in enumerate(cuts) if len(c) > 1 for a, b in c]
    told: dict[int, list] = {i: [] for i, *_ in todo}
    for k in range(0, len(todo), 4):
        part = todo[k : k + 4]
        logits, frames = model.logits([clips[i][a:b] for i, a, b in part], langs)
        for row, n, (i, a, b) in zip(logits, frames, part):
            heard = letters_heard(model, row[:n])
            told[i].append((a, b, turns(heard, memory, langs), n))
    out = [[(0, len(x))] for x in clips]
    for i, rows in told.items():
        runs = []  # [language, from, to]
        for a, b, parts, n in rows:
            for lo, hi, lang in parts:
                lo, hi = a + lo * (b - a) // n, a + hi * (b - a) // n
                if lang is None and runs or runs and runs[-1][0] in (lang, None):
                    runs[-1] = [runs[-1][0] or lang, runs[-1][1], hi]
                else:
                    runs.append([lang, lo, hi])
        if len(runs) > 1 and all(hi - lo >= SAMPLE_RATE for _, lo, hi in runs):
            out[i] = [(lo, hi) for _, lo, hi in runs]
    return out


def hear(model, clips: list[np.ndarray], offsets: list[float], langs=None, min_prob=MIN_PROB, silence_db=SILENCE_DB,
         memory=None, others=None) -> list[list[Word]]:
    """The words of each clip, see ``hear_once``. Two languages in one clip are heard one by one, and so is what was left out."""
    langs = tuple(langs or model.langs)
    if memory and {"ps", "fa"} <= set(langs):
        loud = [level(x) >= silence_db for x in clips]
        found = iter(speakers(model, [x for x, ok in zip(clips, loud) if ok], memory, langs))
        spans = [next(found) if ok else [(0, len(x))] for x, ok in zip(clips, loud)]
        if any(len(s) > 1 for s in spans):
            flat = [(i, a, b) for i, s in enumerate(spans) for a, b in s]
            words = fill(model, [clips[i][a:b] for i, a, b in flat], [offsets[i] + a / SAMPLE_RATE for i, a, _ in flat],
                         langs, min_prob, silence_db, memory, others)
            out: list[list[Word]] = [[] for _ in clips]
            for (i, *_), w in zip(flat, words):
                out[i] += w
            return out
    return fill(model, clips, offsets, langs, min_prob, silence_db, memory, others)


def fill(model, clips, offsets, langs, min_prob, silence_db, memory, others) -> list[list[Word]]:
    """The words of each clip; what was left out between them is heard again on its own."""
    out = hear_once(model, clips, offsets, langs, min_prob, silence_db, memory, others)
    again = []
    for i, (x, at, words) in enumerate(zip(clips, offsets, out)):
        if words:
            again += [(i, a, x[int(a * SAMPLE_RATE) : int(b * SAMPLE_RATE)])
                      for a, b in holes(x, [Word(w.text, w.start - at, w.end - at, w.prob) for w in words])]
    if again:
        # A little stricter: most of what is left out is music.
        found = hear_once(model, [x for *_, x in again], [offsets[i] + a for i, a, _ in again], langs, max(min_prob, 0.6), silence_db, memory, others)
        for (i, *_), words in zip(again, found):
            out[i] = sorted(out[i] + words, key=lambda w: w.start)
    return out


ODD = 7.5  # real Pashto is written with words more usual than this, Dari in the guise of Pashto is not


def oddness(words: list[Word], memory) -> float:
    from .words import usual

    return usual([w.text for w in words], memory)


def hear_once(model, clips: list[np.ndarray], offsets: list[float], langs=None, min_prob=MIN_PROB, silence_db=SILENCE_DB,
         memory=None, others=None) -> list[list[Word]]:
    """The words of each clip; none where there is only silence, noise or music.

    With ``memory`` (``words.memories()``) the languages are told apart, and Pashto and Dari written with its help.
    ``others`` is the model ours began as. Training ours for Pashto cost it some Arabic and English, so ``others`` writes these two.
    It cost it the Dari of Kabul's streets as well, which ours writes as if it were Pashto; ``others`` is asked when Pashto words are odd.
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
    foreign, said, doubt = {}, {}, []
    for row, (i, n) in enumerate(zip(ask, frames)):
        frame = len(clips[i]) / SAMPLE_RATE / n
        words = words_from_ids(top.indices[row, :n].tolist(), top.values[row, :n].tolist(), frame,
                               model.processor.tokenizer, model.model.config.blank_token_id, offsets[i])
        if not words or np.mean([w.prob for w in words]) < min_prob:
            continue
        out[i] = words
        if memory and model is not others:
            heard = letters_heard(model, logits[row, :n])
            parts = turns(heard, memory, langs)
            found = said[i] = []  # what was said in each language, one after the other
            for k, (a, b, lang) in enumerate(parts):
                at, end = offsets[i] + a * frame, offsets[i] + b * frame
                own = words if len(parts) == 1 else [w for w in words if at - 1e-6 <= w.start < end - 1e-6]
                if lang in ("ps", "fa"):
                    own = recall(model, heard.part(a, b), own, frame, at, memory, lang)
                    if lang == "ps" and others and {"ps", "fa"} <= set(langs) and len(own) > 2 and (odd := oddness(own, memory["ps"])) > ODD:
                        doubt.append((i, k, a, b, frame, odd))
                elif lang and others:
                    foreign.setdefault(lang, []).append((i, k, a, b, frame))
                found.append(own)
    for lang, many in foreign.items():
        # A letter is written a little after it began to sound.
        spans = [(max(0.0, a * frame - 0.1) if a else 0.0, b * frame) for _, _, a, b, frame in many]
        again = hear_once(others, [clips[i][int(lo * SAMPLE_RATE) : round(hi * SAMPLE_RATE)] for (i, *_), (lo, hi) in zip(many, spans)],
                     [offsets[i] + lo for (i, *_), (lo, _) in zip(many, spans)], (lang,), min_prob, silence_db)
        for (i, k, *_), words in zip(many, again):
            said[i][k] = words or said[i][k]
    if doubt:
        spans = [(max(0.0, a * frame - 0.1) if a else 0.0, b * frame) for _, _, a, b, frame, _ in doubt]
        again = hear_once(others, [clips[i][int(lo * SAMPLE_RATE) : round(hi * SAMPLE_RATE)] for (i, *_), (lo, hi) in zip(doubt, spans)],
                          [offsets[i] + lo for (i, *_), (lo, _) in zip(doubt, spans)], ("fa",), min_prob, silence_db, {"fa": memory["fa"]})
        for (i, k, *_, odd), words in zip(doubt, again):
            if len(words) > 2 and oddness(words, memory["fa"]) < odd + 1:
                said[i][k] = words
    for i, found in said.items():
        out[i] = [w for words in found for w in words]
    return out


@dataclass
class Heard:
    """What the model heard in one clip, with only the letters that had a chance at all."""

    logp: np.ndarray  # ln chances: frames x letters
    near: np.ndarray  # the numbers of these letters in the model
    letters: list[str]
    blank: int  # which of them is the blank

    def part(self, a: int, b: int) -> "Heard":
        return Heard(self.logp[a:b], self.near, self.letters, self.blank)


def letters_heard(model, logits) -> Heard:
    tok, blank = model.processor.tokenizer, model.model.config.blank_token_id
    logp = logits.log_softmax(-1).cpu().numpy()
    near = np.flatnonzero(logp.max(0) > -30)
    near = near if blank in near else np.append(near, blank)
    letters = [tok.convert_ids_to_tokens(int(i)).replace("▁", " ") for i in near]
    return Heard(logp[:, near], near, letters, int(np.flatnonzero(near == blank)[0]))


def turns(heard: Heard, memory: dict, langs) -> list[tuple[int, int, str | None]]:
    """[(from frame, to frame, language)]: another speaker may go on in another language."""
    from .words import turns

    return turns(heard.logp, heard.letters, heard.blank, memory, langs)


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

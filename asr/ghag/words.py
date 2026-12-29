"""The word memory: which Pashto and Dari words exist, and which follow each other.

The model hears letters. Where one was unclear it writes a word that nobody
uses, or one that does not belong there. ``read`` weighs how well each word was
heard against how often it follows the two words before it in half a billion
words of well-spelled Pashto, or a smaller collection of Dari. It knows nothing
of the other languages, so ``tongue`` decides first.

``ps_words.bin`` was made by ``tools/collect_words.py``, ``fa_words.bin`` by ``tools/collect_dari.py``.
"""

from __future__ import annotations

import io
import lzma
import math
from functools import lru_cache
from pathlib import Path

import numpy as np

from .text import PASHTO_ONLY, letters as letters_of

BITS = 18  # of a word's number
UNKNOWN, EDGE = 0, 1  # an unknown word; the beginning or end of a line
FIRST = 2  # number of the most frequent word
STEP = 12  # costs (-ln of the chance) are kept in twelfths
FILE = Path(__file__).with_name("ps_words.bin")
_NEVER = -1e10


def _key(*ids) -> int:
    k = 0
    for i in ids:
        k = k << BITS | i
    return k


class Words:
    """Chances of single words, pairs and threes, with backing off in between."""

    def __init__(self, path=FILE):
        with np.load(io.BytesIO(lzma.decompress(Path(path).read_bytes()))) as f:
            self.words = f["words"].tobytes().decode().split("\n")
            self.one, self.one_rest = f["one"] / STEP, f["one_rest"] / STEP
            self.pairs, self.pair, self.pair_rest = joined(f, "pairs"), f["pair"] / STEP, f["pair_rest"] / STEP
            self.threes, self.three = joined(f, "threes"), f["three"] / STEP
        self.numbers = {w: i for i, w in enumerate(self.words, FIRST)}
        self.begun = {}  # what a word that starts like this costs at least
        for w, i in self.numbers.items():  # the most frequent first
            for n in range(1, len(w) + 1):
                self.begun.setdefault(w[:n], -float(self.one[i]))
        self.known = {}

    @staticmethod
    def _find(keys, key) -> int:
        i = int(np.searchsorted(keys, np.uint64(key)))
        return i if i < len(keys) and int(keys[i]) == key else -1

    def chance(self, u: int, v: int, w: int) -> float:
        """ln P(w after u v)."""
        key = (u, v, w)
        if key not in self.known:
            if len(self.known) > 2_000_000:
                self.known.clear()
            self.known[key] = -self._cost(u, v, w)
        return self.known[key]

    def _cost(self, u, v, w) -> float:
        rest = 0.0
        if u and v:
            i = self._find(self.threes, _key(u, v, w))
            if i >= 0:
                return float(self.three[i])
            i = self._find(self.pairs, _key(u, v))
            rest = float(self.pair_rest[i]) if i >= 0 else 0.0
        if v:
            i = self._find(self.pairs, _key(v, w))
            if i >= 0:
                return rest + float(self.pair[i])
            rest += float(self.one_rest[v])
        return rest + float(self.one[w])


def is_pashto(text: list[str], words: Words) -> bool:
    """Whether these words, as the model heard them, are Pashto rather than Dari, Arabic or English.

    Half of the evidence is how usual the words are, half the letters only Pashto has.
    """
    if not text:
        return False
    cost = [min(16.0, float(words.one[words.numbers[w]])) if w in words.numbers else 16.0 for w in text]
    own = [any(c in PASHTO_ONLY for c in w) for w in text]
    return sum(cost) / len(text) - 10 * sum(own) / len(text) < 10.2


def usual(text: list[str], words: Words) -> float:
    """What these words cost on average: about 8 in their own language, 12 to 16 in another."""
    return sum(min(16.0, float(words.one[words.numbers[w]])) if w in words.numbers else 16.0 for w in text) / len(text)


def tongue(pashto: str, dari: str, memories: dict[str, Words]) -> str | None:
    """Which language was spoken: "ps", "fa" or neither.

    The model often writes Dari with the letters of Pashto, so both are given:
    the sound written with the letters of Pashto, and of Dari. The usual words tell.
    """
    ps, fa = pashto.split(), dari.split()
    if not ps or not fa:
        return None
    a, b = usual(ps, memories["ps"]), usual(fa, memories["fa"])
    own = sum(any(c in PASHTO_ONLY for c in w) and w in memories["ps"].numbers for w in ps) / len(ps)
    return ("ps" if a - 3 * own < b else "fa") if min(a - 10 * own, b) < 10.2 else None


def joined(f, name) -> np.ndarray:
    """Sorted numbers, kept as the bytes of their differences."""
    planes = f[name]
    d = np.zeros(planes.shape[1], np.uint64)
    for i, p in enumerate(planes):
        d |= p.astype(np.uint64) << np.uint64(8 * i)
    return np.cumsum(d, dtype=np.uint64)


def split(keys: np.ndarray) -> np.ndarray:
    d = np.diff(keys, prepend=np.uint64(0))
    many = max(1, (int(d.max(initial=0)).bit_length() + 7) // 8)
    return np.stack([(d >> np.uint64(8 * i) & np.uint64(255)).astype(np.uint8) for i in range(many)])


@lru_cache(maxsize=2)
def memory(lang="ps") -> Words:
    return Words(FILE.with_name(f"{lang}_words.bin"))


@lru_cache(maxsize=1)
def memories() -> dict[str, Words]:
    return dict(ps=memory("ps"), fa=memory("fa"))


def only(logp: np.ndarray, letters: list[str], blank: int, lang: str) -> np.ndarray:
    """The same chances when nothing but the letters of ``lang`` may be written."""
    ok = letters_of((lang,)) | {" "}
    out = np.where([i == blank or c in ok for i, c in enumerate(letters)], logp, -1e4)
    most = out.max(1, keepdims=True)
    return out - most - np.log(np.exp(out - most).sum(1, keepdims=True))


def plain(logp: np.ndarray, letters: list[str], blank: int) -> str:
    """The likeliest letter of every frame, as the model alone writes."""
    ids = logp.argmax(-1)
    ids = ids[np.append(True, ids[1:] != ids[:-1])]
    return " ".join("".join(letters[i] for i in ids if i != blank).split())


@lru_cache(maxsize=1)
def arabic() -> dict[str, float]:
    """-ln of the chance of the usual Arabic words (``tools/collect_arabic.py``)."""
    with open(FILE.with_name("ar_words.txt"), encoding="utf-8") as f:
        return {w: float(cost) for w, cost in map(str.split, f)}


def language(logp: np.ndarray, letters: list[str], blank: int, known: dict[str, Words], langs=("ps", "fa")) -> str | None:
    """Which of ``langs`` was spoken in this clip; None when that is not clear."""
    said = plain(logp, letters, blank)
    if "en" in langs and 2 * sum("a" <= c <= "z" for c in said) > len(said.replace(" ", "")):
        return "en"
    if "ps" in langs and "fa" in langs and "fa" in known:
        lang = tongue(*(plain(only(logp, letters, blank, l), letters, blank) for l in ("ps", "fa")), known)
    else:
        lang = next((l for l in ("ps", "fa") if l in langs and l in known), None)
        if lang == "ps" and not is_pashto(said.split(), known["ps"]):
            lang = None
    if lang is None and "ar" in langs:
        text = {l: plain(only(logp, letters, blank, l), letters, blank).split() for l in ("ar", *known)}
        # Few words prove nothing. The Arabic of our tests is clearer than this by 1 to 6.
        if len(text["ar"]) > 2 and all(text.values()):
            cost = sum(arabic().get(w, 16.0) for w in text["ar"]) / len(text["ar"])
            if cost + 1 < min(usual(text[l], known[l]) for l in known):
                return "ar"
    return lang


def spoken(logp: np.ndarray, letters: list[str], blank: int) -> list[tuple[str, int]]:
    """The words of ``plain`` and the frame each one begins in."""
    ids, out, cur = logp.argmax(-1), [], None
    before = blank
    for k, i in enumerate(ids):
        if i != before and i != blank:
            if letters[i].strip() == "":
                cur = None
            elif cur is None:
                cur = [letters[i], k]
                out.append(cur)
            else:
                cur[0] += letters[i]
        before = i
    return [(w, k) for w, k in out]


TURN = 8.0  # what a change of language costs: a few words must speak for it


def turns(logp: np.ndarray, letters: list[str], blank: int, known: dict[str, Words], langs=("ps", "fa"), change=TURN, fewest=3) -> list[tuple[int, int, str | None]]:
    """Which language is spoken from frame to frame: [(from, to, language)].

    A report in Dari may follow a Pashto speaker without a pause. Every word is weighed as Pashto, Dari, Arabic and
    English at the place where it was heard, and the cheapest way through the clip is taken, where each change costs ``change``.
    A part counts only when ``language`` agrees about it; otherwise the clip stays in one piece.
    """
    whole = [(0, len(logp), language(logp, letters, blank, known, langs))]
    heard = spoken(logp, letters, blank)
    cuts = [k for _, k in heard[1:]]
    if len(heard) < 2 * fewest or not {"ps", "fa"} <= set(langs) or not {"ps", "fa"} <= set(known):
        return whole

    def cost(lang):
        """(frame, cost) of every word when the sound is written in this language."""
        if lang == "en":
            return [(k, 6.0 if sum("a" <= c <= "z" for c in w) * 2 > len(w) else 16.0) for w, k in heard]
        said = spoken(only(logp, letters, blank, lang), letters, blank)
        if lang == "ar":
            return [(k, arabic().get(w, 16.0) + 1.0) for w, k in said]
        words = known[lang]
        return [(k, (min(16.0, float(words.one[words.numbers[w]])) if w in words.numbers else 16.0)
                 - 3 * (lang == "ps" and w in words.numbers and any(c in PASHTO_ONLY for c in w))) for w, k in said]

    names = [l for l in ("ps", "fa", "ar", "en") if l in langs]
    edges = [0, *cuts, len(logp)]
    # What each piece between two cuts costs in each language. A word that another spelling cut or joined falls in one of them.
    table = np.zeros((len(edges) - 1, len(names)))
    for j, l in enumerate(names):
        for k, c in cost(l):
            table[min(np.searchsorted(edges, k + 2, "right") - 1, len(table) - 1), j] += c
    best, back = table[0].copy(), []
    for row in table[1:]:
        stay, jump = best, best.min() + change
        back.append(np.where(stay <= jump, np.arange(len(names)), best.argmin()))
        best = np.minimum(stay, jump) + row
    j = int(best.argmin())
    path = [j]
    for b in reversed(back):
        path.append(j := int(b[j]))
    path.reverse()
    parts, a = [], 0
    for k in range(1, len(path) + 1):
        if k == len(path) or path[k] != path[a]:
            parts.append((edges[a], edges[k], names[path[a]], k - a))
            a = k
    if len(parts) == 1:
        return whole
    for a, b, l, many in parts:
        if many < fewest or language(logp[a:b], letters, blank, known, langs) != l:
            return whole
    return [(a, b, l) for a, b, l, _ in parts]


def recall(logp: np.ndarray, letters: list[str], blank: int, known: dict[str, Words], lang: str) -> tuple[str, np.ndarray]:
    """The text of a Pashto or Dari clip, and the chances it was read from."""
    logp = only(logp, letters, blank, "fa") if lang == "fa" else logp
    return read(logp, letters, blank, known[lang]), logp


def _add(a: float, b: float) -> float:
    """ln(e^a + e^b)"""
    if a < b:
        a, b = b, a
    return a if b < a - 40 else a + math.log1p(math.exp(b - a))


def read(logp: np.ndarray, letters: list[str], blank: int, words: Words, before: tuple[str, ...] | None = None, weight=0.4, bonus=0.6,
         strange=-18.0, strange_letter=-1.0, width=16, cut=-7.0, most=8) -> str:
    """The most likely text of one clip.

    ``logp`` [frames, letters] are the model's ln chances. ``weight`` is how much
    the memory counts, ``bonus`` keeps it from preferring few words, and a word it
    does not know costs ``strange`` and ``strange_letter`` for each letter.
    ``before`` holds the words said just before this clip: () at the beginning
    of a text, None when nobody knows.
    """
    begun, number, chance = words.begun, words.numbers, words.chance

    def cost(history, word):
        """What the memory says to this word, and the history after it."""
        i = number.get(word, UNKNOWN)
        s = chance(*history, i) if i else strange + strange_letter * len(word)
        return weight * s + bonus, (history[1], i)

    history = (UNKNOWN, UNKNOWN) if before is None else tuple([EDGE, EDGE, *(number.get(w, UNKNOWN) for w in before[-2:])][-2:])
    # text so far -> [ends in blank, ends in its last letter, memory's sum, last two words, where the word under way starts]
    beam = {"": [0.0, _NEVER, 0.0, history, 0]}
    order = np.argsort(-logp, axis=1)[:, : most + 1]
    for t in range(len(logp)):
        row = logp[t]
        quiet = float(row[blank])
        if quiet > -1e-3:  # nothing is said here
            for e in beam.values():
                e[0], e[1] = _add(e[0], e[1]) + quiet, _NEVER
            continue
        heard = [(letters[i], float(row[i])) for i in order[t] if i != blank and row[i] > cut]
        new = {}
        for text, (pb, pl, s, h, start) in beam.items():
            both, last = _add(pb, pl), text[-1:]
            e = new.get(text)
            if e is None:
                e = new[text] = [_NEVER, _NEVER, s, h, start]
            e[0] = _add(e[0], both + quiet)
            for c, l in heard:
                if c == last:  # the same letter goes on, or a second one after a blank
                    e[1] = _add(e[1], pl + l)
                    p = pb + l
                else:
                    p = both + l
                if p < -1e9 or (c == " " and (not text or last == " ")):
                    continue
                longer = text + c
                f = new.get(longer)
                if f is None:
                    if c == " ":
                        more, after = cost(h, text[start:])
                        f = new[longer] = [_NEVER, _NEVER, s + more, after, len(longer)]
                    else:
                        f = new[longer] = [_NEVER, _NEVER, s, h, start]
                f[1] = _add(f[1], p)

        def rank(item):
            text, (pb, pl, s, _, start) = item
            r = _add(pb, pl) + s
            if len(text) > start:  # a word under way pays early for what it will cost at least
                part = text[start:]
                r += weight * begun.get(part, strange + strange_letter * len(part))
            return r

        beam = dict(sorted(new.items(), key=rank, reverse=True)[:width]) if len(new) > 1 else new
    best = {}
    for text, (pb, pl, s, h, start) in beam.items():
        more = cost(h, text[start:])[0] if len(text) > start else 0.0
        best[text.strip()] = max(best.get(text.strip(), -math.inf), _add(pb, pl) + s + more)
    return max(best, key=best.get)


def follow(logp: np.ndarray, ids: list[int], blank: int) -> list[int] | None:
    """For each frame the letter of a known text, or blank: the likeliest way to say it in this time."""
    n, frames = len(ids), len(logp)
    if not n or frames < n + sum(a == b for a, b in zip(ids, ids[1:])):
        return None
    path = np.full(2 * n + 1, blank)
    path[1::2] = ids
    skip = np.zeros(2 * n + 1, bool)
    skip[3::2] = path[3::2] != path[1:-2:2]
    emit = logp[:, path]
    a = np.full(2 * n + 1, -np.inf)
    a[:2] = emit[0, :2]
    came = np.zeros((frames, 2 * n + 1), np.int8)
    for t in range(1, frames):
        one = np.concatenate([[-np.inf], a[:-1]])
        two = np.where(skip, np.concatenate([[-np.inf, -np.inf], a[:-2]]), -np.inf)
        ways = np.stack([a, one, two])
        came[t] = ways.argmax(0)
        a = ways.max(0) + emit[t]
    s = 2 * n if a[2 * n] > a[2 * n - 1] else 2 * n - 1
    if not np.isfinite(a[s]):
        return None
    out = [0] * frames
    for t in range(frames - 1, -1, -1):
        out[t] = int(path[s])
        s -= int(came[t, s])
    return out


def write(path, words: list[str], one, pairs, pair, threes, three, spare=(0.6, 0.75, 0.85)) -> dict:
    """Turns counts into chances and saves them.

    ``one`` counts by number (unknown, edge, words...), ``pairs`` and ``threes``
    are sorted keys and ``pair`` and ``three`` their counts. ``spare`` is what every
    count gives up for words that were not seen there (absolute discounting).
    """
    one = np.asarray(one, np.float64)[: len(words) + FIRST]
    size = len(one)
    everything = one.sum()
    p1 = np.maximum(one, 0.5) / everything
    pair, three = np.asarray(pair, np.float64), np.asarray(three, np.float64)
    low = np.uint64((1 << BITS) - 1)
    v, w = (pairs >> np.uint64(BITS)).astype(np.int64), (pairs & low).astype(np.int64)
    kinds, sums = np.bincount(v, minlength=size), np.bincount(v, weights=pair, minlength=size)
    seen = np.maximum(one, sums)
    rest1 = np.clip(1 - (sums - spare[1] * kinds) / np.maximum(seen, 1), 1e-3, 1)
    p2 = np.maximum(pair - spare[1], 0) / seen[v] + rest1[v] * p1[w]

    context = np.searchsorted(pairs, threes >> np.uint64(BITS))
    known = (context < len(pairs)) & (pairs[np.minimum(context, len(pairs) - 1)] == threes >> np.uint64(BITS))
    threes, three, context = threes[known], three[known], context[known]
    kinds, sums = np.bincount(context, minlength=len(pairs)), np.bincount(context, weights=three, minlength=len(pairs))
    seen = np.maximum(pair, sums)
    rest2 = np.clip(1 - (sums - spare[2] * kinds) / seen, 1e-3, 1)
    # P(w | v) of each three's last two words, backed off where that pair was not kept.
    at = np.searchsorted(pairs, threes & np.uint64((1 << 2 * BITS) - 1))
    found = (at < len(pairs)) & (pairs[np.minimum(at, len(pairs) - 1)] == threes & np.uint64((1 << 2 * BITS) - 1))
    v, w = (threes >> np.uint64(BITS) & low).astype(np.int64), (threes & low).astype(np.int64)
    lower = np.where(found, p2[np.minimum(at, len(pairs) - 1)], rest1[v] * p1[w])
    p3 = np.maximum(three - spare[2], 0) / seen[context] + rest2[context] * lower

    small = lambda p: np.clip(np.round(-np.log(p) * STEP), 0, 255).astype(np.uint8)
    f = io.BytesIO()
    np.savez(f, words=np.frombuffer("\n".join(words).encode(), np.uint8), one=small(p1), one_rest=small(rest1), pairs=split(pairs),
             pair=small(p2), pair_rest=small(rest2), threes=split(threes), three=small(p3))
    Path(path).write_bytes(lzma.compress(f.getvalue(), preset=6))
    return dict(words=len(words), pairs=len(pairs), threes=len(threes), megabytes=round(Path(path).stat().st_size / 1e6, 1))


ENDINGS = "ها های هایی هایش هایم هایت هایمان هایتان هایشان ای ی تر ترین اند ام اش ات".split()


def apart(text: str, words: Words) -> str:
    """Persian that has lost the thin spaces inside its words, «میکرد» and «بچههای», written as our labels are: «می کرد», «بچه های».

    A word is taken apart where its two parts are usual and the whole is not. After a letter that never joins the
    next one, as in «شهرها», nothing was lost.
    """
    def cost(w):
        return float(words.one[words.numbers[w]]) if w in words.numbers else 17.0

    def one(w):
        found = [(cost(w), w)]
        for a in ("نمی", "می"):
            if w.startswith(a) and len(w) > len(a) + 1:
                found.append((cost(w[len(a) :]) + 1, f"{a} {w[len(a):]}"))
        for b in ENDINGS:
            a = w[: -len(b)]
            # «ی» and «ای» stand apart only after a silent ه: «همه ی», «خانه ای».
            if w.endswith(b) and len(a) > 2 and a[-1] not in "اآدذرزژو" and (b[0] == "ه" or a.endswith("ه")):
                found.append((cost(a) + 1, f"{a} {b}"))
        return min(found)[1]

    return " ".join(map(one, text.split()))

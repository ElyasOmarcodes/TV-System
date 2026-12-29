"""Text rules for training labels and for scoring.

Pashto is written in several ways: Afghan and Pakistani letter forms, Arabic
keyboards that give ي and ك, Urdu keyboards that give ٹ and ے. A model that
sees one sound spelled five ways learns none of them well, so every label is
brought to one Afghan-standard spelling before training.

Two levels:
- ``clean``: the training label, and what the user reads in a caption. It keeps
  distinctions that matter to a reader (ی / ي, ې, ۍ, ئ), and gives every word
  one spelling (``respell``).
- ``score_form``: for WER only. It also folds spelling choices that nobody
  would call a wrong word (ي / ی, أ / ا, ZWNJ / space).
"""

from __future__ import annotations

import re
import unicodedata
from functools import lru_cache
from pathlib import Path

ZWNJ = "\u200c"

# Same letter, other code point.
_COMMON = {
    "ك": "ک", "ڪ": "ک", "ى": "ی",
    "ہ": "ه", "ھ": "ه", "ە": "ه", "ۂ": "ه", "ۀ": "ه", "ۃ": "ه",
    "ٱ": "ا", "ٲ": "أ",
    "\u0640": "",  # tatweel
}
_PASHTO = {
    # Urdu / Pakistani forms -> Afghan standard
    "ٹ": "ټ", "ڈ": "ډ", "ڑ": "ړ", "گ": "ګ", "ݢ": "ګ", "ڬ": "ګ", "ݨ": "ڼ", "ں": "ن",
    "ے": "ی", "ۓ": "ئ", "ێ": "ې", "ٸ": "ئ", "ٶ": "ؤ", "ة": "ه",
}
_PERSIAN = {"ي": "ی", "ة": "ه", "ګ": "گ", "ے": "ی"}
# Arabic keeps its own yeh and kaf.
_ARABIC = {"ک": "ك", "ڪ": "ك", "ی": "ي", "ہ": "ه", "ھ": "ه", "ە": "ه", "ٱ": "ا", "گ": "ك", "\u0640": ""}

_TABLES = {
    "ps": str.maketrans({**_COMMON, **_PASHTO}),
    "fa": str.maketrans({**_COMMON, **_PERSIAN}),
    "ar": str.maketrans(_ARABIC),
    "en": str.maketrans({"’": "'", "‘": "'", "`": "'"}),
}

_LETTERS = {
    "ps": "ءآأؤئابتثجحخدذرزسشصضطظعغفقلمنهوپچژکيټډړږښڅځڼګېۍی",
    "fa": "ءآأؤئابتثجحخدذرزسشصضطظعغفقلمنهوپچژکگی",
    "ar": "ءآأؤإئابةتثجحخدذرزسشصضطظعغفقكلمنهويى",
    "en": "abcdefghijklmnopqrstuvwxyz'",
}
_NOT_LETTER = {k: re.compile(f"[^{re.escape(v)} ]") for k, v in _LETTERS.items()}


def letters(langs) -> frozenset[str]:
    """Every letter the given languages use, for limiting what a model may write."""
    return frozenset("".join(_LETTERS[l] for l in langs))


_TAG = re.compile(r"<[^<>]{0,40}>|\[[^\[\]]{0,40}\]")  # <noise>, <hesitation>, [music]
_MARKS = re.compile(r"[\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06ed]")
_HIDDEN = re.compile(r"[\u200b\u200d-\u200f\u202a-\u202e\u2060-\u2069\ufeff\u00ad]")
_DIGIT = re.compile(r"[0-9\u0660-\u0669\u06f0-\u06f9]")
_LATIN = re.compile(r"[a-z]", re.I)
_ARABIC_LETTER = re.compile(r"[\u0620-\u064a\u066e-\u06d3\u06fa-\u06ff\u0750-\u077f]")
_SPACE = re.compile(r"\s+")

# Another language inside a text: "دا وايي <ar>بسم الله</ar> او بیا" (the school's app writes this).
_RUN = re.compile(r"<(ps|fa|ar|en)>(.*?)</\1>", re.S)


def runs(text: str, lang: str) -> list[tuple[str, str]]:
    """The text in pieces of one language each; what stands between no marks is in ``lang``."""
    out, at = [], 0
    for m in _RUN.finditer(text):
        out += [(lang, text[at : m.start()]), (m[1], m[2])]
        at = m.end()
    return [(l, t) for l, t in out + [(lang, text[at:])] if t.strip()]


# Letters only Pashto uses. Their presence is a strong sign of Pashto text.
PASHTO_ONLY = frozenset("ټډړږښڅځڼګېۍ")


@lru_cache(maxsize=1)
def spellings() -> dict[str, str]:
    """How people also write a word -> how most good pages write it (``tools/collect_words.py``)."""
    with open(Path(__file__).with_name("ps_spelling.tsv"), encoding="utf-8") as f:
        return dict(line.rstrip("\n").split("\t") for line in f)


def respell(text: str) -> str:
    """کیږي -> کېږي, چي -> چې, ډیر -> ډېر, دکابل -> د کابل.

    Only where one spelling is plainly the usual one. دی, دي and دې are three
    words, so they stay as they are.
    """
    table = spellings()
    # Inside a word ي and ی look the same.
    words = (w[:-1].replace("ي", "ی") + w[-1] for w in text.split())
    return " ".join(table.get(w, w) for w in words)


def clean(text: str, lang: str) -> str:
    """Canonical lower-case label without punctuation or tags, each language with its own letters."""
    if _RUN.search(text):
        return " ".join(filter(None, (clean(t, l) for l, t in runs(text, lang))))
    text = _TAG.sub(" ", text)
    if lang != "en":
        # NFC composes ي + ٔ into ئ before marks go.
        text = unicodedata.normalize("NFC", text)
    text = unicodedata.normalize("NFKC", text)
    text = _HIDDEN.sub("", text)
    text = _MARKS.sub("", text) if lang != "en" else text
    text = text.lower().translate(_TABLES[lang])
    if lang != "en":
        text = text.replace(ZWNJ, " ")
    text = _NOT_LETTER[lang].sub(" ", text)
    return respell(text) if lang == "ps" else _SPACE.sub(" ", text).strip()


def reject_reason(text: str, lang: str) -> str | None:
    """Why a raw transcript cannot be a training label, or None if it can.

    Digits are the main case: "۲۰۲۴" does not say which words were spoken.
    """
    if _RUN.search(text):
        return next((why for l, t in runs(text, lang) if (why := reject_reason(t, l)) not in (None, "empty")), None if clean(text, lang) else "empty")
    bare = _TAG.sub(" ", text)
    if _DIGIT.search(unicodedata.normalize("NFKC", bare)):
        return "digits"
    if lang != "en" and _LATIN.search(bare):
        return "latin"
    if lang == "en" and _ARABIC_LETTER.search(bare):
        return "script"
    if not clean(text, lang):
        return "empty"
    return None


_SCORE = str.maketrans({"ي": "ی", "ى": "ی", "ك": "ک", "أ": "ا", "إ": "ا", "آ": "ا", "ة": "ه", "ء": None})


def score_form(text: str, lang: str) -> str:
    """The form in which reference and hypothesis are compared."""
    text = clean(text, lang)
    if lang == "en":
        return text.replace("'", "")
    return _SPACE.sub(" ", text.translate(_SCORE)).strip()


def pashto_letter_share(text: str) -> float:
    """Share of words holding a letter that only Pashto uses (0 to 1)."""
    words = text.split()
    return sum(any(c in PASHTO_ONLY for c in w) for w in words) / len(words) if words else 0.0

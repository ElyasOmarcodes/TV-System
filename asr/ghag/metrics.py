"""Word and character error rates."""

from __future__ import annotations

from .text import score_form


def edit_distance(a, b) -> int:
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i]
        for j, y in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[-1] + 1, prev[j - 1] + (x != y)))
        prev = cur
    return prev[-1]


def error_rates(refs: list[str], hyps: list[str], langs: list[str] | str) -> dict:
    """Corpus-level WER and CER in percent (errors / reference length)."""
    if isinstance(langs, str):
        langs = [langs] * len(refs)
    if not len(refs) == len(hyps) == len(langs):
        raise ValueError("refs, hyps and langs differ in length")
    we = wn = ce = cn = 0
    for r, h, lang in zip(refs, hyps, langs):
        r, h = score_form(r, lang), score_form(h, lang)
        we += edit_distance(r.split(), h.split())
        wn += len(r.split())
        r, h = r.replace(" ", ""), h.replace(" ", "")
        ce += edit_distance(r, h)
        cn += len(r)
    return {
        "wer": round(100 * we / max(wn, 1), 2),
        "cer": round(100 * ce / max(cn, 1), 2),
        "clips": len(refs),
        "words": wn,
    }


def disagreement(a: str, b: str, lang: str) -> float:
    """CER of the two texts, 0 to 100 and above."""
    return error_rates([a], [b], lang)["cer"]

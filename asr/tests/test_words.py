import numpy as np
import pytest

from ghag import words as W
from ghag.align import words_from_ids
from ghag.hear import hear
from fakes import FakeCtc, Tokenizer, say

LETTERS = Tokenizer.vocab


def counts(lines):
    """What ``tools/collect_words.py`` hands to ``write``, for a few lines."""
    seen = {}
    for l in lines:
        for w in l.split():
            seen[w] = seen.get(w, 0) + 1
    names = sorted(seen, key=lambda w: -seen[w])
    number = {w: i for i, w in enumerate(names, W.FIRST)}
    one, two, three = np.zeros(len(names) + W.FIRST), {}, {}
    for l in lines:
        ids = [W.EDGE, W.EDGE, *(number[w] for w in l.split()), W.EDGE]
        for i in ids[2:]:
            one[i] += 1
        for a, b, c in zip(ids, ids[1:], ids[2:]):
            two[W._key(b, c)] = two.get(W._key(b, c), 0) + 1
            three[W._key(a, b, c)] = three.get(W._key(a, b, c), 0) + 1
    keys = lambda d: np.array(sorted(d), np.uint64)
    return names, one, keys(two), [two[int(k)] for k in keys(two)], keys(three), [three[int(k)] for k in keys(three)]


@pytest.fixture()
def small(tmp_path):
    lines = ["سلام ښځ", "سلام ښه", "سلام ښه نن", "ښه نن سلام", "نن ښه"] * 3
    W.write(tmp_path / "w.bin", *counts(lines))
    return W.Words(tmp_path / "w.bin")


def test_chances_add_up(small):
    ids = [W.UNKNOWN, W.EDGE, *small.numbers.values()]
    n = small.numbers
    for u, v in ((W.EDGE, W.EDGE), (W.EDGE, n["سلام"]), (n["سلام"], n["ښه"]), (n["نن"], n["ښځ"]), (W.UNKNOWN, W.UNKNOWN)):
        assert sum(np.exp(small.chance(u, v, w)) for w in ids) == pytest.approx(1, abs=0.12)  # kept in twelfths
    assert small.chance(W.EDGE, n["سلام"], n["ښه"]) > small.chance(W.EDGE, n["سلام"], n["ښځ"]) > small.chance(W.EDGE, n["سلام"], n["نن"])


def scores(text, unsure=()):
    """ln chances of a clip that says ``text``; ``unsure`` letters (place, other letter) are heard as either."""
    rows, other = [], dict(unsure)
    for i, c in enumerate(text):
        p = np.full(len(LETTERS), 1e-6)
        p[LETTERS.index(c)] = 1
        if i in other:
            p[LETTERS.index(c)], p[LETTERS.index(other[i])] = 0.45, 0.55
        blank = np.full(len(LETTERS), 1e-6)
        blank[0] = 1
        rows += [p, blank]
    p = np.array(rows)
    return np.log(p / p.sum(1, keepdims=True)).astype(np.float32)


def test_an_unclear_letter_is_settled_by_the_words(small):
    logp = scores("سلام ښه نن", unsure=[(6, "ځ")])  # «ښځ» or «ښه»: only the letter after it was unclear
    greedy = "".join(LETTERS[i] for i in logp.argmax(1) if i)
    assert greedy == "سلام ښځ نن"
    assert W.read(logp, LETTERS, 0, small, ()) == "سلام ښه نن"
    assert W.read(logp, LETTERS, 0, small, ("سلام",), weight=0.0, bonus=0.0, strange=0, strange_letter=0) == greedy


def test_a_word_nobody_knows_stays_when_it_was_clear(small):
    assert W.read(scores("سلام بيپس"), LETTERS, 0, small) == "سلام بيپس"


def test_double_letters_and_silence(small):
    assert W.read(scores("سلام اللا"), LETTERS, 0, small) == "سلام اللا"
    assert W.read(np.log(np.eye(len(LETTERS), dtype=np.float32)[[0] * 20] + 1e-9), LETTERS, 0, small) == ""


def test_following_a_known_text_gives_every_letter_its_time():
    ids = [LETTERS.index(c) for c in "سلام ښه"]
    path = W.follow(scores("سلام ښه"), ids, 0)
    assert [i for i in path if i] == ids and len(path) == 2 * len(ids)
    words = words_from_ids(path, [1.0] * len(path), 0.02, Tokenizer(), 0)
    assert [w.text for w in words] == ["سلام", "ښه"] and words[1].start == pytest.approx(0.2)
    assert W.follow(np.zeros((3, 16)), ids, 0) is None  # too short for so many letters


@pytest.mark.parametrize("many", [1, 20])
def test_captions_use_the_memory_and_keep_their_times(small, monkeypatch, many):
    monkeypatch.setattr(W, "is_pashto", lambda text, words: True)
    x = say(" ".join(["سلام ښه نن"] * many))
    plain, helped = (hear(FakeCtc(), [x], [5.0], langs=("ps",), memory=m)[0] for m in (None, dict(ps=small)))
    assert [w.text for w in helped] == [w.text for w in plain] == ["سلام", "ښه", "نن"] * many
    assert all(abs(a.start - b.start) < 0.05 and abs(a.end - b.end) < 0.05 for a, b in zip(plain, helped))


def test_the_four_languages_are_told_apart_and_dari_gets_its_own_letters():
    known, every = W.memories(), ("ps", "fa", "ar", "en")
    letters = ["", " ", *sorted(W.letters_of(every))]

    def heard(text, also=()):
        """Chances of ``text``; ``also`` says which letter was nearly as likely as another."""
        rows, near = [], dict(also)
        for c in text:
            p = np.full(len(letters), 1e-6)
            p[letters.index(c)] = 1
            if c in near:
                p[letters.index(near[c])] = 0.4
            rows += [p, np.eye(len(letters))[0] + 1e-6]
        p = np.array(rows)
        return np.log(p / p.sum(1, keepdims=True)).astype(np.float32)

    # As the model wrote it on Radio Azadi: Dari with the letters of Pashto.
    dari = heard("پېشرفت زندګی در افغانستان متوقف نېست و مردم مې تواند کار کند", {"ې": "ی", "ګ": "گ"}.items())
    assert W.language(dari, letters, 0, known) == W.language(dari, letters, 0, known, every) == "fa"
    text, logp = W.recall(dari, letters, 0, known, "fa")
    assert text.startswith("پیشرفت زندگی در افغانستان متوقف نیست")
    assert W.follow(logp, [letters.index(c) for c in text], 0)
    pashto = heard("نن په کابل کې د امنیت شورا غونډه وشوه", {"ې": "ی", "ګ": "گ"}.items())
    assert all(W.language(pashto, letters, 0, known, l) == "ps" for l in (("ps",), ("ps", "fa"), every))
    assert W.recall(pashto, letters, 0, known, "ps")[0] == "نن په کابل کې د امنیت شورا غونډه وشوه"
    arabic = heard("اجتمع مجلس الأمن اليوم في العاصمة وناقش الوضع في المنطقة")
    assert W.language(arabic, letters, 0, known, every) == "ar" and W.language(arabic, letters, 0, known) is None
    assert all(W.language(x, letters, 0, known, ("ar",)) is None for x in (dari, pashto))
    assert W.language(heard("the security council met in kabul today"), letters, 0, known, every) == "en"
    # A report in Dari follows the presenter without a pause.
    both = np.concatenate([pashto, dari])
    first, then = W.turns(both, letters, 0, known, every)
    assert (first[2], then[2]) == ("ps", "fa") and abs(first[1] - len(pashto)) <= 10 and (first[0], then[0], then[1]) == (0, first[1], len(both))
    assert [x[2] for x in W.turns(np.concatenate([dari, pashto]), letters, 0, known, every)] == ["fa", "ps"]
    assert W.turns(pashto, letters, 0, known, every) == [(0, len(pashto), "ps")] and len(W.turns(dari, letters, 0, known)) == 1
    assert W.language(heard("سلام"), letters, 0, known, ("ar", "en")) is None and W.language(heard(" "), letters, 0, known, every) is None


def test_the_real_memory_knows_pashto_from_its_neighbours():
    m = W.memory()
    assert len(m.words) == 200_000 and {"د", "په", "کېږي", "افغانستان"} <= m.numbers.keys()
    assert W.is_pashto("نن په کابل کې د امنیت شورا غونډه وشوه".split(), m)
    assert not W.is_pashto("امروز در کابل نشست شورای امنیت برگزار شد".split(), m)
    assert not W.is_pashto("the security council met in kabul today".split(), m)
    assert not W.is_pashto([], m)
    for other in ("the security council met in kabul today", "اجتمع مجلس الامن اليوم في العاصمة وناقش الوضع", ""):
        assert W.tongue(other, other, W.memories()) is None
    n = m.numbers
    assert m.chance(n["د"], n["افغانستان"], n["د"]) > m.chance(n["د"], n["افغانستان"], n["زما"])


def test_persian_words_get_their_lost_spaces_back():
    fa = W.memory("fa")
    assert W.apart("او ورق جور میکند و کسی متوجه نمیشود", fa) == "او ورق جور می کند و کسی متوجه نمی شود"
    assert W.apart("تندیسهای برنزی بچهها رفتهاند همهی", fa) == "تندیس های برنزی بچه ها رفته اند همه ی"
    right = "آنها در شهرها و روزهای سرد میان مردم تهی دست بودند"  # «شهرها» never had a space, and «میان» is a word
    assert W.apart(right, fa) == right

import pytest

from ghag.metrics import error_rates
from ghag.text import clean, pashto_letter_share, reject_reason, score_form, spellings


@pytest.mark.parametrize(
    "raw, want",
    [
        ("په دې حالت کې مې پام شو.", "په دې حالت کې مې پام شو"),
        ("زه د كابل په ښار كې يم", "زه د کابل په ښار کې یم"),  # Arabic kaf
        ("گټه", "ګټه"),  # Persian gaf
        ("سړے لاڑ", "سړی لاړ"),  # Pakistani forms
        ("زۀ", "زه"),
        ("<noise>هو، <hesitation> ښه", "هو ښه"),
        ("مُحَمَّد", "محمد"),
        ("راغلـــې", "راغلې"),
        ("ليکنې\u200cلوستنې", "لیکنې لوستنې"),
        ("ﺉ", "ئ"),
    ],
)
def test_clean_pashto(raw, want):
    assert clean(raw, "ps") == want


def test_clean_keeps_every_pashto_letter():
    s = "ټ ډ ړ ږ ښ څ ځ ڼ ګ ې ۍ ئ ي ی"
    assert clean(s, "ps") == s


def test_clean_is_stable():
    for s in ("سړے، گټه! كور", "کتاب‌ها"):
        assert clean(clean(s, "ps"), "ps") == clean(s, "ps")


def test_every_pashto_word_has_one_spelling():
    assert clean("دا څنګه کیږي چي ډیر خلک دکابل ښار ته ځي", "ps") == "دا څنګه کېږي چې ډېر خلک د کابل ښار ته ځي"
    assert clean("پدې هیواد کي زما ژوند ندی بدل", "ps") == "په دې هېواد کې زما ژوند نه دی بدل"
    # Three different words, and words that only look joined.
    assert clean("دی دي دې یو سړی یوه نجلۍ دلته دننه", "ps") == "دی دي دې یو سړی یوه نجلۍ دلته دننه"
    assert clean("هیواد", "fa") == "هیواد"  # other languages are left alone


def test_no_spelling_leads_to_another():
    table = spellings()
    assert len(table) > 40_000
    assert not [w for w, right in table.items() if any(q in table for q in right.split())]


def test_other_languages():
    assert clean("می‌رود، كتاب", "fa") == "می رود کتاب"
    assert clean("إلى المدرسةِ؟", "ar") == "إلى المدرسة"
    assert clean("Don’t STOP, now!", "en") == "don't stop now"


def test_reject():
    assert reject_reason("په ۲۰۲۴ کال کې", "ps") == "digits"
    assert reject_reason("د GBP ارزښت", "ps") == "latin"
    assert reject_reason("...", "ps") == "empty"
    assert reject_reason("<noise>", "ps") == "empty"
    assert reject_reason("ښه راغلاست", "ps") is None


def test_score_ignores_yeh_choice_but_not_words():
    assert score_form("يو سړی", "ps") == score_form("یو سړي", "ps")
    r = error_rates(["زه کور ته ځم"], ["زه کور ځم"], "ps")
    assert r["wer"] == 25.0
    assert error_rates(["زه کور ته ځم"], ["زه کور ته ځم."], "ps")["wer"] == 0


def test_pashto_share():
    assert pashto_letter_share("ښه ورځ") == 1.0
    assert pashto_letter_share("سلام بر شما") == 0.0

import numpy as np

from fakes import FakeCtc, say
from ghag.label import disagreement, pseudo


class Second:
    def __init__(self, text):
        self.text = text

    def transcribe(self, clips, langs=None):
        return [self.text] * len(clips)


def test_pseudo_keeps_only_what_both_models_hear():
    x = np.concatenate([say("سلام ښه", 2.5), say("نن ځوان", 2.5)])
    got = list(pseudo(FakeCtc(), Second("سلام ښه."), x, "ps", max_cer=12, min_prob=0.5))
    assert [t for _, _, t in got] == ["سلام ښه"]
    lo, hi, _ = got[0]
    assert lo == 0 and hi < 2.0


def test_disagreement():
    assert disagreement("سلام", "سلام", "ps") == 0
    assert disagreement("سلام", "", "ps") == 100

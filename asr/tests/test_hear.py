import numpy as np
import pytest

from fakes import FakeCtc, say
from ghag.hear import hear, level, pieces, write


def test_a_recording_is_cut_where_it_is_quiet():
    rng = np.random.default_rng(0)
    x = (0.2 * rng.standard_normal(60 * 16000)).astype(np.float32)
    for at in (15, 31, 44):
        x[at * 16000 : at * 16000 + 8000] = 0
    cuts = pieces(x)
    assert cuts[0][0] == 0 and cuts[-1][1] == len(x) and all(a[1] == b[0] for a, b in zip(cuts, cuts[1:]))
    assert [round(b / 16000, 1) for _, b in cuts[:-1]] == [15.3, 31.3, 44.3]
    assert all(b - a <= 20 * 16000 for a, b in cuts)


def test_short_sound_stays_whole():
    assert pieces(np.zeros(16000, np.float32)) == [(0, 16000)] and pieces(np.zeros(0, np.float32)) == [(0, 0)]
    assert write(FakeCtc(), np.zeros(0, np.float32)) == []


def test_every_word_of_a_long_recording_keeps_its_time():
    x = np.concatenate([say("سلام ښه يو ", 1.0), say("نن ځوان ", 1.0)] * 12)
    for batch in (1, 4):
        words = write(FakeCtc(), x, batch=batch)
        assert [w.text for w in words] == ["سلام", "ښه", "يو", "نن", "ځوان"] * 12
        assert all(a.end <= b.start for a, b in zip(words, words[1:]))
        assert abs(words[-5].start - len(x) * 11 / 12 / 16000) < 0.1


def test_clips_of_different_length_in_one_batch():
    got = hear(FakeCtc(), [say("سلام"), np.zeros(32000, np.float32), say("نن ځوان ښه")], [0.0, 5.0, 9.0])
    assert [[w.text for w in g] for g in got] == [["سلام"], [], ["نن", "ځوان", "ښه"]]
    assert got[2][0].start >= 9.0
    assert hear(FakeCtc(confidence=1.0), [say("سلام")], [0.0]) == [[]]  # not sure of anything: noise


def test_speech_recorded_far_too_softly_is_still_heard():
    asked = []

    class Model(FakeCtc):
        def logits(self, clips, langs=None):
            asked.append(clips)
            return super().logits([x / np.abs(x).max() * 0.3 for x in clips])  # the real model evens out the volume

    soft = say("سلام ښه") * 0.004
    assert level(soft) < -58
    assert [w.text for w in hear(Model(), [soft], [0.0])[0]] == ["سلام", "ښه"]
    assert hear(Model(), [np.full(16000, 1e-5, np.float32)], [0.0]) == [[]] and len(asked) == 1


def test_arabic_and_english_are_written_by_the_model_we_began_with(monkeypatch):
    from ghag import words as W

    class Named(FakeCtc):
        def __init__(self):
            super().__init__()
            self.asked = []

        def logits(self, clips, langs=None):
            self.asked.append((len(clips), langs))
            return super().logits(clips)

    told = iter(["en", None, "ar", "en"])
    monkeypatch.setattr(W, "language", lambda *a: next(told))
    ours, first = Named(), Named()
    clips = [say(t) for t in ("سلام", "نن", "ښه", "ځوان نن")]
    got = hear(ours, clips, [0.0, 5.0, 9.0, 12.0], memory={"ps": None}, others=first)
    assert [" ".join(w.text for w in g) for g in got] == ["سلام", "نن", "ښه", "ځوان نن"]
    assert ours.asked == [(4, Named.langs)] and first.asked == [(2, ("en",)), (1, ("ar",))]
    assert got[2][0].start >= 9.0 and got[3][0].start >= 12.0
    hear(ours, clips[:1], [0.0], ("ar",), memory={"ps": None}, others=first)  # only Arabic is asked for: ours is not needed
    assert len(ours.asked) == 1 and first.asked[-1] == (1, ("ar",))


def test_soft_recordings_are_lifted_and_others_left_alone():
    from ghag.audio import lift

    x = np.random.default_rng(0).normal(0, 0.1, 16000).astype(np.float32)
    assert lift(x) is x and (lift(x * 0.02) == x * np.float32(0.02)).all()
    soft = lift(x * 0.001)
    assert np.isclose(np.sqrt(np.mean(soft**2)), 0.0015, rtol=1e-3) and np.isclose(np.corrcoef(soft, x)[0, 1], 1)
    assert np.sqrt(np.mean(lift(x * 1e-5) ** 2)) < 1.1e-4  # near silence stays near silence
    assert not lift(np.zeros(100, np.float32)).any() and len(lift(np.zeros(0, np.float32))) == 0


def test_a_clip_with_two_languages_is_written_part_by_part(monkeypatch):
    from ghag import hear as H

    first_part = say("سلام نن ")
    x = np.concatenate([first_part, say("ښه ځوان")])
    monkeypatch.setattr(H, "turns", lambda heard, *a: [(0, len(first_part) // 320, None), (len(first_part) // 320, len(heard.logp), "en")])
    first = FakeCtc()
    asked = []
    first.logits = lambda clips, langs=None, real=first.logits: asked.append(len(clips[0])) or real(clips)
    got = hear(FakeCtc(), [x], [10.0], memory={"ps": None}, others=first)[0]
    assert " ".join(w.text for w in got) == "سلام نن ښه ځوان"
    assert len(asked) == 1 and asked[0] < 0.7 * len(x)
    assert all(a.end <= b.start + 0.11 for a, b in zip(got, got[1:])) and got[0].start >= 10


def test_a_speaker_the_model_left_out_is_heard_again():
    from ghag.hear import holes

    class Follows(FakeCtc):
        """Writes only the first two seconds of a long clip."""

        def logits(self, clips, langs=None):
            asked.append([len(c) for c in clips])
            return super().logits([np.where(np.arange(len(c)) < 32000, c, 0) if len(c) > 50000 else c for c in clips])

    asked = []
    one, two = say("سلام نن", 0.2), say("ښه ځوان" * 3)
    x = np.concatenate([one, two])
    got = hear(Follows(), [x], [5.0])[0]
    assert "".join(w.text for w in got).endswith("ځوان") and len(asked) == 2 and got[-1].end > 5 + 0.9 * len(x) / 16000
    assert [w.start for w in got] == sorted(w.start for w in got)
    assert holes(np.concatenate([one, np.zeros(48000, np.float32)]), hear(FakeCtc(), [one], [0.0])[0]) == []  # a pause is no hole


@pytest.mark.parametrize("odd, dari, wins", [(9.0, 8.5, True), (9.0, 11.0, False), (6.5, 5.0, False)])
def test_dari_in_the_guise_of_pashto_is_written_by_the_model_we_began_with(monkeypatch, odd, dari, wins):
    from ghag import hear as H

    monkeypatch.setattr(H, "turns", lambda heard, memory, langs: [(0, len(heard.logp), langs[0])])
    monkeypatch.setattr(H, "speakers", lambda model, clips, *a: [[(0, len(x))] for x in clips])
    monkeypatch.setattr(H, "recall", lambda model, heard, words, *a: words)
    monkeypatch.setattr(H, "oddness", lambda words, memory: memory)
    asked = []
    monkeypatch.setattr(H, "as_dari", lambda first, clips, at, memory: asked.append(at) or [hear(FakeCtc(), [say("نن ښه سلام")], at)[0]])
    first, x = FakeCtc(), say("سلام ښه نن هو")
    got = hear(FakeCtc(), [x], [3.0], memory={"ps": odd, "fa": dari}, others=first)[0]
    assert " ".join(w.text for w in got) == ("نن ښه سلام" if wins else "سلام ښه نن هو") and got[0].start >= 3
    assert asked == ([[3.0]] if odd > H.ODD else [])  # usual Pashto costs nothing more

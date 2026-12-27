import numpy as np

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

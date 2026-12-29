import json

import numpy as np
import soundfile as sf

from ghag import align, models


def test_same_file_name_in_two_languages_stays_two_clips(tmp_path, monkeypatch):
    rows = []
    for lang, level in (("ps", 0.1), ("en", 0.4)):
        path = tmp_path / lang / "train_00001.wav"
        path.parent.mkdir()
        sf.write(path, np.full(20 * 16000, level, dtype="float32"), 16000)
        rows.append(dict(audio=str(path), duration=20.0, text=f"{lang} text", raw="", lang=lang, source="fleurs"))
    (tmp_path / "in.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
    monkeypatch.setattr(models, "CtcModel", lambda *a: None)
    monkeypatch.setattr(align, "align", lambda m, x, text: [align.Word(w, i * 10.0, i * 10.0 + 9, 0.9) for i, w in enumerate(text.split())])
    align.main(["--model", "m", "--manifest", str(tmp_path / "in.jsonl"), "--out", str(tmp_path / "out.jsonl"), "--clips", str(tmp_path / "cut")])
    got = [json.loads(l) for l in (tmp_path / "out.jsonl").read_text().splitlines()]
    assert len(got) == len({r["audio"] for r in got}) == 4
    for r in got:
        x, _ = sf.read(r["audio"])
        assert abs(x.mean() - (0.1 if r["lang"] == "ps" else 0.4)) < 0.01
        assert abs(len(x) / 16000 - r["duration"]) < 0.01


def test_a_word_that_never_ends_does_not_end_the_cutting():
    """Under music the model may stretch one word over half a minute."""
    at = [(0, 1), (1, 40), (40, 41), (41.5, 42), (44, 45)]
    words = [align.Word(str(i), a, b, 0.9) for i, (a, b) in enumerate(at)]
    assert align.cut_points(words, 2, 15) == [(0, 1), (2, 5)]
    assert align.cut_points(words[1:2], 2, 15) == []
    assert align.cut_points(words[2:], 2, 4) == [(0, 2), (2, 3)]


def test_a_long_answer_is_aligned_piece_by_piece():
    from fakes import FakeCtc, Tokenizer, say

    asked, model = [], FakeCtc()
    model.logits = lambda clips, langs=None, real=model.logits: asked.append(len(clips[0]) / 16000) or real(clips)
    model.processor.tokenizer = Tokenizer()
    parts = [say("سلام", 9.0), say("نن", 9.0)] * 5
    x = np.concatenate(parts)
    words = align.align(model, x, " ".join(["سلام", "نن"] * 5))
    begins = np.cumsum([0, *map(len, parts)])[:-1] / 16000
    assert len(asked) > 2 and max(asked) <= 30 and [w.text for w in words] == ["سلام", "نن"] * 5
    assert max(abs(w.start - b) for w, b in zip(words, begins)) < 0.1


def test_long_talks_are_kept_for_training_only(tmp_path):
    from ghag.data import Writer

    w = Writer(tmp_path)
    for split in ("train", "test"):
        w.add("a.mp3", 200.0, "سلام " * 100, "ps", "spontaneous", split, None, "CC0-1.0")
    assert [r["split"] for r in w.rows] == ["train"]

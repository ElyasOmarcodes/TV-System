from collections import Counter

import numpy as np
import soundfile as sf

from ghag.train import BatchDataset, TrainConfig, dev_score, fits, pick_dev


def rows(lang, source, n):
    return [{"lang": lang, "source": source, "duration": 1.0, "audio": f"{source}{i}"} for i in range(n)]


def test_every_source_has_a_say_in_the_dev_set():
    got = pick_dev(rows("ps", "cv", 5000) + rows("ps", "fleurs", 300) + rows("ps", "tv", 10) + rows("en", "fleurs", 300), 100)
    assert Counter((r["lang"], r["source"]) for r in got) == {
        ("ps", "cv"): 45, ("ps", "fleurs"): 45, ("ps", "tv"): 10, ("en", "fleurs"): 100}


def test_one_source_cannot_improve_at_the_cost_of_another():
    before = {"ps/cv": {"wer": 45.0}, "ps/fleurs": {"wer": 41.0}, "en/fleurs": {"wer": 20.0}}
    after = {"ps/cv": {"wer": 44.0}, "ps/fleurs": {"wer": 51.0}, "en/fleurs": {"wer": 10.0}}
    assert dev_score(before) == 43.0
    assert dev_score(after) > dev_score(before)
    assert dev_score({"fa/fleurs": {"wer": 30.0}}) == 30.0


def test_a_clip_longer_than_stated_cannot_blow_up_the_batch(tmp_path, capsys):
    rows = []
    for i, real in enumerate([3, 3, 12, 3]):
        path = tmp_path / f"{i}.wav"
        sf.write(path, np.zeros(real * 16000, dtype="float32"), 16000)
        rows.append({"audio": str(path), "duration": 3.0, "text": str(i)})
    seen = {}

    def processor(audio, text, **kw):
        seen.update(audio=audio, text=text)
        return {}

    BatchDataset([rows], TrainConfig(batch_seconds=12, augment=False), processor, 0)[0]
    assert seen["text"] == ["0", "1", "3"]
    assert "2.wav: 12.0 s, manifest says 3.0" in capsys.readouterr().out


def test_an_honest_batch_stays_whole():
    assert fits([np.zeros(16000 * 3)] * 4, 12) == [0, 1, 2, 3]
    assert fits([np.zeros(16000 * 30)], 12) == [0]


def test_other_languages_keep_their_share_next_to_much_pashto():
    import random

    from ghag.train import balance

    hours = {"ps": 460, "fa": 40, "ar": 31, "en": 5.5}
    rows = [dict(lang=l, duration=360.0) for l, h in hours.items() for _ in range(int(h * 10))]
    out = balance(rows, TrainConfig().lang_share, random.Random(0))
    share = {l: sum(r["lang"] == l for r in out) / len(out) for l in hours}
    assert share["fa"] > 0.13 and share["ar"] > 0.12 and share["en"] > 0.05 and 0.6 < share["ps"] < 0.7

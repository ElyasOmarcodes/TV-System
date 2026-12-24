from collections import Counter

from ghag.train import dev_score, pick_dev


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

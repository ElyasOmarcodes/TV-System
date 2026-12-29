import json
from types import SimpleNamespace

import numpy as np
import pytest

from fakes import FakeCtc, say
from ghag import radio as R


def row(text, second=None, lang="ps", cer=0.0, start=0, long=4, **k):
    return dict(start=start * 16000, end=(start + long) * 16000, lang=lang, prob=0.9, text=text, second=second or text, cer=cer, **k)


def test_every_station_is_heard_before_any_is_heard_twice():
    files = [f"air/{s}/{k:03d}.ogg" for s, n in (("a", 5), ("b", 2), ("c", 1)) for k in range(n)]
    order = [f.split("/")[1] for f in R.in_turn(files)]
    assert order[:3] == ["a", "b", "c"] and order[3:5] == ["a", "b"] and sorted(R.in_turn(files)) == sorted(files)
    assert R.in_turn([]) == []


def test_silent_recordings_are_left_out_and_some_are_held_for_the_test():
    names = {f"air/a/{k}.ogg": 2_400_000 for k in range(400)} | {"air/a/silent.ogg": 130_000, "heard/a/1.jsonl": 9_000_000, ".gitattributes": 1}
    got = R.recordings(names)
    assert len(got) == 400 and 8 < sum(map(R.held, got)) < 35
    assert R.heard_name("air/a/1228-1-004.ogg") == "heard/a/1228-1-004.jsonl"


def test_only_what_both_models_wrote_is_chosen():
    kept, why = R.choose([row("سلام ښه نن"), row("سلام تاسو څنګه یاست", cer=30.0), row("سلام ښه", cer=0.0), row("سلام خوب است", lang="fa", cer=17.0)])
    assert [r["text"] for r in kept] == ["سلام ښه نن"]
    assert why == {"two texts": 2, "few words": 1}


def test_an_advertisement_is_taken_only_twice_even_when_it_is_written_a_little_differently():
    ad = "زموږ د پلورنځي څخه نن خپل نوی موټر په ارزانه بیه واخلئ او خوشحاله شئ"
    rows = [row(ad)] * 3 + [row(ad.replace("نوی", "نوي"))] + [row("نن په کابل کې هوا سړه ده او باران اوري")]
    kept, why = R.choose(rows)
    assert len(kept) == 3 and why["heard before"] == 2


def test_no_station_and_no_language_takes_over():
    rows = [row("الف", start=k, long=3600, station="a") for k in range(9)] + [row("ب", long=3600, station="b"), row("ج", lang="fa", long=3600, station="b")] * 4
    kept = R.fair(rows, 6, {"fa": 0.2})
    assert sum(r["station"] == "a" for r in kept) == 6
    assert sum(r["lang"] == "fa" for r in kept) == 1  # a fifth of nine hours of Pashto


class Second:
    def __init__(self, text):
        self.text, self.asked = text, []

    def transcribe(self, clips, langs=None):
        self.asked += langs
        return [self.text] * len(clips)


@pytest.fixture()
def pashto(monkeypatch):
    """The words of the stand-in model are no real language."""
    import ghag.hear as H

    monkeypatch.setattr(H, "turns", lambda heard, memory, langs: [(0, len(heard.logp), "ps")])
    monkeypatch.setattr(H, "remember", lambda heard, memory, lang: ("سلام ښه نن", heard.logp))


def test_speech_is_written_down_by_two_models_and_silence_is_not(pashto):
    pytest.importorskip("torch")
    x = np.concatenate([say("سلام ښه نن", 4.0), np.zeros(16000 * 30, np.float32)])
    other = Second("سلام ښه، نن.")
    got = R.write_down(FakeCtc(), dict(ps=other), x, {})
    assert len(got) == 1 and other.asked == ["ps"]
    r = got[0]
    assert r["text"] == "سلام ښه نن" and r["cer"] == 0 and r["second"] == "سلام ښه، نن." and r["start"] == 0 and "said" not in r
    json.dumps(r)
    assert R.write_down(FakeCtc(), {}, x, {}) == []  # nobody to ask


def test_dari_that_ours_took_for_pashto_is_written_by_the_model_it_began_as(monkeypatch):
    pytest.importorskip("torch")
    from ghag.words import memories

    import ghag.hear as H

    asked = []

    def as_dari(first, clips, offsets, memory):
        asked.append(len(clips))
        return [[SimpleNamespace(text=w) for w in "این سیاست در کوبا هم مطرح است".split()] for _ in clips]

    monkeypatch.setattr(H, "as_dari", as_dari)
    pashto = row("که د دوی مقالې یې که د دوی شعرونه یې او نن هم ما دا ویل")
    guise = row("عین سیاست وینزویلا د کوبا هم مطرح است د نوټر هم د اضافه کنم کې وزیر خارجه فعلي ترمپ")
    fa = row("آخرت برای تو از اول بهتر است", lang="fa")
    R.dari(None, rows := [pashto, guise, fa, row("this is radio free europe", lang="en")], np.zeros(16000 * 5), memories())
    assert asked == [2] and [r["lang"] for r in rows] == ["ps", "fa", "fa", "en"]
    assert guise["text"] == fa["text"] == "این سیاست در کوبا هم مطرح است" and pashto["text"].startswith("که د دوی")


class Shop:
    """The store on Hugging Face."""

    def __init__(self, folder, files):
        self.folder, self.files = folder, files

    def names(self):
        return {k: max(len(v), R.SMALLEST) if k.startswith("air/") else len(v) for k, v in self.files.items()}

    def get(self, name):
        path = self.folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(self.files[name])
        return path

    def put(self, folder):
        for p in folder.rglob("*.jsonl"):
            self.files["heard/" + str(p.relative_to(folder))] = p.read_bytes()


def test_from_recordings_to_packs(pashto, tmp_path, monkeypatch, capsys):
    pytest.importorskip("torch")
    from ghag.audio import read_audio
    from ghag.packs import flac

    monkeypatch.setattr(R, "held", lambda name: name.endswith("9.ogg"))
    monkeypatch.setattr(R.time, "sleep", lambda s: None)
    sound = flac((np.concatenate([say("سلام ښه نن", 4.0), np.zeros(80000, np.float32)]) * 32767).astype(np.int16))
    shop = Shop(tmp_path / "store", {f"air/s{k % 2}/{k}.ogg": sound for k in (1, 2, 9)} | {"air/s1/5.ogg": b"broken"})
    second = dict(ps=Second("سلام ښه نن"))
    for part in ((1, 2), (2, 2)):
        R.hear_all(shop, FakeCtc(), second, {}, tmp_path, part)
    assert sorted(k for k in shop.files if k.startswith("heard/")) == ["heard/s0/2.jsonl", "heard/s1/1.jsonl", "heard/s1/9.jsonl"]
    assert "WARNING: air/s1/5.ogg" in capsys.readouterr().out
    assert not list((tmp_path / "store").rglob("*.ogg"))
    assert R.hear_all(shop, FakeCtc(), second, {}, tmp_path / "again") == 0  # only the broken one is left
    shop.files["drafts/s0/2.jsonl"] = shop.files.pop("heard/s0/2.jsonl")
    assert R.hear_all(shop, FakeCtc(), second, {}, tmp_path / "third") == 0  # a draft is not written again
    shop.files["heard/s0/2.jsonl"] = shop.files.pop("drafts/s0/2.jsonl")

    got = R.pack_all(shop, tmp_path, tmp_path / "packs")
    rows = [json.loads(l) for p in sorted((tmp_path / "packs").glob("radio-*.jsonl")) for l in p.read_text(encoding="utf-8").splitlines()]
    assert got["clips"] == 2 and len(rows) == 2 and {r["source"] for r in rows} == {"radio"}  # not the held one
    assert rows[0]["text"] == "سلام ښه نن" and abs(len(read_audio(rows[0]["audio"])) / 16000 - rows[0]["duration"]) < 0.01


def test_another_try_when_two_cards_send_at_once(monkeypatch, tmp_path):
    monkeypatch.setattr(R.time, "sleep", lambda s: None)
    tried = []

    def put(folder):
        tried.append(folder)
        if len(tried) < 3:
            raise OSError("412")

    R.send(SimpleNamespace(put=put), tmp_path)
    assert len(tried) == 3

import json
import time

import numpy as np
import pytest

from ghag import SAMPLE_RATE, classroom
from ghag.align import Word, follow
from ghag.classroom import OWNER, Book, Refused, Room, cut, flac, for_test, noise, told, wrong_with

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from ghag.door import door  # noqa: E402

TOKEN = "hf_owner"


def voice(seconds, seed=0):
    return (np.random.default_rng(seed).normal(0, 0.1, int(seconds * SAMPLE_RATE))).astype(np.float32)


def words_of(text, start=0.0, each=0.5):
    return [Word(w, start + i * each, start + i * each + 0.4, 0.9) for i, w in enumerate(text.split())]


def heard(x, langs, tick):
    tick(1.0)
    return words_of("سلام دا زموږ ښوونځی دی") + words_of("موږ دلته پښتو لیکو", 6.0)


@pytest.fixture
def room(tmp_path):
    data = tmp_path / "data"
    data.mkdir()
    (data / "class.json").write_text("{}")
    return Room(data, heard, "Elyas", lambda t: t == TOKEN, tmp=tmp_path / "tmp", host="elyas-sammaa-class.hf.space")


@pytest.fixture
def web(room):
    return TestClient(door(fastapi.FastAPI(), room))


def ask(web, who, method, path, **k):
    return web.request(method, path, headers={"x-key": who}, **k)


def person(web, name="احمد"):
    got = ask(web, TOKEN, "POST", "/people", json=dict(name=name)).json()
    return got["id"], got["invite"].split(".")[1]


def send(web, who, x, name="خبرې.flac", part=1000):
    data = flac(x)
    key = ask(web, who, "POST", "/sound", json=dict(name=name, size=len(data), **{"from": "mic"})).json()["id"]
    part = max(part, len(data) // 5)
    for a in range(0, len(data), part):
        ask(web, who, "PUT", f"/sound/{key}?at={a}", content=data[a : a + part])
    for _ in range(200):
        if (got := ask(web, who, "GET", f"/sound/{key}").json())["state"] in ("done", "failed"):
            return got
        time.sleep(0.02)
    raise AssertionError(got)


def test_from_a_voice_to_a_training(web, room, tmp_path):
    """The whole way: invited, recorded, corrected, accepted, ordered, learnt."""
    who, code = person(web)
    assert ask(web, code, "GET", "/me").json()["name"] == "احمد"
    assert send(web, code, voice(9))["clips"] == 2
    todo = ask(web, code, "GET", "/clips").json()["clips"]
    assert [c["draft"] for c in todo] == ["سلام دا زموږ ښوونځی دی", "موږ دلته پښتو لیکو"] and todo[0]["lang"] == "ps"
    assert ask(web, code, "GET", f"/clip/{todo[0]['id']}/sound").content[:4] == b"fLaC"
    done = ask(web, code, "POST", f"/clip/{todo[0]['id']}", json=dict(text="سلام، دا زموږ ښوونځي دي", lang="ps")).json()
    assert done["state"] == "waiting" and done["change"] == 0  # ی and ي are one letter to the score
    ask(web, code, "POST", f"/clip/{todo[1]['id']}", json=dict(text="موږ هلته پښتو لیکو", lang="ps"))

    people = ask(web, TOKEN, "GET", "/people").json()["people"]
    assert [(p["name"], p["waiting"]["clips"]) for p in people] == [("احمد", 2)]
    assert people[0]["waiting"]["same"] == 1 and people[0]["waiting"]["langs"].keys() == {"ps"}
    ask(web, TOKEN, "POST", "/judge", json=dict(ids=[todo[0]["id"]], yes=False, note="متن نیمګړی دی"))
    assert ask(web, TOKEN, "POST", "/judge", json=dict(who=who, yes=True)).json()["clips"] == 1
    assert ask(web, code, "GET", "/clips?state=no").json()["clips"][0]["note"] == "متن نیمګړی دی"

    plan = ask(web, TOKEN, "GET", "/training").json()
    assert plan["fresh"]["clips"] == 1 and plan["people"][0]["name"] == "احمد" and plan["orders"] == [] and plan["busy"] is None
    order = ask(web, TOKEN, "POST", "/training", json=dict(who=[who])).json()
    assert order["state"] == "ready" and order["fresh"] == 1
    assert ask(web, TOKEN, "POST", "/training", json={}).status_code == 409  # one at a time
    kept = json.loads((tmp_path / f"data/orders/{order['id']}.json").read_text())
    assert kept["clips"] == [todo[1]["id"]]

    done = tmp_path / f"data/trained/{order['id']}.json"
    done.parent.mkdir()
    done.write_text(json.dumps(dict(started=time.time())))
    assert ask(web, TOKEN, "GET", "/training").json()["orders"][0]["state"] == "training"
    done.write_text(json.dumps(dict(started=1, ended=2, better=True)))
    now = ask(web, TOKEN, "GET", "/training").json()
    assert now["orders"][0]["state"] == "done" and now["fresh"]["clips"] == 0 and now["learnt"] > 0
    # What was learnt once is in the next order too, or it would be unlearnt.
    ask(web, TOKEN, "POST", f"/clip/{todo[0]['id']}", json=dict(text="سلام دا زموږ ښوونځی دی", lang="ps"))
    order = ask(web, TOKEN, "POST", "/training", json={}).json()
    assert len(json.loads((tmp_path / f"data/orders/{order['id']}.json").read_text())["clips"]) == 2


def test_nobody_sees_or_does_what_is_not_his(web):
    (a, code_a), (b, code_b) = person(web), person(web, "زرغونه")
    send(web, code_a, voice(9))
    clip = ask(web, code_a, "GET", "/clips").json()["clips"][0]["id"]
    assert ask(web, code_b, "GET", "/clips").json()["of"] == 0 and ask(web, code_b, "GET", f"/clips?who={a}").json()["of"] == 0
    for how, path in (("GET", f"/clip/{clip}/sound"), ("POST", f"/clip/{clip}"), ("DELETE", f"/clip/{clip}")):
        assert ask(web, code_b, how, path, json={} if how == "POST" else None).status_code == 404
    for how, path in (("GET", "/people"), ("POST", "/people"), ("POST", "/judge"), ("GET", "/training"), ("POST", "/training"), ("DELETE", "/training"),
                      ("POST", f"/people/{a}"), ("DELETE", f"/people/{a}")):
        assert ask(web, code_a, how, path, json={} if how == "POST" else None).status_code == 403
    for key in ("", "hf_other", "AAAAA-AAAAA"):
        assert ask(web, key, "GET", "/me").status_code == 401
    assert ask(web, TOKEN, "POST", f"/people/{a}", json=dict(on=False)).json()["on"] is False
    assert ask(web, code_a, "GET", "/me").status_code == 403
    new = ask(web, TOKEN, "POST", f"/people/{b}", json=dict(new_code=True)).json()["invite"].split(".")[1]
    assert ask(web, code_b, "GET", "/me").status_code == 401 and ask(web, new.lower(), "GET", "/me").status_code == 200


def test_everything_is_there_after_a_new_start(web, room, tmp_path):
    who, code = person(web)
    send(web, code, voice(9))
    again = Book(tmp_path / "data")
    again.open()
    assert again.people == room.book.people and again.clips == room.book.clips and len(again.clips) == 2
    clip = next(iter(again.clips))
    ask(web, code, "DELETE", f"/clip/{clip}")
    assert ask(web, code, "GET", "/clips").json()["of"] == 1 and not list((tmp_path / "data").rglob(f"{clip}.flac"))
    assert ask(web, TOKEN, "DELETE", f"/people/{who}").json()["clips"] == 2
    assert not list((tmp_path / "data").rglob("*.flac")) and ask(web, code, "GET", "/me").status_code == 401


def test_without_the_bucket_nothing_is_taken(tmp_path):
    (tmp_path / "data").mkdir()
    room = Room(tmp_path / "data", heard, "Elyas", lambda t: True, tmp=tmp_path / "tmp")
    with pytest.raises(Refused) as e:
        room.enter(TOKEN)
    assert e.value.status == 503
    # A book that cannot be read is not written over.
    for name, text in (("class.json", "{}"), ("people.json", "{broken")):
        (tmp_path / "data" / name).write_text(text)
    with pytest.raises(Refused):
        room.enter(TOKEN)
    assert (tmp_path / "data/people.json").read_text() == "{broken"


def test_the_same_sound_is_not_worked_on_twice(web):
    _, code = person(web)
    assert send(web, code, voice(9))["clips"] == 2
    assert "مخکې" in send(web, code, voice(9))["error"]


def test_a_part_that_was_sent_twice_does_no_harm(web, room):
    _, code = person(web)
    data = flac(voice(9))
    key = ask(web, code, "POST", "/sound", json=dict(name="a", size=len(data))).json()["id"]
    assert ask(web, code, "PUT", f"/sound/{key}?at=0", content=data[:1000]).json()["got"] == 1000
    assert ask(web, code, "PUT", f"/sound/{key}?at=0", content=data[:1000]).json()["got"] == 1000
    assert ask(web, code, "PUT", f"/sound/{key}?at=5000", content=data[:1000]).json()["got"] == 1000
    assert ask(web, code, "PUT", f"/sound/{key}?at=1000", content=data[1000:] + b"more").status_code == 400
    assert ask(web, code, "POST", "/sound", json=dict(name="a", size=10**9)).status_code == 413


def test_a_file_without_speech_or_sound_says_so(web, room):
    _, code = person(web)
    room.desk.write = lambda x, langs, tick: []
    assert "خبرې ونه موندلې" in send(web, code, voice(9))["error"]
    data = b"this is not a sound at all" * 50
    key = ask(web, code, "POST", "/sound", json=dict(name="a.txt", size=len(data))).json()["id"]
    ask(web, code, "PUT", f"/sound/{key}?at=0", content=data)
    for _ in range(200):
        if (got := ask(web, code, "GET", f"/sound/{key}").json())["state"] == "failed":
            break
        time.sleep(0.02)
    assert "ونه لوستل شو" in got["error"]


def test_texts_nobody_can_learn_from():
    assert "شل" in wrong_with("په ۲۰ بجو", "ps", 2)
    assert "انګلیسي" in wrong_with("دا online دی", "ps", 2)
    assert wrong_with("   ", "ps", 2) and wrong_with("هو", "ps", 10) and wrong_with("هو " * 100, "ps", 2)
    assert wrong_with("سلام، څنګه یاست؟", "ps", 2) is None and wrong_with("Hello, how are you?", "en", 2) is None


def test_clips_end_where_somebody_draws_breath():
    words = words_of("یو دوه درې څلور پنځه شپږ") + words_of("اووه اته", 4.0) + words_of("نهه " * 60, 20.0)
    found = cut(words, 60.0)
    assert all(b - a <= 14 for a, b, _ in found) and " ".join(t for *_, t in found).split() == [w.text for w in words]
    assert all(x[1] <= y[0] + 1e-6 for x, y in zip(found, found[1:]))
    assert found[0][2] == "یو دوه درې څلور پنځه شپږ اووه اته"  # two words alone go with those before


def test_a_quiet_room_and_a_noisy_street():
    t = np.arange(SAMPLE_RATE * 4) / SAMPLE_RATE
    speech = 0.2 * np.sin(2 * np.pi * 200 * t) * (np.sin(2 * np.pi * t) > 0)
    rng = np.random.default_rng(0)
    assert noise(speech + rng.normal(0, 0.0005, len(t))) > 30 > 15 > noise(speech + rng.normal(0, 0.1, len(t)))


def test_radio_gives_what_two_models_wrote_differently(tmp_path, room):
    import soundfile as sf

    air = tmp_path / "radio"
    for f in ("air/bbc", "heard/bbc"):
        (air / f).mkdir(parents=True)
    sf.write(air / "air/bbc/a.ogg", voice(60), SAMPLE_RATE, format="OGG", subtype="OPUS")
    rows = [dict(start=s * SAMPLE_RATE, end=(s + 6) * SAMPLE_RATE, lang="ps", prob=0.8, cer=c, text=f"متن {s}", second="") for s, c in ((0, 2.0), (10, 20.0), (20, 30.0), (30, 80.0))]
    (air / "heard/bbc/a.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
    room.radio = classroom.Radio(air)
    room.enter(TOKEN)
    assert room.more_radio(OWNER, 10, "ps")["clips"] == 2
    got = room.clips(OWNER, None, ("open",), 0, 10)["clips"]
    assert {c["draft"] for c in got} == {"متن 10", "متن 20"} and got[0]["title"] == "bbc" and 5.9 < got[0]["seconds"] < 6.1
    room.leave(OWNER, got[0]["id"])
    with pytest.raises(Refused):  # neither the corrected one nor the one left out comes again
        room.more_radio(OWNER, 10, "ps")


def test_a_cancelled_order_gives_its_clips_back(web, room):
    _, code = person(web)
    send(web, code, voice(9))
    for c in ask(web, code, "GET", "/clips").json()["clips"]:
        ask(web, TOKEN, "POST", f"/clip/{c['id']}", json=dict(text=c["draft"], lang="ps"))
    assert ask(web, TOKEN, "POST", "/training", json={}).json()["fresh"] == 2
    assert ask(web, TOKEN, "DELETE", "/training").json()["clips"] == 2
    assert ask(web, TOKEN, "GET", "/training").json()["fresh"]["clips"] == 2 and not list(room.book.folder.glob("orders/*"))


def test_who_trains_now(tmp_path, room):
    (tmp_path / "logs").mkdir()
    room.runs = tmp_path
    (tmp_path / "logs/training.json").write_text(json.dumps(dict(machine="gpu", at=time.time())))
    assert room.machine() == dict(machine="gpu")
    (tmp_path / "logs/training.json").write_text(json.dumps(dict(machine="gpu", at=0)))
    assert room.machine() is None


def test_one_in_twenty_is_for_the_tests():
    many = [for_test(dict(kind="mic", id=f"{i:010x}")) for i in range(2000)]
    assert 60 < sum(many) < 140


def test_what_the_owner_is_told():
    clips = [dict(seconds=1800, lang="ps", kind="mic", db=40, change=0.0), dict(seconds=1800, lang="fa", kind="radio", db=9, change=20.0)]
    assert told(clips) == dict(clips=2, hours=1.0, langs=dict(fa=0.5, ps=0.5), kinds=dict(mic=0.5, radio=0.5), clean=1, noisy=1, same=1, change=10.0)


def after(web, who, x, **more):
    """Sends a sound with something said about it, and waits."""
    data = flac(x)
    got = ask(web, who, "POST", "/sound", json=dict(name="غږ", size=len(data)) | more)
    if got.status_code != 200:
        return got.json()
    key = got.json()["id"]
    ask(web, who, "PUT", f"/sound/{key}?at=0", content=data)
    for _ in range(200):
        if (got := ask(web, who, "GET", f"/sound/{key}").json())["state"] in ("done", "failed"):
            return got
        time.sleep(0.02)
    raise AssertionError(got)


def test_sentences_that_are_read_aloud(web, room):
    who, code = person(web)
    said = ask(web, TOKEN, "POST", "/lines", json=dict(text="سلام دا زموږ ښوونځی دی. موږ دلته پښتو لیکو؟\nپه ۲۰ بجو راځه\nسلام دا زموږ ښوونځی دی", lang="ps")).json()
    assert said == dict(added=2, had=0, bad=1)
    assert ask(web, TOKEN, "POST", "/lines", json=dict(text="سلام، دا زموږ ښوونځی دی", lang="ps")).json()["had"] == 1
    assert ask(web, code, "POST", "/lines", json=dict(text="سلام دا", lang="ps")).status_code == 403
    todo = ask(web, code, "GET", "/lines").json()
    assert todo["of"] == 2 and ask(web, code, "GET", "/me").json()["lines"] == 2
    line = next(l for l in todo["lines"] if "ښوونځی" in l["text"])
    room.desk.write = lambda x, langs, tick: words_of("سلام دا زموږ ښونځي دی")
    got = after(web, code, voice(4), read=line["text"], line=line["id"], langs=["ps"])
    assert got["state"] == "done" and got["heard"] == "سلام دا زموږ ښونځي دی"
    clip = ask(web, code, "GET", "/clips?state=waiting").json()["clips"][0]
    assert clip["text"] == line["text"] and clip["kind"] == "read" and 0 < clip["change"] < 30
    assert ask(web, code, "GET", "/lines").json()["of"] == 1  # not the same one again
    assert [l["read"] for l in ask(web, TOKEN, "GET", "/lines?every=true").json()["lines"] if l["id"] == line["id"]] == [1]
    room.desk.write = lambda x, langs, tick: words_of("نن هوا ډېره ښه ده او لمر دی")
    assert "بله خبره" in after(web, code, voice(4, 1), read=line["text"], line=line["id"], langs=["ps"])["error"]
    assert "عددونه" in after(web, code, voice(4, 2), read="په ۲۰ بجو", langs=["ps"])["error"]
    assert ask(web, TOKEN, "DELETE", "/lines", json=dict(ids=[line["id"]])).json()["lines"] == 1
    # Every reading of one sentence is either learnt or in the tests, never both.
    kept = [dict(kind="read", id=str(i), line="abc") for i in range(50)]
    assert len({for_test(c) for c in kept}) == 1


def test_a_text_that_belongs_to_the_whole_sound(web, room):
    _, code = person(web)
    whole = "سلام دا زموږ نوی ښوونځی دی موږ دلته هره ورځ پښتو لیکو"
    assert after(web, code, voice(9), text=whole, langs=["ps"])["clips"] == 2
    got = ask(web, code, "GET", "/clips").json()["clips"]
    assert [c["text"] for c in got] == ["سلام دا زموږ نوی ښوونځی دی", "موږ دلته هره ورځ پښتو لیکو"] and got[0]["draft"] == "سلام دا زموږ ښوونځی دی"
    # Of another text nothing is taken.
    after(web, code, voice(9, 5), text="د کابل هوا نن ډېره توده وه او خلک بهر ول " * 3, langs=["ps"])
    assert all("text" not in c for c in ask(web, code, "GET", "/clips").json()["clips"][2:])
    assert classroom.shared_out("الف ب ج", [], "fa") == [] and classroom.shared_out("", ["یو دوه"], "ps") == [""]


def test_trying_keeps_nothing(web, room):
    _, code = person(web)
    got = after(web, code, voice(4), **{"try": True})
    assert got["state"] == "done" and got["words"][0] == ["سلام", 0.0, 0.4, 0.9] and got["clips"] == 0
    assert not room.book.clips


def test_finding_cutting_and_spelling(web, room):
    _, code = person(web)
    room.desk.write = lambda x, langs, tick: words_of("سلام دا زموږ ښوونځی دی") + [Word("موږ", 6, 6.4, 0.2), *words_of("دلته پښتو لیکو", 6.5)]
    send(web, code, voice(9))
    assert ask(web, code, "GET", "/clips?q=ښوونځي").json()["of"] == 1  # ي and ی are one letter to whoever looks for something
    assert ask(web, TOKEN, "GET", "/clips?q=احمد").json()["of"] == 2 and ask(web, code, "GET", "/clips?lang=en").json()["of"] == 0
    long = ask(web, code, "GET", "/clips?sort=long").json()["clips"]
    assert long[0]["seconds"] >= long[1]["seconds"] and [c.get("doubt") for c in sorted(long, key=lambda c: c["draft"])] == [None, [0]]
    less = ask(web, code, "POST", f"/clip/{long[0]['id']}/cut", json={"from": 0.5, "to": 2.0}).json()
    assert less["seconds"] == 1.5 and ask(web, code, "POST", f"/clip/{long[0]['id']}/cut", json={"from": 1.0, "to": 1.2}).status_code == 400
    words = ask(web, code, "POST", "/spell", json=dict(text="دا ډیر ښه کور دی، غغغزز", lang="ps")).json()["words"]
    assert words == [dict(word="ډیر", better="ډېر"), dict(word="غغغزز")]
    ids = [c["id"] for c in long]
    assert ask(web, code, "POST", "/leave", json=dict(ids=ids)).status_code == 403
    assert ask(web, TOKEN, "POST", "/leave", json=dict(ids=ids)).json()["clips"] == 2 and ask(web, code, "GET", "/clips").json()["of"] == 0


def test_the_owner_sees_what_goes_on_and_decides_the_rules(web, room, tmp_path):
    who, code = person(web)
    assert ask(web, TOKEN, "POST", f"/people/{who}", json=dict(name="احمد شاه", trust=True)).json()["trust"] is True
    send(web, code, voice(9))
    a, b = ask(web, code, "GET", "/clips").json()["clips"]
    done = ask(web, code, "POST", f"/clip/{a['id']}", json=dict(text="سلام دا زموږ پوهنتون دی", lang="ps")).json()
    assert done["state"] == "yes"  # he is believed
    ask(web, TOKEN, "POST", f"/people/{who}", json=dict(trust=False))
    assert ask(web, code, "POST", f"/clip/{b['id']}", json=dict(text=b["draft"], lang="ps")).json()["state"] == "waiting"
    seen = ask(web, TOKEN, "GET", "/overview?tz=270").json()
    assert seen["yes"]["clips"] == seen["waiting"]["clips"] == 1 and seen["active"] == 1 and seen["people"] == 1
    assert seen["days"]["yes"][-1] > 0 and len(seen["days"]["yes"]) == 30 and seen["news"][0]["clips"] == 2 and seen["news"][0]["name"] == "احمد شاه"
    assert seen["hard"] == [dict(word="پوهنتون", lang="ps", n=1, heard="ښوونځی")]
    assert ask(web, code, "GET", "/overview").status_code == ask(web, code, "POST", "/class", json={}).status_code == 403
    now = ask(web, TOKEN, "POST", "/class", json=dict(goal=8, daily=20, notice="  سلام  ټولو ته ", radio=False)).json()
    assert now == dict(goal=8.0, daily=20, notice="سلام ټولو ته", radio=False)
    me = ask(web, code, "GET", "/me").json()
    assert me["notice"] == "سلام ټولو ته" and me["daily"] == 20 and me["days"][-1] > 0 and "overview" in me["can"]
    assert ask(web, TOKEN, "GET", "/training").json()["goal"] == 8.0
    again = Book(tmp_path / "data")
    again.open()
    assert again.rule("daily") == 20 and again.people[who]["name"] == "احمد شاه"


def test_a_piece_keeps_its_number_in_the_file(web, room):
    who, code = person(web)
    about = lambda title, made: dict(kind="file", title=title, lang="ps", draft="سلام", made=made)
    room.book.add(who, [(voice(3, i), about("a.mp3", 1000)) for i in range(4)] + [(voice(3, 9), about("b.mp3", 1000))])
    room.book.add(who, [(voice(3, 20), about("a.mp3", 5000))])  # the same name on another day
    got = ask(web, code, "GET", "/clips?state=open").json()["clips"]
    assert [(c["place"], c["places"]) for c in got] == [(1, 4), (2, 4), (3, 4), (4, 4), (1, 1), (1, 1)]
    assert ask(web, code, "DELETE", f"/clip/{got[0]['id']}").status_code == 200
    assert ask(web, code, "POST", f"/clip/{got[1]['id']}", json=dict(text="سلام دا زموږ ښوونځی دی", lang="ps")).status_code == 200
    assert [c["place"] for c in ask(web, code, "GET", "/clips?state=open").json()["clips"]] == [3, 4, 1, 1]
    assert ask(web, code, "GET", "/clips?state=waiting").json()["clips"][0]["place"] == 2


def test_two_languages_in_one_text(web, room):
    from ghag.text import clean, reject_reason, runs

    said = "هغه وویل: <ar>إنّ الله مع الصابرين</ar>، او بیا <en>thank you</en>!"
    assert [l for l, _ in runs(said, "ps")] == ["ps", "ar", "ps", "en", "ps"]
    assert clean(said, "ps") == "هغه وویل إن الله مع الصابرين او بیا thank you"
    assert reject_reason(said, "ps") is None
    assert reject_reason("هغه وویل thank you", "ps") == "latin"
    assert reject_reason("دا <ar>سورة ٢</ar> ده", "ps") == "digits"
    assert reject_reason("<ar> ، </ar>", "ps") == "empty"
    assert clean("<b>سلام</b> </ar>", "ps") == "سلام"
    who, code = person(web)
    room.book.add(who, [(voice(5), dict(kind="file", title="a.mp3", lang="ps", draft="هغه وویل ان الله مع الصابرین"))])
    key = ask(web, code, "GET", "/clips?state=open").json()["clips"][0]["id"]
    got = ask(web, code, "POST", f"/clip/{key}", json=dict(text=said, lang="ps")).json()
    assert got["text"] == said and got["lang"] == "ps"


def test_others_judge_too(web, room):
    a, one = person(web)
    b, two = person(web, "مریم")
    c, three = person(web, "وحید")
    for who in (a, b):
        room.book.add(who, [(voice(4, i + 9 * (who == b)), dict(kind="file", title="a.mp3", lang="ps", draft=f"دا ښه خبره ده {w}")) for i, w in enumerate(("یو", "دوه", "درې"))])
        code = one if who == a else two
        for k in ask(web, code, "GET", "/clips?state=open").json()["clips"]:
            assert ask(web, code, "POST", f"/clip/{k['id']}", json=dict(text=k["draft"], lang="ps")).status_code == 200
    first = ask(web, one, "GET", "/clips?state=waiting").json()["clips"][0]["id"]
    # Without the right nothing opens.
    assert ask(web, two, "GET", "/review").status_code == 403 and ask(web, two, "POST", "/judge", json=dict(ids=[first], yes=True)).status_code == 403
    assert ask(web, two, "GET", f"/clip/{first}/sound").status_code == 404
    for who in (b, c):
        assert ask(web, TOKEN, "POST", f"/people/{who}", json=dict(judge=True)).json()["judge"]
    me = ask(web, two, "GET", "/me").json()
    assert me["judge"] and me["waiting_for_me"] == 3 and me["role"] == "worker"
    # Never one's own, and never the same as another.
    got = ask(web, two, "GET", "/review?n=2").json()
    assert got["of"] == 3 and {x["who"] for x in got["clips"]} == {a}
    mine = {x["id"] for x in got["clips"]}
    others = {x["id"] for x in ask(web, three, "GET", "/review").json()["clips"]}
    assert len(others) == 4 and not others & mine
    x, y = mine
    assert ask(web, two, "GET", f"/clip/{x}/sound").status_code == 200
    assert ask(web, two, "POST", "/judge", json=dict(ids=[x], yes=True)).json()["clips"] == 1
    own = ask(web, two, "GET", "/clips?state=waiting").json()["clips"][0]["id"]
    assert ask(web, two, "POST", "/judge", json=dict(ids=[own], yes=True)).json()["clips"] == 0
    assert ask(web, two, "POST", "/judge", json=dict(who=a, yes=True)).status_code == 403
    # Mending is a yes; it can be mended again; the work stays that of who sent it.
    for text in ("دا ډېره ښه خبره ده", "دا ډېره ښه خبره ده!"):
        done = ask(web, two, "POST", f"/clip/{y}", json=dict(text=text, lang="ps")).json()
        assert done["state"] == "yes" and done["who"] == a and done["by"] == "مریم" and done["text"] == text
    assert ask(web, two, "DELETE", f"/clip/{y}").status_code == 409
    assert ask(web, three, "POST", f"/clip/{y}", json=dict(text="بل څه لیکم زه", lang="ps")).status_code == 404
    assert ask(web, two, "POST", "/judge", json=dict(ids=[x], yes=False, note="غلط")).json()["clips"] == 1
    row = next(p for p in ask(web, TOKEN, "GET", "/people").json()["people"] if p["id"] == b)
    assert row["judge"] and row["judged"] == 2
    # Sent once more by its owner: nobody has judged it yet.
    again = ask(web, one, "POST", f"/clip/{x}", json=dict(text="دا ښه خبره وه", lang="ps")).json()
    assert again["state"] == "waiting" and "by" not in again
    ask(web, TOKEN, "POST", f"/people/{b}", json=dict(judge=False))
    assert ask(web, two, "GET", "/review").status_code == 403 and ask(web, two, "GET", f"/clip/{y}/sound").status_code == 404


def waiting(web, room, name, n, kind="file", seed=0):
    """Somebody with n pieces that wait for a judge."""
    who, code = person(web, name)
    room.book.add(who, [(voice(2, seed + i), dict(kind=kind, title="a.mp3", lang="ps", draft="دا ښه خبره ده", text="دا ښه خبره ده", change=0,
                                                  state="waiting", sent=100 + i)) for i in range(n)])
    return who, code


def test_two_judges_never_meet(web, room, monkeypatch):
    a, one = waiting(web, room, "احمد", 6)
    (b, two), (c, three) = person(web, "مریم"), person(web, "وحید")
    for who in (b, c):
        ask(web, TOKEN, "POST", f"/people/{who}", json=dict(judge=True))
    judge = lambda key, **q: ask(web, key, "POST", "/judge", json=q).json()
    get = lambda who, n=2: [x["id"] for x in ask(web, who, "GET", f"/review?n={n}").json()["clips"]]
    hers, his = get(two), get(three)
    owners = get(TOKEN, 60)
    assert len({*hers, *his, *owners}) == 6 and len(owners) == 2
    # Everybody sees who is at work, and only what is left for him is counted.
    now = ask(web, TOKEN, "GET", "/queue").json()
    assert now["of"] == 2 and {p["name"]: p["clips"] for p in now["busy"]} == {"مریم": 2, "وحید": 2} and now["people"][0]["waiting"]["clips"] == 2
    assert ask(web, two, "GET", "/me").json()["waiting_for_me"] == 2
    assert {c["id"]: c.get("busy_name") for c in ask(web, TOKEN, "GET", "/clips?state=waiting").json()["clips"]}[hers[0]] == "مریم"
    # What is with somebody else is left alone, by the owner too, one by one or all of a person at once.
    got = judge(TOKEN, ids=[hers[0]], yes=False)
    assert got["clips"] == 0 and got["late"] == [dict(id=hers[0], what="busy", name="مریم")]
    assert ask(web, TOKEN, "POST", f"/clip/{hers[0]}", json=dict(text="بل متن دی دا", lang="ps")).status_code == 409
    got = judge(TOKEN, who=a, yes=True)
    assert got["clips"] == 2 and len(got["late"]) == 4
    assert judge(two, ids=[hers[0]], yes=True, seen={hers[0]: room.book.clips[hers[0]]["sent"]})["clips"] == 1
    # Too late: another has judged it. Only the owner may say otherwise, and only when he knows of it.
    clip = room.book.clips[hers[0]]
    assert judge(three, ids=[hers[0]], yes=False)["late"] == [dict(id=hers[0], what="yes", name="مریم")] and clip["state"] == "yes"
    assert judge(TOKEN, ids=[hers[0]], yes=False, seen={hers[0]: clip["sent"]})["late"][0]["what"] == "yes"
    assert [c["id"] for c in ask(web, TOKEN, "GET", f"/clips?state=yes,no&by={b}").json()["clips"]] == [hers[0]]
    assert judge(TOKEN, ids=[hers[0]], yes=False)["clips"] == 1 and clip["state"] == "no" and clip["by"] == OWNER
    # The text was written anew while she listened: her yes was not to this text.
    clip = room.book.clips[hers[1]]
    ask(web, one, "POST", f"/clip/{hers[1]}", json=dict(text="دا بله خبره ده", lang="ps"))
    assert judge(two, ids=[hers[1]], yes=True, seen={hers[1]: 101})["late"] == [dict(id=hers[1], what="anew", name="احمد")] and clip["state"] == "waiting"
    # He goes home: his are free at once. She falls asleep: hers after a while.
    ask(web, three, "DELETE", "/review")
    assert set(get(two, 60)) == {hers[1], *his} and get(three) == []
    late = time.time() + classroom.HELD + 1
    monkeypatch.setattr(classroom.time, "time", lambda: late)
    assert len(get(three)) == 2


def test_what_somebody_may_is_said_by_the_owner(web, room):
    (a, one), (b, two) = person(web, "احمد"), person(web, "مریم")
    c, three = waiting(web, room, "وحید", 2)
    assert ask(web, TOKEN, "POST", f"/people/{b}", json=dict(judge=True, trust=True, people=True, lines=True, train=True)).json()["rights"] == list(classroom.RIGHTS)
    me = ask(web, two, "GET", "/me").json()
    assert me["rights"] == list(classroom.RIGHTS) and me["role"] == "worker" and me["id"] == b
    for path in ("/people", "/overview", "/training", "/queue", "/lines?every=true"):
        assert ask(web, two, "GET", path).status_code == 200 and ask(web, one, "GET", path).status_code == 403, path
    # She sees the work of all when she asks for it, and her own when she does not.
    assert ask(web, two, "GET", "/clips?state=waiting").json()["of"] == 0 and ask(web, two, "GET", "/clips?state=waiting&who=all").json()["of"] == 2
    assert ask(web, one, "GET", "/clips?state=waiting&who=all").json()["of"] == 0 and ask(web, one, "GET", f"/clips?state=waiting&by={b}").json()["of"] == 0
    # She invites and looks after people, but gives no rights, and does not touch those who have as many.
    new = ask(web, two, "POST", "/people", json=dict(name="زرغونه")).json()
    assert ask(web, two, "POST", f"/people/{new['id']}", json=dict(on=False)).json()["on"] is False
    for q in (dict(judge=True), dict(people=False)):
        assert ask(web, two, "POST", f"/people/{new['id']}", json=q).status_code == 403
    ask(web, TOKEN, "POST", f"/people/{a}", json=dict(people=True))
    assert ask(web, two, "POST", f"/people/{a}", json=dict(on=False)).status_code == 403
    invites = {p["id"]: p.get("invite") for p in ask(web, two, "GET", "/people").json()["people"]}
    assert invites[a] is None and invites[b] is None and invites[c]
    # Only the owner: forgetting people, the rules, taking away the work of others.
    for how, path in (("DELETE", f"/people/{c}"), ("POST", "/class"), ("POST", "/leave")):
        assert ask(web, two, how, path, json={} if how == "POST" else None).status_code == 403
    clip = ask(web, two, "GET", "/review").json()["clips"][0]["id"]
    assert ask(web, two, "DELETE", f"/clip/{clip}").status_code == 409
    assert ask(web, two, "POST", "/judge", json=dict(who=c, yes=True)).json()["clips"] == 2
    assert ask(web, two, "POST", "/training", json={}).json()["fresh"] == 2


def test_every_order_is_a_package(web, room):
    a, one = waiting(web, room, "احمد", 2)
    everybody = lambda path: ask(web, TOKEN, "GET", path).json()
    ask(web, TOKEN, "POST", "/judge", json=dict(who=a, yes=True))
    assert everybody("/clips?state=yes")["packs"] == [dict(id="next", n=1, clips=2)]
    first = ask(web, TOKEN, "POST", "/training", json={}).json()["id"]
    waiting(web, room, "مریم", 3, seed=50)
    ask(web, TOKEN, "POST", "/judge", json=dict(ids=[c["id"] for c in everybody("/clips?state=waiting")["clips"]], yes=True))
    # What came later is for the next one, though the first is still on its way.
    plan = everybody("/training")
    assert plan["next"] == 2 and plan["fresh"]["clips"] == 3 and [(o["n"], o["state"]) for o in plan["orders"]] == [(1, "ready")]
    assert everybody("/clips?state=yes")["packs"] == [dict(id="next", n=2, clips=3), dict(id=first, n=1, clips=2)]
    assert everybody(f"/clips?state=yes&pack={first}")["of"] == 2 and everybody("/clips?state=yes&pack=next")["of"] == 3
    assert ask(web, one, "GET", "/clips?state=yes").json()["packs"] == [dict(id=first, n=1, clips=2)]  # what became of one's own work


def test_every_word_has_its_time(web, room):
    who, code = person(web)
    send(web, code, voice(9))
    one = ask(web, code, "GET", "/clips").json()["clips"][0]
    assert one["at"][:4] == [0, 40, 50, 90] and len(one["at"]) == 2 * len(one["draft"].split())
    assert ask(web, code, "POST", f"/clip/{one['id']}/cut", json={"from": 0.5, "to": 2.5}).json()["at"][:6] == [0, 0, 0, 40, 50, 90]
    # One from before this was kept: its sound is followed, once.
    assert "words" not in room.can
    old = room.book.clips[one["id"]]
    del old["at"]
    assert ask(web, code, "GET", f"/clip/{one['id']}/words").status_code == 404
    asked = []
    room.follow = lambda x, words, lang: asked.append(words) or [(i * 0.3, i * 0.3 + 0.2) for i in range(len(words))]
    for _ in range(2):
        assert ask(web, code, "GET", f"/clip/{one['id']}/words").json()["at"][:4] == [0, 20, 30, 50]
    assert asked == [one["draft"].split()]
    assert ask(web, person(web, "مریم")[1], "GET", f"/clip/{one['id']}/words").status_code == 404


def test_a_known_text_is_followed_through_the_sound():
    torch = pytest.importorskip("torch")
    from types import SimpleNamespace

    letters = "_ ابتجد"  # a blank, a space, five letters

    class Tok:
        def __call__(self, text, add_special_tokens):
            return dict(input_ids=[letters.index(c) for c in text])

        def convert_ids_to_tokens(self, i):
            return letters[i]

    path = "__ا_ب__  تت_تج__ _د__"
    logits = torch.full((1, len(path), len(letters)), -5.0)
    for i, c in enumerate(path):
        logits[0, i, letters.index(c)] = 5.0
    model = SimpleNamespace(logits=lambda clips: (logits, [len(path)]), model=SimpleNamespace(config=SimpleNamespace(blank_token_id=0)),
                            processor=SimpleNamespace(tokenizer=Tok()))
    x = np.zeros(len(path) * SAMPLE_RATE, np.float32)  # a frame is a second
    assert follow(model, x, ["اب", "–", "تتج،", "د"], "ps") == [(2, 5), (5, 5), (9, 14), (18, 19)]
    # More text than sound: nothing fits, but every word has a place.
    many = follow(model, x[: 3 * SAMPLE_RATE], ["اببب"] * 9, "ps")
    assert len(many) == 9 and many[-1][1] == 3

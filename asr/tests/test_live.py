import asyncio
import json

import numpy as np
import pytest

from fakes import FakeCtc, say
from ghag.align import Word, align, cut_points
from ghag.captions import to_lines, to_srt, to_vtt
from ghag.live import LiveCaptioner


def finals(events):
    return [e.text for e in events if e.kind == "final"]


def test_alignment_gives_word_times():
    x = np.concatenate([np.zeros(8000, np.float32), say("سلام ښه")])
    words = align(FakeCtc(), x, "سلام ښه")
    assert [w.text for w in words] == ["سلام", "ښه"]
    assert words[0].start == pytest.approx(0.5, abs=0.05)
    assert words[1].start > words[0].end


def test_alignment_refuses_text_longer_than_audio():
    assert align(FakeCtc(), np.zeros(1600, np.float32), "سلام" * 10) is None


def test_double_letters_survive():
    cap = LiveCaptioner(FakeCtc())
    assert finals(cap.feed(say("ممم سس لل", 2.0)) + cap.flush()) == ["ممم سس لل"]


def test_pause_ends_a_turn_and_nothing_is_lost():
    x = np.concatenate([say("سلام ښه يو", 1.2), say("نن ځوان", 1.2)])
    cap = LiveCaptioner(FakeCtc())
    events = [e for i in range(0, len(x), 1600) for e in cap.feed(x[i : i + 1600])] + cap.flush()
    assert finals(events) == ["سلام ښه يو", "نن ځوان"]
    assert any(e.kind == "interim" for e in events)
    starts = [e.start for e in events if e.kind == "final"]
    assert starts[1] == pytest.approx(len(say("سلام ښه يو", 1.2)) / 16000, abs=0.1)


def test_block_size_does_not_change_the_text():
    x = np.concatenate([say("سلام ښه يو", 1.0), say("نن ځوان", 1.0)])
    whole, small = LiveCaptioner(FakeCtc()), LiveCaptioner(FakeCtc())
    a = finals(whole.feed(x) + whole.flush())
    b = finals([e for i in range(0, len(x), 777) for e in small.feed(x[i : i + 777])] + small.flush())
    assert " ".join(a) == " ".join(b)


def test_speaker_who_never_pauses_is_cut_without_losing_words():
    text = " ".join(["سلام", "ښه", "يو", "نن", "ځوان"] * 10)
    x = say(text)
    assert len(x) / 16000 > 20  # well past the 12 s limit
    cap = LiveCaptioner(FakeCtc())
    got = finals(cap.feed(x) + cap.flush())
    assert len(got) > 1 and " ".join(got) == text


def test_silence_and_unsure_words_give_nothing():
    cap = LiveCaptioner(FakeCtc())
    assert cap.feed(np.zeros(16000 * 20, np.float32)) == []
    assert len(cap.buf) <= 16000 * 3.5
    unsure = LiveCaptioner(FakeCtc(confidence=1.0))
    assert finals(unsure.feed(say("سلام ښه", 2.0)) + unsure.flush()) == []


def test_cut_points_cover_every_word_once():
    words = [Word("x", i * 1.0, i * 1.0 + (0.4 if i % 5 == 4 else 0.9), 1.0) for i in range(40)]
    parts = cut_points(words, 6, 15)
    assert [k for a, b in parts for k in range(a, b)] == list(range(40))
    assert all(words[b - 1].end - words[a].start <= 15 for a, b in parts)
    assert all(b % 5 == 0 for _, b in parts[:-1])  # the wide gaps


def test_lines_and_formats():
    words = [Word(w, i * 0.5, i * 0.5 + 0.4, 1.0) for i, w in enumerate("یو دوه درې".split())] + [Word("څلور", 3661.5, 3662.0, 1.0)]
    lines = to_lines(words)
    assert [l.text for l in lines] == ["یو دوه درې", "څلور"]
    assert "2\n01:01:01,500 --> 01:01:02,500\nڅلور" in to_srt(lines)
    assert to_vtt(lines).startswith("WEBVTT\n\n00:00:00.000 --> ")
    long = to_lines([Word("کلمه", i * 0.3, i * 0.3 + 0.3, 1.0) for i in range(50)])
    assert all(len(l.text) <= 42 and l.end - l.start <= 6.01 for l in long)
    assert all(a.end <= b.start + 1e-6 for a, b in zip(long, long[1:]))


def test_server_round_trip():
    pytest.importorskip("websockets")
    from websockets.asyncio.client import connect
    from websockets.exceptions import ConnectionClosed

    from ghag.server import serve

    async def go():
        ready = asyncio.get_running_loop().create_future()
        task = asyncio.create_task(serve(FakeCtc(), "127.0.0.1", 0, token="t", ready=ready))
        port = await asyncio.wait_for(ready, 5)
        async with connect(f"ws://127.0.0.1:{port}/?token=wrong") as ws:
            with pytest.raises(ConnectionClosed):
                await ws.recv()
        async with connect(f"ws://127.0.0.1:{port}/?token=t") as ws:
            assert json.loads(await ws.recv())["type"] == "ready"
            pcm = (say("سلام ښه") * 32767).astype("<i2").tobytes()
            for i in range(0, len(pcm), 3200):
                await ws.send(pcm[i : i + 3200])
            await ws.send("nonsense")
            await ws.send('{"type": "end_turn"}')
            got = []
            while not got or got[-1]["type"] != "final":
                got.append(json.loads(await asyncio.wait_for(ws.recv(), 5)))
        task.cancel()
        return got

    got = asyncio.run(go())
    assert got[-1]["text"] == "سلام ښه"
    assert any(g["type"] == "error" for g in got)

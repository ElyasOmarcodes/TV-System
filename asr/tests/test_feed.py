import json
import queue

import numpy as np
import pytest

from ghag import feed as F
from ghag import packs
from ghag.audio import read_audio, slice_of
from ghag.packs import held_texts, make, write_pack


def tone(seconds, f=440):
    return (8000 * np.sin(2 * np.pi * f * np.arange(int(seconds * 16000)) / 16000)).astype(np.int16)


def pack(tmp_path, name, clips, lang="ps", source="cv26", held=()):
    return write_pack(tmp_path / name, clips, frozenset(held), lang, source, "CC0-1.0")


def rows(path):
    return [json.loads(l) for l in open(path, encoding="utf-8")]


def test_a_pack_gives_back_the_same_sound(tmp_path):
    got = pack(tmp_path, "a", [("one", tone(2), "دا لومړۍ کرښه ده."), ("two", tone(3, 880), "دا دویمه کرښه ده")])
    assert got["clips"] == 2
    a, b = rows(tmp_path / "a.jsonl")
    assert a["text"] == "دا لومړۍ کرښه ده" and b["duration"] == 3
    x = read_audio(b["audio"])
    assert len(x) == 48000 and np.abs(x * 32768 - tone(3, 880)).max() <= 1
    assert slice_of("/no/such#place") is None


def test_useless_clips_and_test_sentences_stay_out(tmp_path):
    got = pack(tmp_path, "a", [
        ("short", tone(0.3), "دا لنډ دی"), ("quiet", tone(2) // 100, "هېڅ نه اورېدل کېږي"), ("number", tone(2), "په ۲۰۲۴ کال"),
        ("test", tone(2), "دا په ازموینه کې ده!"), ("fast", tone(1), "ډېر ژر " * 12), ("good", tone(2), "دا ښه دی")],
        held={"دا په ازموینه کې ده"})
    assert [r["clip"] for r in rows(tmp_path / "a.jsonl")] == ["good"]
    assert got["dropped"] == {"length": 1, "silent": 1, "digits": 1, "in a test set": 1, "pace": 1}


def arrow(path):
    pa = pytest.importorskip("pyarrow")
    t = pa.table(dict(clip_id=["x", "y"], audio=pa.array([tone(2).tobytes(), tone(3).tobytes()], pa.binary()), sentence=["دا ښه دی", None]))
    with pa.OSFile(str(path), "wb") as f, pa.ipc.new_stream(f, t.schema) as w:
        w.write_table(t)
    return dict(kind="cv26", src=str(path), dst=str(path.with_name("cv26-" + path.stem)), held=None)


def test_common_voice_files_become_packs(tmp_path):
    job = arrow(tmp_path / "in.arrow")
    assert make(job)["clips"] == 1 and make(job)["dropped"] == {"done before": 1}
    assert (tmp_path / "in.arrow").exists()  # not ours to delete


def test_what_a_server_refuses_is_fetched_later(tmp_path, monkeypatch, capsys):
    jobs, rests = [arrow(tmp_path / f"{i}.arrow") for i in range(3)], []
    (tmp_path / "1.arrow").rename(tmp_path / "away")

    def sleep(seconds):
        rests.append(seconds)
        if len(rests) == 2:
            (tmp_path / "away").rename(tmp_path / "1.arrow")

    monkeypatch.setattr(packs.time, "sleep", sleep)
    packs.run(jobs, 2, 0)
    assert rests == [60, 120] and [r["clip"] for r in rows(tmp_path / "cv26-1.jsonl")] == ["x"]
    said = capsys.readouterr().out
    assert said.count("WARNING: cv26-1 failed: FileNotFoundError") == 2 and "WARNING: 1 files failed, once more in 120 s" in said
    packs.run([jobs[0] | dict(src="/nowhere", dst=str(tmp_path / "never"))], 1, 0, rounds=2)
    assert rests == [60, 120, 60] and not (tmp_path / "never.jsonl").exists()


def shelf(tmp_path, share, even=0.5, **kw):
    return F.Shelf([str(tmp_path / "*.jsonl")], share, even, 45.0, **kw)


def listing(path, lang, source, hours, text="ښه"):
    path.write_text("".join(json.dumps(dict(audio=f"{source}{i}", duration=36.0, text=f"{text} {i}", lang=lang, source=source)) + "\n"
                            for i in range(int(hours * 100))), encoding="utf-8")


def test_packs_stop_before_the_share_of_the_disk_is_used_up(tmp_path, monkeypatch, capsys):
    (tmp_path / "other").write_bytes(bytes(2_000_000))
    assert packs.size(tmp_path) == pytest.approx(0.002)
    held = [1.0]

    def grown(folder):
        assert folder == tmp_path
        held[0] += 1.5
        return held[0]

    monkeypatch.setattr(packs, "size", grown)
    jobs = [dict(kind="cv26", src="/nowhere", dst=str(tmp_path / f"p{i}"), held="") for i in range(9)]
    failed = packs.once(jobs, 1, 0, most=(tmp_path, 8.0))
    assert len(failed) == 4  # begun with 2.5, 4, 5.5 and 7 GB; 8.5 would have been too much


def test_little_conversation_is_not_drowned_by_much_reading(tmp_path):
    for name, args in dict(a=("ps", "read", 100), b=("ps", "talk", 25), c=("ps", "tiny", 1), d=("en", "read", 4)).items():
        listing(tmp_path / f"{name}.jsonl", *args)
    s = shelf(tmp_path, dict(ps=0.8, en=0.2))
    assert s.chance["en", "read"] == pytest.approx(0.2)
    whole = 10 + 5 + 0.25
    assert s.chance["ps", "talk"] == pytest.approx(0.8 * 5 / whole) and s.chance["ps", "tiny"] == pytest.approx(0.8 * 0.25 / whole)
    drawn = [s.draw(np.random.default_rng(i), 4) for i in range(300)]
    assert all(len({(r[2], r[3]) for r in d}) == 1 for d in drawn)
    assert 0.1 < np.mean([d[0][2] == "en" for d in drawn]) < 0.3


def test_speech_and_tests_may_arrive_later(tmp_path):
    (tmp_path / "held").mkdir()
    held = tmp_path / "held/dev.jsonl"
    s = shelf(tmp_path, dict(ps=1.0), held=[str(held)])
    assert s.chance == {}
    listing(tmp_path / "a.jsonl", "ps", "read", 1)
    s.refresh()
    assert s.hours == {("ps", "read"): pytest.approx(1.0)}
    listing(held, "ps", "other", 0.5)  # the same first fifty sentences
    s.refresh()
    assert s.hours == {("ps", "read"): pytest.approx(0.5)}
    assert held_texts([held, tmp_path / "missing"]) == {f"ښه {i}" for i in range(50)}


def test_batches_have_the_shape_that_was_compiled(tmp_path):
    pack(tmp_path, "a", [(str(i), tone(1 + i % 5), "ښه دی") for i in range(40)])
    (tmp_path / "tokenizer.json").write_text(json.dumps(dict(model=dict(vocab=[["<pad>", 0], [" ", 0], *([c, 0] for c in "ښهدی")]))))
    q = queue.Queue()

    class Stop:
        def is_set(self):
            return q.qsize() >= 6

    cfg = dict(seed=0, augment=True, packs=[str(tmp_path / "*.jsonl")], held=[], share=dict(ps=1.0), even=0.5, max_seconds=45.0,
               base=str(tmp_path), chip_seconds=24, buckets=(3.0, 4.0, 5.0))
    F.feed(0, cfg, q, Stop())
    while not q.empty():
        b, x, many, y, long = q.get()
        assert b in cfg["buckets"]  # slowed down, the five seconds would need more
        n, samples, letters = F.shape(b, 24)
        assert x.shape == (n, samples) and y.shape == (n, letters) and len(many) == len(long) == n
        assert (long == 5).all() and (many <= samples).all() and y[0, :5].tolist() == [2, 3, 1, 4, 5]


def test_long_clips_come_in_small_batches():
    assert [F.shape(b, 240)[0] for b in (3, 20, 27, 45)] == [80, 12, 6, 2]
    assert F.shape(45, 20)[0] == 1

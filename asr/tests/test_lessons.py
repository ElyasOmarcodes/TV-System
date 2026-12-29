import json

import numpy as np
import pytest

from ghag import SAMPLE_RATE, lessons
from ghag.classroom import flac, for_test


class Folder:
    """A bucket on this computer."""

    def __init__(self, folder):
        self.folder = folder

    def names(self):
        return {str(p.relative_to(self.folder)) for p in self.folder.rglob("*") if p.is_file()}

    def get(self, names):
        return [self.folder / n for n in names]

    def put(self, name, what):
        self.write(name, json.dumps(what).encode())

    def write(self, name, data):
        (self.folder / name).parent.mkdir(parents=True, exist_ok=True)
        (self.folder / name).write_bytes(data)


def sound(i):
    return (np.random.default_rng(i).normal(0, 3000, 4 * SAMPLE_RATE)).astype(np.int16)


@pytest.fixture
def bucket(tmp_path):
    b, book = Folder(tmp_path / "bucket"), {}
    for i in range(60):
        c = dict(id=f"{i:010x}", who="p1" if i % 2 else "p2", state="yes", kind="mic", lang="ps" if i % 3 else "fa", seconds=4.0, text=f"دا جمله {'یوه ' * (i % 7 + 1)}ده")
        book[c["id"]] = c
        b.write(f"sound/{c['who']}/{c['id']}.flac", flac(sound(i)))
    book[f"{3:010x}"]["state"] = "no"  # refused after the order was made
    for who in ("p1", "p2"):
        b.write(f"book/{who}.json", json.dumps({k: c for k, c in book.items() if c["who"] == who}).encode())
    b.write("orders/t1.json", json.dumps(dict(id="t1", clips=[f"{0:010x}"])).encode())
    b.write("orders/t2.json", json.dumps(dict(id="t2", clips=[f"{i:010x}" for i in range(50)] + ["gone"])).encode())
    b.book = book
    return b


def test_the_newest_order_becomes_packs(bucket, tmp_path):
    out, packs, test = tmp_path / "out", tmp_path / "packs", tmp_path / "data/class/test.jsonl"
    out.mkdir()
    got = lessons.pack(bucket, out, packs, test, frozenset({"دا جمله یوه یوه ده"}), now=lambda: 7)
    rows = [json.loads(l) for p in packs.glob("class-*.jsonl") for l in p.read_text().splitlines()]
    tests = [json.loads(l) for l in test.read_text().splitlines()]
    kept_out = {k for k, c in bucket.book.items() if for_test(c)}
    assert {r["lang"] for r in rows} == {"ps", "fa"} and got["clips"] == len(rows) > 20
    assert {json.loads(p.read_text())["id"] for p in out.glob("order.json")} == {"t2"}
    assert not {r["clip"] for r in rows} & (kept_out | {f"{3:010x}"}) and all(int(r["clip"], 16) < 50 for r in rows)
    assert "دا جمله یوه یوه ده" not in {r["text"] for r in rows} and not {t["text"] for t in tests} & {r["text"] for r in rows}
    from ghag.audio import read_audio

    a = next(r for r in rows)
    assert np.abs(read_audio(a["audio"]) - sound(int(a["clip"], 16)) / 32768).max() < 1e-4
    assert json.loads((bucket.folder / "trained/t2.json").read_text())["started"] == 7


def test_the_owner_hears_what_came_of_it(bucket, tmp_path):
    (tmp_path / "order.json").write_text(json.dumps(dict(id="t2", started=1)))
    log = tmp_path / "log.jsonl"
    rows = [dict(step=0, score=9.0, dev={"ps/a": dict(wer=9.0)}), dict(step=1, loss=0.3)]
    rows += [dict(step=s, score=v, dev={"ps/a": dict(wer=v), "ps/b": dict(wer=v + 10), "en/a": dict(wer=11.0)}) for s, v in ((2, 20.0), (3, 18.0), (4, 19.0))]
    log.write_text("".join(json.dumps(r) + "\n" for r in rows))
    got = lessons.done(bucket, tmp_path, log, now=lambda: 9)
    assert got["better"] and got["before"] == dict(ps=25.0, en=11.0) and got["after"] == dict(ps=23.0, en=11.0) and got["ended"] == 9
    assert json.loads((bucket.folder / "trained/t2.json").read_text()) == got
    log.unlink()
    assert "stopped" in lessons.done(bucket, tmp_path, log)


def test_without_an_order_nothing_happens(tmp_path):
    b = Folder(tmp_path / "bucket")
    assert lessons.pack(b, tmp_path, tmp_path / "packs", tmp_path / "test.jsonl")["clips"] == 0
    assert lessons.done(b, tmp_path, tmp_path / "log.jsonl") is None

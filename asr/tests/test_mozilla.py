import sys
import types

import pytest

from ghag import data


class Answer:
    def __init__(self, body=None, headers=None):
        self.body, self.headers, self.text = body, headers or {}, str(body)

    def json(self):
        if self.body is None:
            raise ValueError
        return self.body


class RateLimitError(RuntimeError):
    def __init__(self, response=None):
        self.response = response


@pytest.fixture
def server(monkeypatch):
    s = types.SimpleNamespace(answers=[], asked=[], slept=[])

    def download_dataset(id, store, **kw):
        s.asked.append(id)
        a = s.answers.pop(0) if s.answers else None
        if a:
            raise a
        return f"{store}/{id}"

    fake = types.SimpleNamespace(download_dataset=download_dataset, RateLimitError=RateLimitError)
    monkeypatch.setitem(sys.modules, "datacollective", fake)
    monkeypatch.setattr(data.time, "sleep", s.slept.append)
    return s


def test_reads_the_servers_wait():
    assert data.retry_after(Answer({"retryAfter": 90})) == 90
    assert data.retry_after(Answer(None, {"Retry-After": "7"})) == 7
    assert data.retry_after(Answer(None)) is data.retry_after(None) is None


def test_waits_as_told_and_tries_again(server, tmp_path):
    server.answers = [None, RateLimitError(Answer({"retryAfter": 90})), RateLimitError()]
    m = data.Mozilla(tmp_path / "m", 600)
    assert m.fetch({"a": "1", "b": "2"}, wait=True) == {}
    assert server.asked == ["1", "2", "2", "2"] and server.slept == [90, 120]


def test_goes_on_without_what_would_take_too_long(server, tmp_path):
    server.answers = [None, RateLimitError(Answer({"retryAfter": 3600}))]
    m = data.Mozilla(tmp_path / "m", 600)
    missing = m.fetch({"a": "1", "b": "2", "c": "3"}, wait=False)
    assert set(missing) == {"b", "c"} and server.asked == ["1", "2"]
    server.answers = [PermissionError("terms"), RateLimitError(Answer({"retryAfter": 3600}))]
    missing = m.fetch({"a": "1", "b": "2", "c": "3"}, wait=True)
    assert set(missing) == {"b", "c"} and "terms" in missing["b"]
    assert server.asked == ["1", "2", "2", "3"] and not server.slept


def test_a_part_of_the_big_archive_joins_the_data(server, tmp_path, monkeypatch):
    plan = types.SimpleNamespace(download_url="u", size_bytes=1)
    monkeypatch.setitem(sys.modules, "datacollective.download", types.SimpleNamespace(_get_download_plan=lambda id, path: plan))
    texts = ["سلام ورور", "ښه ورځ", "نن باران دی", "موږ ځوانان یو", "کور ته ځم"]

    def fake_part(stream, root, part, minutes):
        (root / "clips").mkdir(parents=True)
        rows = [(f"s{i}", f"c{i}.mp3", t) for i, t in enumerate(texts)]
        for name, some in (("dev", rows[:1]), ("test", rows[1:2]), ("validated", rows)):
            (root / f"{name}.tsv").write_text("client_id\tpath\tsentence\n" + "".join("\t".join(r) + "\n" for r in some))
        (root / "clip_durations.tsv").write_text("clip\tduration[ms]\n" + "".join(f"{r[1]}\t4000\n" for r in rows))
        for r in rows:
            (root / "clips" / r[1]).touch()

    monkeypatch.setattr(data, "take_part", fake_part)
    w = data.Writer(tmp_path)
    w.add("/x/c4.mp3", 4, texts[4], "ps", "cv22", "train", None, "CC0-1.0")
    data.add_mozilla(w, data.Mozilla(tmp_path / "m", 0), {"full"}, {"train", "dev", "test"}, None, full_hours=1)
    assert sorted((r["source"], r["split"]) for r in w.rows) == [("cv22", "train"), ("cv28", "dev"), ("cv28", "test"), ("cv28", "train"), ("cv28", "train")]


def test_goes_on_without_the_big_archive(server, tmp_path, monkeypatch, capsys):
    def refuse(id, path):
        raise PermissionError("accept the terms")

    monkeypatch.setitem(sys.modules, "datacollective.download", types.SimpleNamespace(_get_download_plan=refuse))
    w = data.Writer(tmp_path)
    data.add_mozilla(w, data.Mozilla(tmp_path / "m", 0), {"full"}, {"train"}, None)
    assert not w.rows and "accept the terms" in capsys.readouterr().out


def test_a_wrong_key_or_a_broken_archive_costs_only_its_own_set(server, tmp_path, monkeypatch, capsys):
    server.answers = [KeyError("AuthenticationError"), None, KeyError("AuthenticationError")]
    monkeypatch.setattr(data, "add_folder", lambda w, root, name, *a: (_ for _ in ()).throw(OSError("not an archive")))
    names = list(data.MOZILLA_SMALL)[:2]
    data.main(["--out", str(tmp_path), "--sources", "", "--mozilla", ",".join(names), "--splits", "train,dev"])
    said = capsys.readouterr().out
    assert f"WARNING: going on without {names[0]}: KeyError" in said and f"WARNING: going on without {names[1]}: OSError: not an archive" in said
    assert (tmp_path / "train.jsonl").read_text() == ""
    monkeypatch.setitem(sys.modules, "datacollective", None)
    assert set(data.Mozilla(tmp_path / "m", 0).fetch({"a": "1"}, wait=True)) == {"a"}

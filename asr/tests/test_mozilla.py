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

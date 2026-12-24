import http.server
import io
import os
import tarfile
import threading

import pytest

from ghag import bigcv
from ghag.bigcv import RemoteFile, chosen, spread, take_part

NAMES = [f"common_voice_ps_{i}.mp3" for i in range(400)]


def archive(tables_first: bool) -> bytes:
    rows = lambda names: "client_id\tpath\tsentence\n" + "".join(f"c{n[-6]}\t{n}\tسلام\n" for n in names)
    tables = {"validated.tsv": rows(NAMES[:300]), "dev.tsv": rows(NAMES[:10]), "test.tsv": rows(NAMES[10:20]), "other.tsv": rows(NAMES[300:]),
              "clip_durations.tsv": "clip\tduration[ms]\n" + "".join(f"{n}\t4000\n" for n in NAMES)}
    parts = [(f"cv/ps/{k}", v.encode()) for k, v in tables.items()]
    clips = [(f"cv/ps/clips/{n}", os.urandom(3000)) for n in NAMES]
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz") as tf:
        for name, body in parts + clips if tables_first else clips + parts:
            info = tarfile.TarInfo(name)
            info.size = len(body)
            tf.addfile(info, io.BytesIO(body))
    return out.getvalue()


@pytest.fixture
def serve(monkeypatch):
    """A server that hangs up after every 300 kB."""
    monkeypatch.setattr(bigcv.time, "sleep", lambda s: None)
    monkeypatch.setenv("NO_PROXY", "127.0.0.1")
    servers = []

    def start(body, dies_at=None):
        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                at = int(self.headers["Range"].split("=")[1].rstrip("-"))
                if dies_at is not None and at >= dies_at:
                    return self.send_error(403)
                self.send_response(206)
                self.send_header("Content-Length", str(len(body) - at))
                self.end_headers()
                self.wfile.write(body[at : at + 300_000])

            def log_message(self, *a):
                pass

        s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=s.serve_forever, daemon=True).start()
        servers.append(s)
        return RemoteFile(f"http://127.0.0.1:{s.server_port}/", len(body))

    yield start
    for s in servers:
        s.shutdown()


@pytest.mark.parametrize("tables_first", [True, False])
def test_takes_our_part_over_a_bad_line(serve, tmp_path, tables_first):
    n = take_part(serve(archive(tables_first)), tmp_path, 0.5, minutes=5, spare_gb=0)
    got = {p.name for p in (tmp_path / "clips").iterdir()}
    ours = {x for x in NAMES if chosen(x, 0.5)}
    assert len(got) == n and got == (ours & set(NAMES[:300]) if tables_first else ours)
    listed = [l.split("\t")[1] for l in (tmp_path / "validated.tsv").read_text().splitlines()[1:]]
    assert set(listed) == ours & set(NAMES[:300])
    assert len((tmp_path / "dev.tsv").read_text().splitlines()) == 11  # all of it, to keep its speakers out of train


def test_expired_link_keeps_what_came(serve, tmp_path, capsys):
    n = take_part(serve(archive(True), dies_at=600_000), tmp_path, 1, minutes=5, spare_gb=0)
    assert 0 < n < 300
    assert "not read to its end" in capsys.readouterr().out


def test_no_tables_is_an_error(serve, tmp_path):
    with pytest.raises(RuntimeError, match="validated.tsv"):
        take_part(serve(archive(False), dies_at=600_000), tmp_path, 1, minutes=5, spare_gb=0)


def test_spread_prefers_new_speakers_and_sentences():
    rows = [dict(audio=f"a{i}.mp3", speaker="busy", text=f"t{i}", duration=4) for i in range(50)]
    rows += [dict(audio=f"b{i}.mp3", speaker=f"s{i}", text=f"u{i}", duration=4) for i in range(9)]
    got = spread(rows, 40 / 3600)
    assert len(got) == 10 and len({r["speaker"] for r in got}) == 10

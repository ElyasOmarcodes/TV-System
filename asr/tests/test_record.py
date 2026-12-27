import shutil
import subprocess
import time
from types import SimpleNamespace

import pytest

from ghag import record as R


def test_every_station_has_an_address():
    assert set(R.addresses(R.STATIONS)) == set(R.STATIONS)


class Api:
    def __init__(self):
        self.sent, self.fail = [], False

    def upload_folder(self, repo_id, repo_type, folder_path, **_):
        if self.fail:
            raise OSError("busy")
        self.sent += [(repo_type, p.parent.name) for p in folder_path.rglob("*.ogg")]


def test_the_open_file_stays_and_a_failed_upload_loses_nothing(tmp_path):
    folder = tmp_path / "now/a"
    folder.mkdir(parents=True)
    for k, size in enumerate((70_000, 100, 70_000, 70_000)):
        (folder / f"{k}.ogg").write_bytes(bytes(size))
    s = R.Station("a", "x", tmp_path / "now", 0)
    s.busy, api, box = True, Api(), tmp_path / "box"
    api.fail = True
    with pytest.raises(OSError):
        R.send(api, "me/r", [s], box)
    assert len(list(box.rglob("*.ogg"))) == 2 and [p.name for p in folder.iterdir()] == ["3.ogg"]
    api.fail = False
    assert R.send(api, "me/r", [s], box) == 2 and api.sent == [("dataset", "a")] * 2
    assert not list(box.rglob("*.ogg"))


@pytest.mark.skipif(not shutil.which("ffmpeg"), reason="needs ffmpeg")
def test_a_station_is_cut_into_pieces_we_can_read(tmp_path):
    from ghag.audio import read_audio

    src = tmp_path / "s.wav"
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "sine=d=7", str(src)], check=True)
    s = R.Station("a", str(src), tmp_path / "now", time.time() + 8, piece=3, wait=30)
    s.start()
    s.join(20)
    files = s.finished()
    assert len(files) == 3 and abs(len(read_audio(str(files[0]))) / 16000 - 3) < 0.1

"""Records Pashto stations as they are on air, for training on real conversations.

    HF_TOKEN=... python -m ghag.record --hours 11

Many stations at once, without a graphics card. Every ten minutes of a station are one small
file (Opus, 32 kbit/s), sent to a private dataset of yours on Hugging Face and then deleted here.
The recordings belong to the stations: they are for training only and must stay private.
``label.py pseudo`` later writes their text and keeps what two models agree on.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import threading
import time
from pathlib import Path

CHANNELS = Path(__file__).resolve().parents[1] / "catalog/channels.json"
# On air when we looked, with more talk than music; first those that speak Pashto only.
STATIONS = ("radio-bbc-pashto radio-azadi-pashto radio-mashaal radio-wardak radio-bbc-afghan radio-shariat radio-rta radio-rta-edu "
            "radio-afintl radio-jawanan radio-kunduz radio-begum radio-ariana tv-rta tv-rta-news tv-afintl tv-amu tv-eslah "
            "tv-shamshad tv-lemar tv-bbc-pashto tv-sohail").split()
PIECE = 600  # seconds


def addresses(ids, channels=CHANNELS) -> dict[str, str]:
    known = {c["id"]: c for c in json.loads(Path(channels).read_text(encoding="utf-8"))["channels"]}
    return {i: known[i]["sources"][0]["url"] for i in ids if known.get(i, {}).get("sources")}


def command(url: str, out: str, seconds: float, piece: int = PIECE) -> list[str]:
    net = ["-rw_timeout", "20000000"] if url.startswith("http") else []  # a stream that hangs is opened anew
    return ["ffmpeg", "-nostdin", "-v", "error", *net, "-i", url, "-t", f"{seconds:.0f}", "-map", "0:a:0", "-ac", "1", "-ar", "16000",
            "-c:a", "libopus", "-b:a", "32k", "-f", "segment", "-segment_time", str(piece), "-reset_timestamps", "1", out]


class Station(threading.Thread):
    """Listens until the end and opens the stream again whenever it breaks."""

    def __init__(self, name: str, url: str, folder: Path, end: float, piece: int = PIECE, wait: float = 15):
        super().__init__(daemon=True)
        self.name, self.url, self.folder, self.end, self.piece, self.wait = name, url, folder / name, end, piece, wait
        self.busy = False

    def run(self):
        self.folder.mkdir(parents=True, exist_ok=True)
        wait = self.wait
        while (left := self.end - time.time()) > 5:
            began = time.time()
            out = self.folder / f"{time.strftime('%m%d-%H%M%S', time.gmtime())}-%03d.ogg"
            self.busy = True
            try:
                subprocess.run(command(self.url, str(out), left, self.piece), stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=left + 60)
            except subprocess.TimeoutExpired:
                pass
            self.busy = False
            # A station that is off air is asked less and less often.
            wait = self.wait if time.time() - began > 60 else min(2 * wait, 900)
            time.sleep(max(0, min(wait, self.end - time.time())))

    def finished(self) -> list[Path]:
        """All files but the one that is being written."""
        files = sorted(self.folder.glob("*.ogg"), key=lambda p: (p.stat().st_mtime, p.name))
        return files[:-1] if self.busy else files


def send(api, repo: str, stations, box: Path) -> int:
    """Uploads the finished files in one commit; they are deleted only after it."""
    for s in stations:
        for p in s.finished():
            if p.stat().st_size < 60_000:  # a quarter of a minute: only a broken beginning
                p.unlink()
                continue
            (box / s.name).mkdir(parents=True, exist_ok=True)
            shutil.move(p, box / s.name / p.name)
    ready = list(box.rglob("*.ogg"))
    if ready:
        api.upload_folder(repo_id=repo, repo_type="dataset", folder_path=box, path_in_repo="air", commit_message=f"{len(ready)} recordings")
        for p in ready:
            p.unlink()
    return len(ready)


def main(argv=None, api=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--hours", type=float, default=11)
    p.add_argument("--stations", nargs="*", default=STATIONS)
    p.add_argument("--to", default="ghag-radio")
    p.add_argument("--work", type=Path, default=Path("/tmp/radio"))
    p.add_argument("--every", type=float, default=30, help="minutes between uploads")
    a = p.parse_args(argv)
    from .session import own_repo, say

    if api is None:
        from huggingface_hub import HfApi

        api = HfApi(token=os.environ["HF_TOKEN"])
    repo = own_repo(api, a.to, "dataset")
    end = time.time() + 3600 * a.hours
    stations = [Station(n, u, a.work / "now", end) for n, u in addresses(a.stations).items()]
    for s in stations:
        s.start()
    say(f"recording {len(stations)} stations for {a.hours:g} hours, to {repo} (private)")
    total, last = 0, False
    while not last:
        time.sleep(max(0, min(60 * a.every, end - time.time())))
        last = time.time() >= end
        if last:
            for s in stations:
                s.join(90)
        for k in range(5 if last else 1):
            try:
                total += send(api, repo, stations, a.work / "box")
                break
            except Exception as e:  # the files stay and go with the next upload
                say(f"WARNING: upload: {type(e).__name__}: {str(e)[:300]}")
                time.sleep(30 * 2**k if last else 0)
        say(f"{total} pieces sent, about {total * PIECE / 3600:.0f} hours at most; on air now: {sum(s.busy for s in stations)} of {len(stations)}")
    waiting = len(list((a.work / "box").rglob("*.ogg")))
    if waiting:
        raise SystemExit(f"{waiting} ثبتونه Hugging Face ته ونه رسېدل. پورته لاګ راولېږئ.")
    say(f"پای. {total} ثبتونه په Hugging Face کې دي: {repo}")


if __name__ == "__main__":
    main()

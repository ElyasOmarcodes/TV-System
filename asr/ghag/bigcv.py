"""Takes a part of a Common Voice archive too big to store, while it downloads.

The Pashto archive is about 100 GB, and its terms forbid putting a copy
elsewhere. So it is read as a stream: a fixed, random part of the clips goes to
the temporary disk and everything else is thrown away as it passes.
"""
from __future__ import annotations

import collections
import shutil
import tarfile
import time
import zlib
from pathlib import Path

TABLES = {"validated.tsv", "dev.tsv", "test.tsv", "clip_durations.tsv"}


class RemoteFile:
    """Reads a URL front to back, picking up where a lost connection stopped."""

    def __init__(self, url: str, size: int, tries: int = 8):
        self.url, self.size, self.tries = url, size, tries
        self.pos, self.lost, self.response = 0, 0, None

    def read(self, n: int) -> bytes:
        import requests
        from urllib3.exceptions import HTTPError

        while self.pos < self.size:
            try:
                if self.response is None:
                    r = requests.get(self.url, stream=True, timeout=(30, 60), headers={"Range": f"bytes={self.pos}-"})
                    r.raise_for_status()
                    if self.pos and r.status_code != 206:
                        raise OSError("the server cannot continue a download")
                    self.response = r
                data = self.response.raw.read(n)
                if data:
                    self.pos += len(data)
                    self.lost = 0
                    return data
                raise requests.ConnectionError("connection closed early")
            except (requests.RequestException, HTTPError) as e:
                if self.response is not None:
                    self.response.close()
                self.response = None
                self.lost += 1
                status = getattr(getattr(e, "response", None), "status_code", None)
                if self.lost > self.tries or status in (401, 403, 404, 410):  # 403: the link has expired
                    raise OSError(f"download stopped at {self.pos / 1e9:.1f} GB: {type(e).__name__} {status or ''}") from None
                time.sleep(min(2**self.lost, 60))
        return b""


def chosen(name: str, part: float) -> bool:
    return zlib.crc32(name.encode()) < part * 2**32


def names_in(table: Path, part: float):
    """Clip names of a table that belong to our part."""
    with open(table, encoding="utf-8") as f:
        at = next(f).rstrip("\r\n").split("\t").index("path")
        return {n for n in (line.rstrip("\r\n").split("\t")[at] for line in f) if chosen(n, part)}


def take_part(stream, root: Path, part: float, minutes: float, spare_gb: float = 15) -> int:
    """Unpacks the tables and ``part`` (0 to 1) of the clips; returns how many.

    Stops early when ``minutes`` are over, the disk is nearly full or the
    connection is gone. What came until then is good, if the tables are there.
    """
    (root / "clips").mkdir(parents=True, exist_ok=True)
    start = said = time.time()
    useful, n, why = None, 0, ""
    try:
        with tarfile.open(fileobj=stream, mode="r|gz", bufsize=1 << 16) as tf:
            for m in tf:
                name, now = Path(m.name).name, time.time()
                if name in TABLES:
                    with open(root / name, "wb") as f:
                        shutil.copyfileobj(tf.extractfile(m), f)
                    if all((root / t).exists() for t in ("validated.tsv", "dev.tsv", "test.tsv")):
                        useful = set().union(*(names_in(root / t, part) for t in ("validated.tsv", "dev.tsv", "test.tsv")))
                elif m.isfile() and name.endswith(".mp3") and chosen(name, part) and (useful is None or name in useful):
                    (root / "clips" / name).write_bytes(tf.extractfile(m).read())
                    n += 1
                    if n % 1000 == 0 and shutil.disk_usage(root).free < spare_gb * 1e9:
                        why = "the disk is nearly full"
                if now - said > 300:
                    said = now
                    pos = getattr(stream, "pos", 0)
                    print(f"archive: {pos / 1e9:.1f} GB read, {pos / 1e6 / (now - start):.0f} MB/s, {n} clips kept", flush=True)
                if now - start > minutes * 60:
                    why = f"{minutes:.0f} minutes are over"
                if why:
                    break
    except (OSError, EOFError, tarfile.TarError, zlib.error) as e:
        why = str(e)
    if why:
        print(f"WARNING: archive not read to its end: {why}", flush=True)
    absent = sorted(t for t in TABLES if not (root / t).exists())
    if absent:
        raise RuntimeError(f"the archive gave no {', '.join(absent)}")
    for table, column in (("validated.tsv", "path"), ("clip_durations.tsv", "clip")):
        only_present(root / table, column, root / "clips")
    print(f"archive: {n} clips kept after {(time.time() - start) / 60:.0f} minutes", flush=True)
    return n


def only_present(table: Path, column: str, clips: Path):
    """Drops the rows of clips we did not keep: millions of them fill the memory."""
    have = {p.name for p in clips.iterdir()}
    small = table.with_suffix(".part")
    with open(table, encoding="utf-8", newline="") as src, open(small, "w", encoding="utf-8", newline="") as dst:
        head = next(src)
        at = head.rstrip("\r\n").split("\t").index(column)
        dst.write(head)
        dst.writelines(line for line in src if line.rstrip("\r\n").split("\t")[at] in have)
    small.replace(table)


def spread(rows: list[dict], hours: float) -> list[dict]:
    """Up to ``hours`` of clips, over as many speakers and sentences as possible.

    A few people recorded most of Common Voice. Everyone's first clips and every
    sentence's first recordings come before anyone's hundredth.
    """
    speaker, text, ranked = collections.Counter(), collections.Counter(), []
    for i, r in enumerate(sorted(rows, key=lambda r: zlib.crc32(Path(r["audio"]).name.encode()))):
        speaker[r["speaker"]] += 1
        text[r["text"]] += 1
        ranked.append((speaker[r["speaker"]] * text[r["text"]], i, r))
    out, left = [], hours * 3600
    for _, _, r in sorted(ranked, key=lambda t: t[:2]):
        left -= r["duration"]
        if left < 0:
            break
        out.append(r)
    return out

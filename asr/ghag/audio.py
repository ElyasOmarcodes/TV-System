"""Reading audio of any kind as 16 kHz mono float32."""

from __future__ import annotations

import io
import subprocess
import zlib
from pathlib import Path

import numpy as np
import soundfile as sf

from . import SAMPLE_RATE


def clip_name(source, k: int) -> str:
    """Name for piece ``k`` of a recording. The whole path counts: recordings
    of different languages or folders often share a file name."""
    return f"{Path(source).stem}_{zlib.crc32(str(source).encode()):08x}_{k:04d}.flac"


def to_16k_mono(x: np.ndarray, sr: int) -> np.ndarray:
    if x.ndim > 1:
        x = x.mean(axis=1)
    if sr != SAMPLE_RATE:
        import soxr

        x = soxr.resample(x, sr, SAMPLE_RATE)
    return x.astype(np.float32)


def lift(x: np.ndarray, rms: float = 0.0015, most: float = 100.0) -> np.ndarray:
    """Only the very softest recordings made louder, by 40 dB at most.

    The model levels its input itself, but adds 1e-5 to the power first, so a
    clip below about -65 dB stays too soft for it: at -80 dB half of the words
    were wrong instead of three in ten. Real clips at -57 dB gained nothing
    from being lifted, and are left as they are.
    """
    now = float(np.sqrt(np.mean(np.square(x, dtype=np.float64)))) if len(x) else 0.0
    if not 0 < now < rms:
        return x
    return (x * min(rms / now, most)).astype(np.float32)


def slice_of(src) -> bytes | None:
    """The bytes behind an address ``file#offset+size``: one clip of many in a file."""
    path, _, where = str(src).rpartition("#")
    offset, _, size = where.partition("+")
    if not (path and offset.isdigit() and size.isdigit()):
        return None
    with open(path, "rb") as f:
        f.seek(int(offset))
        return f.read(int(size))


def read_audio(src) -> np.ndarray:
    """From a path, an address inside a pack, or raw file bytes. Video and m4a go through ffmpeg."""
    if not isinstance(src, bytes) and "#" in str(src):
        src = slice_of(src) or src
    try:
        x, sr = sf.read(io.BytesIO(src) if isinstance(src, bytes) else str(src), dtype="float32")
    except sf.LibsndfileError:
        if isinstance(src, bytes):
            raise
        return ffmpeg_decode(str(src))
    return to_16k_mono(x, sr)


def ffmpeg_decode(path: str) -> np.ndarray:
    cmd = ["ffmpeg", "-nostdin", "-v", "error", "-i", path, "-f", "s16le", "-ac", "1", "-ar", str(SAMPLE_RATE), "-"]
    p = subprocess.run(cmd, capture_output=True)
    if p.returncode:
        raise RuntimeError(f"ffmpeg cannot read {path}: {p.stderr.decode(errors='replace')[-300:]}")
    return np.frombuffer(p.stdout, dtype=np.int16).astype(np.float32) / 32768

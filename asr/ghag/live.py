"""Live captions from a CTC model that was not built for streaming.

The open turn of speech is decoded again every ``hop`` seconds and shown as
interim text. It becomes final at a pause, or, when nobody pauses, at the widest
gap between words. The model's own letter times find the pauses, so speech over
music needs no separate voice detector.

    python -m ghag.live --model out/ps-1b/best file.mp4 --format srt > file.srt
    python -m ghag.live --model out/ps-1b/best --stream http://radio/stream.mp3
"""

from __future__ import annotations

import argparse
import sys
import time
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from . import SAMPLE_RATE
from .align import Word, words_from_ids
from .captions import FORMATS, to_lines


@dataclass
class LiveConfig:
    hop: float = 0.5  # new audio between two decodes
    pause: float = 0.5  # silence that ends a turn
    longest: float = 12.0  # a turn is cut before this
    min_turn: float = 1.0  # shorter turns wait for more words
    keep: float = 0.4  # audio kept in front of the next turn
    min_prob: float = 0.45  # below this the "words" are music or noise
    silence_db: float = -55.0


@dataclass
class Event:
    kind: str  # "interim" or "final"
    text: str
    start: float
    end: float
    words: list[Word]


class LiveCaptioner:
    def __init__(self, model, cfg: LiveConfig | None = None):
        self.model, self.cfg = model, cfg or LiveConfig()
        self.buf = np.zeros(0, np.float32)
        self.t0 = 0.0  # stream time of buf[0]
        self.fresh = 0  # samples since the last decode
        self.shown = ""

    def _decode(self) -> list[Word]:
        x = self.buf
        if len(x) < SAMPLE_RATE // 10 or 20 * np.log10(np.sqrt(np.mean(x**2)) + 1e-9) < self.cfg.silence_db:
            return []
        logits, _ = self.model.logits([x])
        top = logits[0].softmax(-1).max(-1)
        frame = len(x) / SAMPLE_RATE / logits.shape[1]
        words = words_from_ids(top.indices.tolist(), top.values.tolist(), frame, self.model.processor.tokenizer,
                               self.model.model.config.blank_token_id, self.t0)
        return words if words and np.mean([w.prob for w in words]) >= self.cfg.min_prob else []

    def _drop_before(self, t: float):
        n = int(np.clip((t - self.t0) * SAMPLE_RATE, 0, len(self.buf)))
        self.buf, self.t0 = self.buf[n:], self.t0 + n / SAMPLE_RATE

    def _final(self, words, cut) -> Event:
        self._drop_before(cut)
        self.shown = ""
        return Event("final", " ".join(w.text for w in words), words[0].start, words[-1].end, words)

    def feed(self, pcm: np.ndarray) -> list[Event]:
        """Takes 16 kHz mono float32 of any length."""
        events, step = [], int(self.cfg.hop * SAMPLE_RATE)
        for i in range(0, len(pcm), step):
            part = np.asarray(pcm[i : i + step], np.float32)
            self.buf = np.concatenate([self.buf, part])
            self.fresh += len(part)
            if self.fresh >= step:
                self.fresh = 0
                events += self._step()
        return events

    def _step(self) -> list[Event]:
        c, now = self.cfg, self.t0 + len(self.buf) / SAMPLE_RATE
        words = self._decode()
        if not words:
            events = [Event("interim", "", now, now, [])] if self.shown else []
            self.shown = ""
            # Keep a little while waiting for speech; drop long stretches of nothing.
            if now - self.t0 > 3.0:
                self._drop_before(now - 1.0)
            return events
        if now - words[-1].end >= c.pause and words[-1].end - words[0].start >= c.min_turn:
            return [self._final(words, max(words[-1].end, now - c.keep))]
        if now - words[-1].end >= 3 * c.pause:  # a short answer such as "هو"
            return [self._final(words, max(words[-1].end, now - c.keep))]
        if now - self.t0 >= c.longest and len(words) > 1:
            # Not the last second: those words may still change.
            ok = [k for k in range(1, len(words)) if words[k - 1].end < now - 1.0] or [len(words) - 1]
            k = max(ok, key=lambda k: (words[k].start - words[k - 1].end, k))
            return [self._final(words[:k], (words[k - 1].end + words[k].start) / 2)]
        text = " ".join(w.text for w in words)
        if text == self.shown:
            return []
        self.shown = text
        return [Event("interim", text, words[0].start, words[-1].end, words)]

    def flush(self) -> list[Event]:
        """End of the stream, or of a turn the app has cut itself."""
        words = self._decode()
        self.fresh = 0
        end = self.t0 + len(self.buf) / SAMPLE_RATE
        if words:
            return [self._final(words, end)]
        self._drop_before(end)
        self.shown = ""
        return []


def stream_audio(url: str, block=0.5):
    """Yields live audio from anything ffmpeg can open (HLS, Icecast, a file)."""
    import subprocess

    n = int(block * SAMPLE_RATE) * 2
    p = subprocess.Popen(["ffmpeg", "-nostdin", "-v", "error", "-i", url, "-f", "s16le", "-ac", "1", "-ar", str(SAMPLE_RATE), "-"],
                         stdout=subprocess.PIPE)
    try:
        while data := p.stdout.read(n):
            yield np.frombuffer(data[: len(data) // 2 * 2], np.int16).astype(np.float32) / 32768
    finally:
        p.kill()
        p.wait()


def main(argv=None):
    from .audio import read_audio
    from .models import CtcModel

    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("source", help="audio or video file, or a stream address with --stream")
    p.add_argument("--model", required=True)
    p.add_argument("--stream", action="store_true", help="print captions as they come")
    p.add_argument("--seconds", type=float, help="stop after this much audio")
    p.add_argument("--format", choices=FORMATS, default="srt")
    p.add_argument("--langs", default="ps,fa,ar,en", help="languages on this channel; fewer is safer on songs")
    p.add_argument("--device")
    a = p.parse_args(argv)
    cap = LiveCaptioner(CtcModel(a.model, a.device, a.langs.split(",")))
    if a.stream:
        heard = 0.0
        for x in stream_audio(a.source):
            t = time.perf_counter()
            events = cap.feed(x)
            heard += len(x) / SAMPLE_RATE
            for e in events + (cap.flush() if a.seconds and heard >= a.seconds else []):
                if e.kind == "final":
                    print(f"[{e.start:7.1f}-{e.end:7.1f}] {e.text}   ({time.perf_counter() - t:.2f}s)", flush=True)
            if a.seconds and heard >= a.seconds:
                break
        return
    if not Path(a.source).exists():
        raise SystemExit(f"no such file: {a.source}")
    x = read_audio(a.source)
    events = cap.feed(x) + cap.flush()
    words = [w for e in events if e.kind == "final" for w in e.words]
    sys.stdout.write(FORMATS[a.format](to_lines(words)))


if __name__ == "__main__":
    main()

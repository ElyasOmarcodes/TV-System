"""Turns timed words into caption lines, and lines into SRT, VTT or text."""

from __future__ import annotations

from dataclasses import dataclass

from .align import Word


@dataclass
class Line:
    text: str
    start: float
    end: float


def to_lines(words: list[Word], max_chars=42, max_seconds=6.0, pause=0.6) -> list[Line]:
    """One line per breath: breaks at pauses, at ``max_chars`` and at ``max_seconds``."""
    out: list[Line] = []
    for w in words:
        cur = out[-1] if out else None
        if (cur is None or w.start - cur.end >= pause or len(cur.text) + 1 + len(w.text) > max_chars
                or w.end - cur.start > max_seconds):
            out.append(Line(w.text, w.start, w.end))
        else:
            cur.text += " " + w.text
            cur.end = w.end
    # A line needs time to be read, as far as the next one allows.
    for i, line in enumerate(out):
        room = out[i + 1].start if i + 1 < len(out) else line.end + 1.0
        line.end = max(line.end, min(room, line.start + 1.0, line.end + 1.0))
    return out


def _stamp(t: float, sep: str) -> str:
    ms = round(t * 1000)
    return f"{ms // 3600000:02d}:{ms // 60000 % 60:02d}:{ms // 1000 % 60:02d}{sep}{ms % 1000:03d}"


def to_srt(lines: list[Line]) -> str:
    return "\n".join(f"{i}\n{_stamp(l.start, ',')} --> {_stamp(l.end, ',')}\n{l.text}\n" for i, l in enumerate(lines, 1))


def to_vtt(lines: list[Line]) -> str:
    return "WEBVTT\n\n" + "\n".join(f"{_stamp(l.start, '.')} --> {_stamp(l.end, '.')}\n{l.text}\n" for l in lines)


def to_text(lines: list[Line]) -> str:
    return "\n".join(l.text for l in lines) + "\n"


FORMATS = {"srt": to_srt, "vtt": to_vtt, "txt": to_text}

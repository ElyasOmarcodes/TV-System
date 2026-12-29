"""Where a recording may be cut without cutting a word."""

from __future__ import annotations

import numpy as np

from . import SAMPLE_RATE


def pieces(x: np.ndarray, longest=20.0, shortest=8.0) -> list[tuple[int, int]]:
    """Cuts a recording in the middle of its quietest moments, so that no word is cut in two."""
    step = SAMPLE_RATE // 50
    n = len(x) // step
    power = np.square(x[: n * step]).reshape(n, step).mean(1) if n else np.zeros(0)
    # A pause is judged over a fifth of a second.
    power = np.convolve(power, np.ones(10) / 10, "same") if n >= 10 else power
    out, a = [], 0
    while len(x) - a > longest * SAMPLE_RATE:
        lo = a // step + int(shortest * 50)
        near = power[lo : a // step + int(longest * 50)]
        b = first = lo + int(np.argmin(near))
        while b + 1 < lo + len(near) and power[b + 1] <= 1.5 * power[first] + 1e-7:
            b += 1
        b = (first + b + 1) // 2 * step
        out.append((a, b))
        a = b
    return out + [(a, len(x))]

"""Makes clean speech sound like television, radio, phones and songs.

Open Pashto data is people reading sentences into their own phone or laptop.
The app hears something else: field reports, callers on a mobile line, a
presenter over a music bed, a nasheed in a hall. Each ``Scene`` below copies one
of these, so the model meets them in training instead of on air.

numpy only, no files needed. Real music and noise folders can be mixed in when
they exist (``AugmentConfig.music_dir`` / ``noise_dir``).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

SR = 16000


@dataclass
class AugmentConfig:
    # Chance of each scene; the rest stays clean.
    scenes: dict = field(
        default_factory=lambda: {
            "clean": 0.30,
            "phone": 0.17,
            "field": 0.17,
            "music": 0.18,
            "nasheed": 0.10,
            "radio": 0.08,
        }
    )
    speed: float = 0.08  # up to ±8 % tempo and pitch
    music_dir: str | None = None
    noise_dir: str | None = None


def one_after_the_other(x: np.ndarray, y: np.ndarray, rng) -> np.ndarray:
    """Two speakers in one clip: a presenter, then a report in another language."""
    def even(v):
        return v / (np.sqrt(np.mean(np.square(v, dtype=np.float64))) + 1e-9) * 0.05

    pause = np.zeros(int(rng.uniform(0, 0.4) * SR), np.float32)
    return np.concatenate([even(x), pause, even(y) * 10 ** (rng.uniform(-6, 6) / 20)]).astype(np.float32)


# ---------------------------------------------------------------- helpers
def _rms(x):
    return float(np.sqrt(np.mean(np.square(x, dtype=np.float64)) + 1e-12))


def mix(speech, other, snr_db):
    """Adds ``other`` at ``snr_db`` below the speech."""
    gain = _rms(speech) / _rms(other) * 10 ** (-snr_db / 20)
    return speech + gain * other


def band(x, lo, hi, soft=120.0):
    """Zero-phase band-pass with soft edges."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    g = 1 / (1 + np.exp(-(f - lo) / (soft / 4))) / (1 + np.exp((f - hi) / (soft / 4)))
    return np.fft.irfft(np.fft.rfft(x) * g, len(x))


def mulaw(x, bits=8):
    mu = 2**bits - 1
    y = np.sign(x) * np.log1p(mu * np.abs(x)) / np.log1p(mu)
    y = np.round((y + 1) / 2 * mu) / mu * 2 - 1
    return np.sign(y) * np.expm1(np.abs(y) * np.log1p(mu)) / mu


def colored_noise(n, rng, tilt):
    """Noise with a 1/f^tilt spectrum: 0 white, 1 street, 2 wind."""
    f = np.fft.rfftfreq(n, 1 / SR)
    s = rng.normal(size=len(f)) + 1j * rng.normal(size=len(f))
    return np.fft.irfft(s / np.maximum(f, 40) ** (tilt / 2), n)


def reverb(x, rng, seconds, wet):
    """Exponential-decay room response."""
    n = int(seconds * SR)
    ir = rng.normal(size=n) * np.exp(-6.9 * np.arange(n) / n)
    ir = band(ir, 100, 5000)
    size = len(x) + n
    tail = np.fft.irfft(np.fft.rfft(x, size) * np.fft.rfft(ir, size), size)[: len(x)]
    return x + wet * tail * _rms(x) / _rms(tail)


def change_speed(x, factor):
    n = max(1, int(len(x) / factor))
    return np.interp(np.linspace(0, len(x) - 1, n), np.arange(len(x)), x)


def synth_music(n, rng):
    """A simple bed: chord pads, a plucked line and a drum."""
    t = np.arange(n) / SR
    root = rng.uniform(110, 220)
    beat = rng.uniform(0.35, 0.8)
    scale = np.array([0, 1, 4, 5, 7, 8, 10, 12])  # Hijaz-like, common in the region
    out = np.zeros(n)
    k = 0
    while k * beat * 4 < t[-1] + 1e-9:
        s, e = int(k * beat * 4 * SR), min(n, int((k + 1) * beat * 4 * SR))
        if e <= s:
            break
        for step in rng.choice(scale[:5], 3, replace=False):
            f0 = root * 2 ** (step / 12)
            for h in range(1, 5):
                out[s:e] += np.sin(2 * np.pi * f0 * h * t[s:e] + rng.uniform(0, 6)) / h**1.5
        k += 1
    for b in range(int(t[-1] / (beat / 2)) + 1):
        s = int(b * beat / 2 * SR)
        m = min(n - s, int(0.4 * SR))
        if m <= 0:
            break
        tt = np.arange(m) / SR
        if rng.random() < 0.7:
            f0 = root * 2 * 2 ** (rng.choice(scale) / 12)
            out[s : s + m] += 1.5 * np.sin(2 * np.pi * f0 * tt) * np.exp(-8 * tt)
        if b % 2 == 0:
            out[s : s + m] += 2.5 * np.sin(2 * np.pi * 70 * tt * np.exp(-6 * tt)) * np.exp(-14 * tt)
    return out


def synth_choir(n, rng):
    """Wordless voices behind a nasheed: detuned hum with vowel formants."""
    t = np.arange(n) / SR
    out = np.zeros(n)
    f0 = rng.uniform(110, 200)
    notes = f0 * 2 ** (rng.choice([0, 1, 4, 5, 7], size=int(t[-1] / 1.2) + 2) / 12)
    contour = np.interp(t, np.arange(len(notes)) * 1.2, notes)
    for _ in range(5):
        ph = 2 * np.pi * np.cumsum(contour * rng.uniform(0.99, 1.01)) / SR
        ph += 0.15 * np.sin(2 * np.pi * rng.uniform(4.5, 6) * t + rng.uniform(0, 6))
        for h in range(1, 9):
            out += np.sin(h * ph) / h
    f = np.fft.rfftfreq(n, 1 / SR)
    g = sum(np.exp(-(((f - c) / w) ** 2)) for c, w in ((500, 150), (1000, 200), (2500, 400)))
    return np.fft.irfft(np.fft.rfft(out) * g, n)


# ---------------------------------------------------------------- scenes
class Augmenter:
    def __init__(self, cfg: AugmentConfig | None = None):
        self.cfg = cfg or AugmentConfig()
        self._music = self._scan(self.cfg.music_dir)
        self._noise = self._scan(self.cfg.noise_dir)

    @staticmethod
    def _scan(d):
        if not d:
            return []
        files = sorted(p for p in Path(d).rglob("*") if p.suffix.lower() in (".wav", ".flac", ".ogg", ".mp3"))
        if not files:
            raise FileNotFoundError(f"no audio files under {d}")
        return files

    @staticmethod
    def _from_files(files, n, rng):
        import soundfile as sf

        path = files[rng.integers(len(files))]
        info = sf.info(str(path))
        want = int(n * info.samplerate / SR) + 1
        start = int(rng.integers(max(1, info.frames - want)))
        x, sr = sf.read(str(path), start=start, frames=want, dtype="float32", always_2d=True)
        x = x.mean(1)
        x = np.interp(np.linspace(0, len(x) - 1, max(1, int(len(x) * SR / sr))), np.arange(len(x)), x)
        return np.resize(x, n)

    def music(self, n, rng):
        return self._from_files(self._music, n, rng) if self._music else synth_music(n, rng)

    def noise(self, n, rng):
        if self._noise and rng.random() < 0.8:
            return self._from_files(self._noise, n, rng)
        x = colored_noise(n, rng, rng.uniform(0.5, 2.0))
        # Wind and traffic come and go.
        slow = np.interp(np.arange(n), np.linspace(0, n, 12), rng.uniform(0.3, 1.0, 12))
        return x * slow

    def scene(self, x, name, rng):
        """Applies one named scene at a random, realistic strength."""
        n = len(x)
        if name == "clean":
            return x
        if name == "phone":  # caller on air: narrow band, companding, dropouts
            y = band(x, rng.uniform(200, 350), rng.uniform(3000, 3700))
            y = y / (np.abs(y).max() + 1e-9) * rng.uniform(0.4, 0.95)
            y = mulaw(y, int(rng.integers(5, 9)))
            y = mix(y, band(colored_noise(n, rng, 0.5), 250, 3500), rng.uniform(12, 30))
            for _ in range(rng.integers(0, 3)):  # lost packets, 20-60 ms
                s = int(rng.integers(max(1, n - 960)))
                y[s : s + int(rng.integers(320, 960))] *= 0.05
            return y
        if name == "field":  # reporter outdoors
            y = reverb(x, rng, rng.uniform(0.1, 0.4), rng.uniform(0.05, 0.3))
            return mix(y, self.noise(n, rng), rng.uniform(0, 18))
        if name == "music":  # speech over a bed
            return mix(x, self.music(n, rng), rng.uniform(0, 18))
        if name == "nasheed":  # hall echo and a choir under the voice
            y = reverb(x, rng, rng.uniform(0.6, 1.8), rng.uniform(0.2, 0.6))
            return mix(y, synth_choir(n, rng), rng.uniform(2, 15))
        if name == "radio":  # AM / short wave
            y = np.tanh(band(x, 100, rng.uniform(3500, 5500)) / (_rms(x) * rng.uniform(3, 6)))
            return mix(y, colored_noise(n, rng, 0.2), rng.uniform(8, 25))
        raise ValueError(f"unknown scene {name!r}")

    def __call__(self, x: np.ndarray, rng: np.random.Generator) -> np.ndarray:
        x = np.asarray(x, dtype=np.float64)
        if self.cfg.speed:
            x = change_speed(x, rng.uniform(1 - self.cfg.speed, 1 + self.cfg.speed))
        names = list(self.cfg.scenes)
        p = np.array([self.cfg.scenes[k] for k in names], dtype=float)
        y = self.scene(x, names[rng.choice(len(names), p=p / p.sum())], rng)
        peak = np.abs(y).max() + 1e-9
        return (y / peak * 10 ** (rng.uniform(-18, -1) / 20)).astype(np.float32)

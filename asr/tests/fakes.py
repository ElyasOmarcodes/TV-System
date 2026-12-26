"""A stand-in CTC model: every letter is one tone, so tests need no downloads."""

from types import SimpleNamespace

import numpy as np
import pytest

LETTERS = "ابتسلمنوهيپچښځ"
FRAME = 320  # 20 ms, as in the real model
LETTER_FRAMES = 4
GAP = 2


class Tokenizer:
    # 0 blank, 1 space, 2.. letters
    vocab = ["<pad>", " "] + list(LETTERS)

    def convert_ids_to_tokens(self, i):
        return self.vocab[i]

    def __call__(self, text, add_special_tokens=False):
        return {"input_ids": [self.vocab.index(c) for c in text]}


def freq(token_id):
    return 300 + 200 * token_id


def say(text, seconds_after=0.0):
    """Audio for ``text``: a tone per letter, short silences between."""
    out = []
    for c in text:
        t = np.arange(LETTER_FRAMES * FRAME) / 16000
        out += [0.3 * np.sin(2 * np.pi * freq(Tokenizer.vocab.index(c)) * t), np.zeros(GAP * FRAME)]
    out.append(np.zeros(int(seconds_after * 16000)))
    return np.concatenate(out).astype(np.float32)


class FakeCtc:
    langs = ("ps", "fa", "ar", "en")

    def __init__(self, confidence=12.0):
        self.confidence = confidence
        self.processor = SimpleNamespace(tokenizer=Tokenizer())
        self.model = SimpleNamespace(config=SimpleNamespace(blank_token_id=0))

    def logits(self, clips, langs=None):
        torch = pytest.importorskip("torch")

        frames = [max(1, len(x) // FRAME) for x in clips]
        out = torch.zeros(len(clips), max(frames), len(Tokenizer.vocab))
        for row, (x, n) in enumerate(zip(clips, frames)):
            for i in range(n):
                f = x[i * FRAME : (i + 1) * FRAME]
                k = 0
                if np.sqrt(np.mean(f**2)) > 0.05:
                    peak = np.argmax(np.abs(np.fft.rfft(f, 16000)))
                    k = int(np.clip(round((peak - 300) / 200), 1, len(Tokenizer.vocab) - 1))
                out[row, i, k] = self.confidence
        return out, frames

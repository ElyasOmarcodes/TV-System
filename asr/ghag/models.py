"""One interface over the open speech models we compare, train and serve."""

from __future__ import annotations

import numpy as np

from . import LANGS, SAMPLE_RATE
from .audio import lift
from .text import letters

WHISPER_LANG = {"ps": "pashto", "fa": "persian", "ar": "arabic", "en": "english"}


def pick_device(device: str | None = None) -> str:
    import torch

    return device or ("cuda" if torch.cuda.is_available() else "cpu")


class CtcModel:
    """omniASR-CTC models: the base ones and our own.

    The base model knows 1,600 languages and, on songs and noise, drifts into
    the wrong script. ``langs`` limits it to the letters of those languages.
    """

    def __init__(self, path: str, device=None, langs=LANGS):
        import torch
        from transformers import AutoModelForCTC, AutoProcessor

        self.torch, self.device, self.path = torch, pick_device(device), path
        self.processor = AutoProcessor.from_pretrained(path)
        dtype = torch.float16 if self.device.startswith("cuda") else torch.float32
        self.model = AutoModelForCTC.from_pretrained(path, dtype=dtype).to(self.device).eval()
        self.tokens = self.processor.tokenizer.convert_ids_to_tokens(list(range(self.model.config.vocab_size)))
        self.langs, self._banned = tuple(langs), {}
        self.banned(self.langs)

    def banned(self, langs: tuple[str, ...]):
        """True for every token that none of ``langs`` is written with."""
        if langs not in self._banned:
            ok, blank = letters(langs), self.model.config.blank_token_id
            row = [i != blank and t != " " and t not in ok for i, t in enumerate(self.tokens)]
            if sum(row) > len(row) - 1 - len(ok) // 2:
                raise ValueError(f"{self.path} does not know the letters of {langs}")
            self._banned[langs] = self.torch.tensor(row, device=self.device)
        return self._banned[langs]

    def shrink(self):
        """Eight-bit numbers in the big layers: almost twice as fast on a processor, no worse in our tests."""
        self.model = self.torch.ao.quantization.quantize_dynamic(self.model, {self.torch.nn.Linear}, dtype=self.torch.qint8)
        return self

    def logits(self, clips: list[np.ndarray], langs=None):
        """(batch, frames, vocab) scores and the number of real frames per clip."""
        x = self.processor([lift(c) for c in clips], sampling_rate=SAMPLE_RATE, return_tensors="pt", padding=True)
        x = {k: v.to(self.device, self.model.dtype) if v.is_floating_point() else v.to(self.device) for k, v in x.items()}
        with self.torch.inference_mode():
            out = self.model(**x).logits
        out = out.float().masked_fill(self.banned(tuple(langs or self.langs)), -1e4)
        longest = max(map(len, clips))
        frames = [max(1, round(out.shape[1] * len(c) / longest)) for c in clips]
        return out, frames

    def transcribe(self, clips, langs=None, memory=None) -> list[str]:
        logits, frames = self.logits(clips)
        ids = logits.argmax(-1).cpu()
        texts = [self.decode(row[:n].tolist()) for row, n in zip(ids, frames)]
        if memory:
            from .hear import letters_heard, remember, turns

            for k, (row, n) in enumerate(zip(logits, frames)):
                heard = letters_heard(self, row[:n])
                parts = turns(heard, memory, self.langs)
                if len(parts) > 1 or parts[0][2] in ("ps", "fa"):
                    texts[k] = " ".join(remember(heard.part(a, b), memory, lang)[0] if lang in ("ps", "fa")
                                        else self.decode(row[a:b].argmax(-1).tolist()) for a, b, lang in parts)
        return texts

    def decode(self, ids: list[int]) -> str:
        return self.processor.tokenizer.decode(ids, skip_special_tokens=True).strip()


class WhisperModel:
    def __init__(self, path: str, device=None):
        import torch
        from transformers import WhisperForConditionalGeneration, WhisperProcessor

        self.torch, self.device = torch, pick_device(device)
        self.processor = WhisperProcessor.from_pretrained(path)
        dtype = torch.float16 if self.device.startswith("cuda") else torch.float32
        self.model = WhisperForConditionalGeneration.from_pretrained(path, dtype=dtype).to(self.device).eval()

    def transcribe(self, clips, langs=None):
        langs = langs or ["ps"] * len(clips)
        out = [""] * len(clips)
        for lang in set(langs):
            idx = [i for i, l in enumerate(langs) if l == lang]
            x = self.processor([clips[i] for i in idx], sampling_rate=SAMPLE_RATE, return_tensors="pt", return_attention_mask=True)
            with self.torch.inference_mode():
                ids = self.model.generate(
                    x.input_features.to(self.device, self.model.dtype), attention_mask=x.attention_mask.to(self.device),
                    language=WHISPER_LANG[lang], task="transcribe", max_new_tokens=220)
            for i, t in zip(idx, self.processor.batch_decode(ids, skip_special_tokens=True)):
                out[i] = t
        return out


class SeamlessModel:
    """Meta's SeamlessM4T, only to be compared with: its licence does not allow use in trade."""

    LANG = {"ps": "pbt", "fa": "pes", "ar": "arb", "en": "eng"}

    def __init__(self, path: str, device=None):
        import torch
        from transformers import AutoFeatureExtractor, AutoTokenizer, SeamlessM4Tv2ForSpeechToText

        self.torch, self.device = torch, pick_device(device)
        self.hear, self.tokenizer = AutoFeatureExtractor.from_pretrained(path), AutoTokenizer.from_pretrained(path)
        dtype = torch.float16 if self.device.startswith("cuda") else torch.float32
        self.model = SeamlessM4Tv2ForSpeechToText.from_pretrained(path, dtype=dtype).to(self.device).eval()

    def transcribe(self, clips, langs=None):
        langs = langs or ["ps"] * len(clips)
        out = [""] * len(clips)
        for lang in set(langs):
            idx = [i for i, l in enumerate(langs) if l == lang]
            x = self.hear([clips[i] for i in idx], sampling_rate=SAMPLE_RATE, return_tensors="pt")
            with self.torch.inference_mode():
                ids = self.model.generate(x["input_features"].to(self.device, self.model.dtype),
                                          attention_mask=x["attention_mask"].to(self.device), tgt_lang=self.LANG[lang], max_new_tokens=220)
            for i, t in zip(idx, self.tokenizer.batch_decode(ids, skip_special_tokens=True)):
                out[i] = t
        return out


KINDS = {"ctc": CtcModel, "whisper": WhisperModel, "seamless": SeamlessModel}


def load(spec: str, device=None, langs=LANGS):
    """``kind:path``, or a path alone for a CTC model."""
    kind, sep, path = spec.partition(":")
    if not sep or kind not in KINDS:
        kind, path = "ctc", spec
    return CtcModel(path, device, langs) if kind == "ctc" else KINDS[kind](path, device)

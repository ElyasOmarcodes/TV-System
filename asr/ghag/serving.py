"""What the two Spaces, of the model and of the class, do alike."""

from __future__ import annotations

import os
import threading
from pathlib import Path

import torch

from .models import CtcModel

FIRST = os.getenv("FIRST_MODEL", "hf-audio/omniasr-ctc-1b-v2")  # what ours began as; it writes Arabic, English and Kabul's Dari


def cores() -> int:
    """Processors this container may use; ``os.cpu_count`` counts those of the whole machine."""
    if given := os.getenv("CPU_CORES"):
        return max(1, int(float(given)))
    try:
        most, period = Path("/sys/fs/cgroup/cpu.max").read_text().split()
        return max(1, int(most) // int(period))
    except (OSError, ValueError):
        return len(os.sched_getaffinity(0))


def model_folder(repo: str) -> str:
    """The model is mounted into the Space; without that it is fetched, which needs a token."""
    mounted = Path(os.getenv("MODEL_DIR", "/model"))
    if (mounted / "config.json").exists():
        return str(mounted)
    from huggingface_hub import snapshot_download

    return os.path.join(snapshot_download(repo, allow_patterns=["best/*"]), "best")


TURN = threading.Lock()


def in_turn(model):
    """Clips take turns on the processor, and slip in between the pieces of a long recording."""
    logits = model.logits

    def one(*args):
        with TURN:
            return logits(*args)

    model.logits = one
    return model


def first_models():
    """The untouched model for the processor and the GPU. Without it ours writes all four languages."""
    from huggingface_hub import snapshot_download

    try:
        folder = snapshot_download(FIRST, allow_patterns=["*.json", "*.safetensors", "*.txt", "*.model"])
        return in_turn(CtcModel(folder, "cpu").shrink()), CtcModel(folder, "cuda") if torch.cuda.is_available() else None
    except Exception as e:
        print("Arabic and English stay with our model:", type(e).__name__, e, flush=True)
        return None, None

"""سمّاع's class on Hugging Face: where the app sends what people teach. See ``ghag/classroom.py``.

This Space is public, because the people who teach have no account here. It gives nothing to anybody without the
owner's token or a code of the owner. Mounted into it are, from the owner's private storage:

    /data    the class itself (a bucket, the only place that is written to)
    /ghag    the trained model, and the mark of who trains it now
    /radio   recordings of radio, for people to correct
"""

from __future__ import annotations

import spaces  # before torch, or a free GPU cannot be used

import os

import gradio as gr
import numpy as np
import torch
import uvicorn
from fastapi import FastAPI

from ghag import SAMPLE_RATE
from ghag.align import follow
from ghag.classroom import Room, asks_hub, owner_name
from ghag.door import door
from ghag.hear import write
from ghag.models import CtcModel
from ghag.serving import cores, first_models, in_turn, model_folder
from ghag.words import memories

GPU_FROM = 30  # seconds; a person waits for this

torch.set_num_threads(cores())
FOLDER = model_folder(os.getenv("MODEL_REPO", ""))
small = in_turn(CtcModel(FOLDER, "cpu").shrink())
big = CtcModel(FOLDER, "cuda") if torch.cuda.is_available() else None
small_first, big_first = first_models()
WORDS = memories()


def gpu_seconds(sound, langs) -> int:
    return 15 + len(sound) // SAMPLE_RATE // 60


@spaces.GPU(duration=gpu_seconds)
def write_on_gpu(sound: np.ndarray, langs):
    return write(big, sound.astype(np.float32) / 32768, langs, batch=8, memory=WORDS, others=big_first)


def write_down(x: np.ndarray, langs, tick):
    if big is not None and len(x) > GPU_FROM * SAMPLE_RATE:
        try:
            return write_on_gpu((x.clip(-1, 1) * 32767).astype(np.int16), langs)
        except Exception as e:  # none is free, or today's minutes are used up
            print("GPU:", type(e).__name__, e, flush=True)
    return write(small, x, langs, tick=tick, memory=WORDS, others=small_first)


def folder(name: str, default: str) -> str | None:
    path = os.getenv(name, default)
    return path if os.path.isdir(path) else None


HOST = os.getenv("SPACE_HOST", "").split(",")[0]
OWNER = owner_name()
room = Room(os.getenv("CLASS_DIR", "/data"), write_down, OWNER, asks_hub(OWNER), radio=folder("RADIO_DIR", "/radio"),
            runs=folder("RUNS_DIR", "/ghag"), host=HOST, follow=lambda x, words, lang: follow(small, x, words, lang))

with gr.Blocks(title="د سمّاع ښوونځی") as page:
    gr.Markdown("""# د سمّاع ښوونځی

دلته خلک سمّاع ته پښتو، دري، عربي او انګلیسي ښوي. دا سرور یوازې د «سمّاع ښوونځی» پروګرام لپاره دی:

1. پروګرام پرانیزئ او **زه بلل شوی یم** ټک کړئ.
2. هغه بلنه ولیکئ چې مدیر درکړی دی.""", rtl=True)

app = gr.mount_gradio_app(door(FastAPI(), room), page, path="/", ssr_mode=False)

if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=7860)

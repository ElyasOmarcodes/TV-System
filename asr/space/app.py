"""سمّاع on Hugging Face: a page to try the model, and the address the app sends sound to.

    POST /caption?langs=ps,fa     body: up to a minute of sound (FLAC, WAV, MP3, OGG)
      -> {"text", "words": [[word, start, end, sureness], ...], "seconds", "took"}
    GET  /about
      -> {"name", "model", "langs", "cores", "speed"}

A private Space wants ``Authorization: Bearer <read token>`` with both.

Clips are written on the processor: the eight-bit model is fast enough there, a clip never waits
in the queue for a free GPU, and the day's few GPU minutes stay for whole recordings.
"""

from __future__ import annotations

import spaces  # before torch, or a free GPU cannot be used

import json
import os
import subprocess
import tempfile
import threading
import time
from pathlib import Path
from urllib.parse import urlparse

import gradio as gr
import numpy as np
import soundfile as sf
import torch
import uvicorn
from fastapi import FastAPI, Request
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import JSONResponse

from ghag import LANGS, SAMPLE_RATE
from ghag.audio import read_audio
from ghag.captions import to_lines, to_srt, to_text
from ghag.hear import write
from ghag.models import CtcModel
from ghag.words import memories

REPO = os.getenv("MODEL_REPO", "")
FIRST = os.getenv("FIRST_MODEL", "hf-audio/omniasr-ctc-1b-v2")  # what ours began as; it writes Arabic and English
LONGEST = 60  # seconds in one request
GPU_FROM = 60  # recordings longer than this are worth a GPU


def cores() -> int:
    """Processors this container may use; ``os.cpu_count`` counts those of the whole machine."""
    if given := os.getenv("CPU_CORES"):
        return max(1, int(float(given)))
    try:
        most, period = Path("/sys/fs/cgroup/cpu.max").read_text().split()
        return max(1, int(most) // int(period))
    except (OSError, ValueError):
        return len(os.sched_getaffinity(0))


def model_folder() -> str:
    """The model is mounted into the Space; without that it is fetched, which needs a token."""
    mounted = Path(os.getenv("MODEL_DIR", "/model"))
    if (mounted / "config.json").exists():
        return str(mounted)
    from huggingface_hub import snapshot_download

    return os.path.join(snapshot_download(REPO, allow_patterns=["best/*"]), "best")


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


CORES = cores()
torch.set_num_threads(CORES)
FOLDER = model_folder()
small = in_turn(CtcModel(FOLDER, "cpu").shrink())
big = CtcModel(FOLDER, "cuda") if torch.cuda.is_available() else None
small_first, big_first = first_models()
WORDS = memories()  # half a billion words of Pashto and a collection of Dari, counted: which word follows which


def speed() -> float:
    """Seconds of work for one second of sound."""
    x = np.random.default_rng(0).normal(0, 0.05, 6 * SAMPLE_RATE).astype(np.float32)
    small.logits([x])
    t = time.perf_counter()
    small.logits([x])
    return (time.perf_counter() - t) / 6


SPEED = speed()
print(f"سمّاع: {CORES} cores, {SPEED:.2f} s of work per second of sound, GPU for long recordings: {big is not None}", flush=True)


def gpu_seconds(sound, langs) -> int:
    return 15 + len(sound) // SAMPLE_RATE // 60


@spaces.GPU(duration=gpu_seconds)
def write_on_gpu(sound: np.ndarray, langs):
    return write(big, sound.astype(np.float32) / 32768, langs, batch=8, memory=WORDS, others=big_first)


def write_recording(x: np.ndarray, langs, tick=None):
    """Words, and where they were written."""
    if big is not None and len(x) > GPU_FROM * SAMPLE_RATE:
        try:
            return write_on_gpu((x.clip(-1, 1) * 32767).astype(np.int16), langs), "GPU"
        except Exception as e:  # none is free, or today's minutes are used up
            print("GPU:", e, flush=True)
    return write(small, x, langs, tick=tick, memory=WORDS, others=small_first), "CPU"


# ---- the address for the app ----

app = FastAPI()


@app.get("/about")
def about():
    return dict(name="sammaa", model=REPO, first=FIRST if small_first else None, langs=LANGS, cores=CORES, speed=round(SPEED, 3))


@app.post("/caption")
async def caption(request: Request, langs: str = ",".join(LANGS)):
    want = tuple(l for l in LANGS if l in langs.split(","))
    if not want:
        return JSONResponse(dict(error=f"langs: one or more of {','.join(LANGS)}"), 400)
    try:
        x = await run_in_threadpool(read_audio, await request.body())
    except sf.LibsndfileError:
        return JSONResponse(dict(error="not a sound file"), 400)
    if len(x) > LONGEST * SAMPLE_RATE:
        return JSONResponse(dict(error=f"longer than {LONGEST} seconds"), 413)
    t = time.perf_counter()
    words = await run_in_threadpool(write, small, x, want, memory=WORDS, others=small_first)
    return dict(text=" ".join(w.text for w in words), words=[[w.text, round(w.start, 2), round(w.end, 2), round(w.prob, 2)] for w in words],
                seconds=round(len(x) / SAMPLE_RATE, 2), took=round(time.perf_counter() - t, 2))


# ---- the page ----

TONGUES = [("پخپله یې وپېژنه", "ps,fa,ar,en"), ("پښتو او دري", "ps,fa"), ("عربي", "ar"), ("انګلیسي", "en")]


def stations() -> dict[str, tuple[str, str]]:
    """The app's channels a Space can reach: only the ports 80, 443 and 8080 are open."""
    try:
        channels = json.loads(Path(__file__).with_name("channels.json").read_text(encoding="utf-8"))["channels"]
    except OSError:
        return {}
    out = {}
    for c in sorted(channels, key=lambda c: (c["kind"] == "tv", c["langs"][0] != "ps")):
        url = next((s["url"] for s in c.get("sources", []) if s["url"].startswith("https") and urlparse(s["url"]).port in (None, 443, 8080)), None)
        if url and set(c["langs"]) & {"ps", "fa"}:
            out[c["id"]] = (c["name"], url)
    return out


STATIONS = stations()


def show(x: np.ndarray, langs: str, tick=None):
    t = time.perf_counter()
    words, where = write_recording(x, langs.split(","), tick)
    took = time.perf_counter() - t
    if not words:
        return "", "په دې غږ کې مې خبرې ونه موندلې.", gr.update(visible=False)
    srt = Path(tempfile.mkdtemp()) / "sammaa.srt"
    srt.write_text(to_srt(to_lines(words)), encoding="utf-8")
    note = f"{len(x) / SAMPLE_RATE:.0f} ثانیې غږ په {took:.1f} ثانیو کې ولیکل شو ({where})."
    return to_text(to_lines(words, max_chars=90, max_seconds=15)).strip(), note, gr.update(value=str(srt), visible=True)


def from_file(path: str | None, langs: str, progress=gr.Progress()):
    if not path:
        raise gr.Error("لومړی غږ ثبت کړئ یا یو فایل راواخلئ.", title="غږ نشته")
    try:
        x = read_audio(path)
    except RuntimeError:
        raise gr.Error("دا فایل د غږ یا ویډیو نه دی.", title="فایل نه لوستل کېږي")
    return show(x, langs, lambda done: progress(done, desc="لیکم یې"))


def from_station(name: str, langs: str, seconds: int = 20):
    if name not in STATIONS:
        raise gr.Error("یو سټېشن وټاکئ.", title="سټېشن نشته")
    cmd = ["ffmpeg", "-nostdin", "-v", "error", "-rw_timeout", "15000000", "-i", STATIONS[name][1], "-t", str(seconds),
           "-vn", "-ac", "1", "-ar", str(SAMPLE_RATE), "-f", "s16le", "-"]
    try:
        heard = subprocess.run(cmd, capture_output=True, timeout=seconds + 40).stdout
    except subprocess.TimeoutExpired:
        heard = b""
    pcm = np.frombuffer(heard[: len(heard) // 2 * 2], "<i2")
    if len(pcm) < SAMPLE_RATE:
        raise gr.Error("دا سټېشن اوس غږ نه ورکوي. بل یو وازمویئ.", title="غږ رانغی")
    return (SAMPLE_RATE, pcm), *show(pcm.astype(np.float32) / 32768, langs)


HOST = os.getenv("SPACE_HOST", "localhost:7860").split(",")[0]
CSS = """
.gradio-container, .gradio-container .block:not(.ltr) {direction: rtl !important}
.ltr input {direction: rtl; text-align: right; padding-right: 1.6rem !important}
input[type=radio] {margin-left: .5rem}
textarea {font-size: 1.15rem !important; line-height: 2 !important}
"""

with gr.Blocks(title="سمّاع") as page:
    gr.Markdown("# سمّاع\nپښتو، دري، عربي او انګلیسي غږ په لیکلي متن اړوي، او پخپله پېژني چې کومه ژبه ده.", rtl=True)
    with gr.Tab("خپل غږ"):
        sound = gr.Audio(sources=["upload", "microphone"], type="filepath", label="د غږ یا ویډیو فایل راواخلئ، یا غږ ثبت کړئ", elem_classes="ltr")
        if (sample := Path(__file__).with_name("sample.flac")).exists():
            gr.Examples([[str(sample)]], [sound], label="یا دا بېلګه", example_labels=["د یوې پښتو جملې غږ"])
        tongue = gr.Radio(TONGUES, value="ps,fa,ar,en", label="ژبه")
        go = gr.Button("ولیکه", variant="primary")
        out = [gr.Textbox(label="متن", rtl=True, lines=4, max_lines=20), gr.Markdown(rtl=True), gr.File(label="د کپشن فایل (SRT)", visible=False, elem_classes="ltr")]
        go.click(from_file, [sound, tongue], out, api_name="write")
    if STATIONS:
        with gr.Tab("ژوندۍ خپرونې"):
            station = gr.Dropdown([(name, k) for k, (name, _) in STATIONS.items()], value=next(iter(STATIONS)), label="راډیو یا تلویزیون", elem_classes="ltr")
            tongue2 = gr.Radio(TONGUES, value="ps,fa,ar,en", label="ژبه")
            listen = gr.Button("شل ثانیې یې واوره او ویې لیکه", variant="primary")
            heard = gr.Audio(label="هغه څه چې واورېدل شول", interactive=False, elem_classes="ltr")
            out2 = [gr.Textbox(label="متن", rtl=True, lines=4, max_lines=20), gr.Markdown(rtl=True), gr.File(label="د کپشن فایل (SRT)", visible=False, elem_classes="ltr")]
            listen.click(from_station, [station, tongue2], [heard, *out2], api_name="listen")
    with gr.Tab("د اپ لپاره"):
        gr.Markdown(f"""د «غږلیک» اپ دې موډل ته غږ په دې پته لېږي:

### `https://{HOST}`

1. په [دې پاڼه](https://huggingface.co/settings/tokens/new?tokenType=read) کې یو ټوکن جوړ کړئ. ډول یې باید **Read** وي.
2. په اپ کې **تنظیمات**، بیا **کیلي او ماډلونه** پرانیزئ، او **سمّاع** وټاکئ.
3. ټوکن هلته ولیکئ او **ونښلوئ او وازمویئ** ووهئ. اپ دا پته پخپله مومي.

خپل د **Write** ټوکن هېڅکله په اپ کې مه ږدئ.

د دې ماشین چټکتیا: د یوې ثانیې غږ لپاره {SPEED:.2f} ثانیې کار ({CORES} پروسیسرونه).""", rtl=True)

app = gr.mount_gradio_app(app, page, path="/", css=CSS, ssr_mode=False, footer_links=["api"])

if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=7860)

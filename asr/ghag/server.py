"""WebSocket caption server, one connection per channel.

    python -m ghag.server --model out/ps-1b/best --port 8765

Client -> server: binary frames of 16 kHz mono 16-bit little-endian PCM, or the text
    {"type": "end_turn"}   finish the current turn now
Server -> client, JSON text:
    {"type": "ready"}
    {"type": "interim", "text", "start", "end"}   replaces the previous interim
    {"type": "final",   "text", "start", "end"}
    {"type": "error",   "message"}

These match InterimText / FinalText of the radio app (lib/captions/engines/engine.dart on its branch).
Set GHAG_TOKEN to require ``?token=...`` in the address.
"""

from __future__ import annotations

import argparse
import asyncio
import hmac
import json
import os
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import parse_qs, urlparse

import numpy as np

from .live import LiveCaptioner


async def handle(ws, model, pool, token=None):
    if token:
        given = parse_qs(urlparse(ws.request.path).query).get("token", [""])[0]
        if not hmac.compare_digest(given.encode(), token.encode()):
            await ws.close(4401, "bad token")
            return
    cap, loop = LiveCaptioner(model), asyncio.get_running_loop()

    async def send(events):
        for e in events:
            await ws.send(json.dumps(dict(type=e.kind, text=e.text, start=round(e.start, 2), end=round(e.end, 2)), ensure_ascii=False))

    await ws.send('{"type": "ready"}')
    async for msg in ws:
        if isinstance(msg, bytes):
            if len(msg) % 2:
                await ws.send(json.dumps(dict(type="error", message="audio must be 16-bit samples")))
                continue
            pcm = np.frombuffer(msg, "<i2").astype(np.float32) / 32768
            # One model, one worker thread: channels take turns instead of fighting for the GPU.
            await send(await loop.run_in_executor(pool, cap.feed, pcm))
            continue
        try:
            kind = json.loads(msg).get("type")
        except (ValueError, AttributeError):
            kind = None
        if kind == "end_turn":
            await send(await loop.run_in_executor(pool, cap.flush))
        else:
            await ws.send(json.dumps(dict(type="error", message="unknown message")))


async def serve(model, host, port, token=None, ready=None):
    from websockets.asyncio.server import serve as ws_serve

    with ThreadPoolExecutor(1) as pool:
        async with ws_serve(lambda ws: handle(ws, model, pool, token), host, port, max_size=2**20) as s:
            print(f"captions on ws://{host}:{s.sockets[0].getsockname()[1]}", flush=True)
            if ready is not None:
                ready.set_result(s.sockets[0].getsockname()[1])
            await asyncio.get_running_loop().create_future()


def main(argv=None):
    from .models import CtcModel

    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--model", required=True)
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=8765)
    p.add_argument("--langs", default="ps,fa,ar,en", help="languages on this channel; fewer is safer on songs")
    p.add_argument("--device")
    a = p.parse_args(argv)
    try:
        asyncio.run(serve(CtcModel(a.model, a.device, a.langs.split(",")), a.host, a.port, os.environ.get("GHAG_TOKEN")))
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

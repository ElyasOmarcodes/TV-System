"""Meta's omniASR-CTC-3B-v2 as a folder that ``transformers`` opens.

    python -m ghag.bigbase OUT --like FOLDER_OF_THE_1B

The three-billion model is only published as one 12 GB file of PyTorch's old
kind. Its numbers are fetched one array at a time and kept in half precision,
so 6 GB of disk are enough. Nothing in the file is run: only the few words
that describe arrays are understood.
"""

from __future__ import annotations

import argparse
import collections
import io
import json
import pickle
import re
import struct
import time
import urllib.request
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

URL = "https://dl.fbaipublicfiles.com/mms/omniASR-CTC-3B-v2.pt"
TOWER = "model.audio_tower."
NAMES = {
    r"^encoder_frontend\.feature_extractor\.layers\.": TOWER + "subsampling.conv_layers.",
    r"^encoder_frontend\.post_extract_layer_norm\.": TOWER + "subsampling.layer_norm.",
    r"^encoder_frontend\.model_dim_proj\.": TOWER + "subsampling.projection.",
    r"^encoder_frontend\.pos_encoder\.conv\.": TOWER + "encode_positions.conv.",
    r"^encoder\.layer_norm\.": TOWER + "layer_norm.",
    r"^encoder\.layers\.(\d+)\.self_attn_layer_norm\.": TOWER + r"layers.\1.layer_norm.",
    r"^encoder\.layers\.(\d+)\.self_attn\.output_proj\.": TOWER + r"layers.\1.attention.out_proj.",
    r"^encoder\.layers\.(\d+)\.self_attn\.": TOWER + r"layers.\1.attention.",
    r"^encoder\.layers\.(\d+)\.ffn_layer_norm\.": TOWER + r"layers.\1.final_layer_norm.",
    r"^encoder\.layers\.(\d+)\.ffn\.inner_proj\.": TOWER + r"layers.\1.feed_forward.intermediate_dense.",
    r"^encoder\.layers\.(\d+)\.ffn\.output_proj\.": TOWER + r"layers.\1.feed_forward.output_dense.",
    r"^final_proj\.": "ctc_head.",
}


def rename(name: str) -> str:
    for old, new in NAMES.items():
        got, n = re.subn(old, new, name)
        if n:
            return got
    raise KeyError(name)


class Web(io.RawIOBase):
    """A file on the web, read in parts."""

    def __init__(self, url: str):
        self.url, self.at = url, 0
        with urllib.request.urlopen(urllib.request.Request(url, method="HEAD"), timeout=60) as r:
            self.size = int(r.headers["Content-Length"])

    seekable = readable = lambda self: True

    def tell(self):
        return self.at

    def seek(self, to, whence=0):
        self.at = [to, self.at + to, self.size + to][whence]
        return self.at

    def readinto(self, b):
        d = self.part(self.at, min(len(b), self.size - self.at))
        b[: len(d)] = d
        self.at += len(d)
        return len(d)

    def part(self, start: int, n: int) -> bytes:
        for k in range(6):
            if n <= 0:
                return b""
            try:
                ask = urllib.request.Request(self.url, headers={"Range": f"bytes={start}-{start + n - 1}"})
                with urllib.request.urlopen(ask, timeout=120) as r:
                    d = r.read()
                if r.status == 206 and len(d) == n:
                    return d
            except OSError as e:
                print(f"asking again: {e}", flush=True)
            time.sleep(2**k)
        raise OSError(f"{self.url} does not give bytes {start} to {start + n}")


class _Arrays(pickle.Unpickler):
    """Knows nothing but descriptions of arrays."""

    def persistent_load(self, pid):
        return dict(kind=pid[1], key=pid[2])

    def find_class(self, module, name):
        if (module, name) == ("collections", "OrderedDict"):
            return collections.OrderedDict
        if module == "torch" and name == "FloatStorage":
            return name
        if (module, name) == ("torch._utils", "_rebuild_tensor_v2"):
            return lambda storage, offset, size, stride, *_: dict(storage, offset=offset, size=tuple(size), stride=tuple(stride))
        raise pickle.UnpicklingError(f"{module}.{name} has no place in a checkpoint")


def fetch(web: Web, workers: int = 8):
    """Yields (name, float32 array)."""
    z = zipfile.ZipFile(io.BufferedReader(web, 1 << 20))
    listing = next(n for n in z.namelist() if n.endswith("data.pkl"))
    arrays = {k: v for k, v in _Arrays(io.BytesIO(z.read(listing))).load()["model"].items() if isinstance(v, dict) and "key" in v}

    def one(item):
        name, a = item
        info = z.getinfo(f"{listing[:-8]}data/{a['key']}")
        steps = np.cumprod([1, *a["size"][:0:-1]])[::-1] if a["size"] else []
        if info.compress_type or a["kind"] != "FloatStorage" or tuple(steps) != a["stride"]:
            raise ValueError(f"{name} is not kept as expected")
        head = web.part(info.header_offset, 30)
        start = info.header_offset + 30 + sum(struct.unpack("<HH", head[26:30])) + 4 * a["offset"]
        return name, np.frombuffer(web.part(start, 4 * int(np.prod(a["size"]))), "<f4").reshape(a["size"])

    items = list(arrays.items())
    with ThreadPoolExecutor(workers) as pool:
        for i in range(0, len(items), 4 * workers):
            yield from pool.map(one, items[i : i + 4 * workers])


def make(out: Path, like: Path, url: str = URL) -> Path:
    from safetensors.numpy import save_file

    from .jaxmodel import SIDE_FILES

    out.mkdir(parents=True, exist_ok=True)
    norm, part, index, n = {}, {}, {}, 0
    began = time.time()

    def write():
        nonlocal part, n
        if part:
            file = f"part-{n:02}.safetensors"
            save_file(part, str(out / file), metadata={"format": "pt"})
            index.update(dict.fromkeys(part, file))
            part, n = {}, n + 1
            print(f"{len(index)} arrays after {time.time() - began:.0f} s", flush=True)

    layers = 0
    for name, a in fetch(Web(url)):
        if name.endswith((".weight_g", ".weight_v")):
            norm[name[-1]] = a
            continue
        name = rename(name)
        if m := re.search(r"\.layers\.(\d+)\.", name):
            layers = max(layers, int(m[1]) + 1)
        part[name] = np.ascontiguousarray(a.astype(np.float16))
        if sum(v.nbytes for v in part.values()) > 1.5e9:
            write()
    v = norm["v"].astype(np.float64)
    whole = norm["g"] * v / np.sqrt(np.square(v).sum((0, 1), keepdims=True))
    width = len(whole)
    part[TOWER + "encode_positions.conv.weight"] = np.ascontiguousarray(whole.astype(np.float16))
    write()
    (out / "model.safetensors.index.json").write_text(json.dumps(dict(metadata={}, weight_map=index)))
    for f in SIDE_FILES:
        if (like / f).exists():
            (out / f).write_bytes((like / f).read_bytes())
    config = json.loads((like / "config.json").read_text())
    config["audio_config"] |= dict(hidden_size=width, intermediate_size=4 * width, num_hidden_layers=layers)
    config["dtype"] = "float16"
    (out / "config.json").write_text(json.dumps(config, indent=1))
    return out


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("out", type=Path)
    p.add_argument("--like", type=Path, required=True, help="folder of the 1B model, for its letters and settings")
    a = p.parse_args(argv)
    print(make(a.out, a.like), "is ready")


if __name__ == "__main__":
    main()

"""omniASR-CTC written in JAX, so that it can be trained on Kaggle's free TPU.

The same weights and the same numbers as the PyTorch model in ``transformers``
(tests/test_jax.py compares them); only the machine differs. A TPU v5e-8 has
some twelve times the arithmetic of two T4s.

Weights are one flat dict with the names of the checkpoint. The encoder layers
are stacked: ``layers.attention.q_proj.weight`` holds all of them, layer first.
"""

from __future__ import annotations

import json
import re
import shutil
from pathlib import Path

import jax
import jax.numpy as jnp
import numpy as np
from jax import lax

TOWER = "model.audio_tower."
_LAYER = re.compile(rf"^{re.escape(TOWER)}layers\.(\d+)\.(.+)$")
# Files a checkpoint needs besides its weights.
SIDE_FILES = ("config.json", "processor_config.json", "preprocessor_config.json", "tokenizer.json",
              "tokenizer_config.json", "vocab.json", "special_tokens_map.json", "added_tokens.json")


# ---------------------------------------------------------------- weights
def load_params(path) -> dict:
    """The weights of a checkpoint folder as float32 numpy arrays."""
    from safetensors import safe_open

    flat = {}
    files = sorted(Path(path).glob("*.safetensors"))
    if not files:
        raise FileNotFoundError(f"no .safetensors in {path}")
    for f in files:
        with safe_open(str(f), "numpy") as s:
            for k in s.keys():
                flat[k] = s.get_tensor(k)
    return stack(flat)


def stack(flat: dict) -> dict:
    out, layers = {}, {}
    for k, v in flat.items():
        m = _LAYER.match(k)
        if m:
            layers.setdefault(m[2], {})[int(m[1])] = v
        else:
            out[k.removeprefix(TOWER)] = np.asarray(v, np.float32)
    for name, by in layers.items():
        a = np.empty((len(by), *by[0].shape), np.float32)
        for i in range(len(by)):
            a[i] = by[i]
        out[f"layers.{name}"] = a
    return out


def unstack(params: dict, dtype=np.float16) -> dict:
    out = {}
    for k, v in params.items():
        v = np.asarray(v)
        if k.startswith("layers."):
            for i in range(len(v)):
                out[f"{TOWER}layers.{i}.{k[7:]}"] = v[i].astype(dtype)
        else:
            out[k if k.startswith("ctc_head") else TOWER + k] = v.astype(dtype)
    return out


def save_params(params: dict, base, dst, dtype=np.float16) -> None:
    """Writes a checkpoint that ``transformers`` opens, beside ``base``'s other files."""
    from safetensors.numpy import save_file

    dst = Path(dst)
    dst.mkdir(parents=True, exist_ok=True)
    for name in SIDE_FILES:
        if (Path(base) / name).exists():
            shutil.copyfile(Path(base) / name, dst / name)
    save_file({k: np.ascontiguousarray(v) for k, v in unstack(params, dtype).items()}, str(dst / "model.safetensors"), metadata={"format": "pt"})


def read_config(path) -> dict:
    c = json.loads((Path(path) / "config.json").read_text(encoding="utf-8"))
    a = c["audio_config"]
    return dict(kernels=tuple(a["conv_kernel"]), strides=tuple(a["conv_stride"]), heads=a["num_attention_heads"],
                pos_groups=a["num_conv_pos_embedding_groups"], eps=a["layer_norm_eps"], blank=c.get("blank_token_id") or 0)


# ---------------------------------------------------------------- model
def frames_of(samples, cfg):
    """How many output frames so many samples give."""
    n = samples
    for k, s in zip(cfg["kernels"], cfg["strides"]):
        n = (n - k) // s + 1
    return n


def normalise(x, samples):
    """Zero mean and unit variance per clip, over its real samples only."""
    x = x.astype(jnp.float32) / 32768.0
    on = jnp.arange(x.shape[1])[None] < samples[:, None]
    n = jnp.maximum(samples, 1)[:, None].astype(jnp.float32)
    mean = jnp.sum(x * on, 1, keepdims=True) / n
    var = jnp.sum(jnp.square(x * on - mean) * on, 1, keepdims=True) / n
    return (x - mean) / jnp.sqrt(var + 1e-5) * on


def _norm(x, p, name, eps):
    y = x.astype(jnp.float32)
    y = y - y.mean(-1, keepdims=True)
    y = y / jnp.sqrt(jnp.mean(jnp.square(y), -1, keepdims=True) + eps)
    return (y * p[name + ".weight"].astype(jnp.float32) + p[name + ".bias"].astype(jnp.float32)).astype(x.dtype)


def _dense(x, p, name):
    return x @ p[name + ".weight"].astype(x.dtype).T + p[name + ".bias"].astype(x.dtype)


def _conv(x, p, name, stride=1, pad="VALID", groups=1):
    y = lax.conv_general_dilated(x, p[name + ".weight"].astype(x.dtype), (stride,), pad, feature_group_count=groups,
                                 dimension_numbers=("NWC", "OIW", "NWC"))
    return y + p[name + ".bias"].astype(x.dtype)


def _gelu(x):
    return jax.nn.gelu(x, approximate=False)


def _drop(x, rate, key):
    if key is None or not rate:
        return x
    keep = jax.random.bernoulli(key, 1 - rate, x.shape)
    return jnp.where(keep, x / (1 - rate), 0).astype(x.dtype)


def convolutions(p, x, samples, cfg, dtype):
    """Sound to one vector per 20 ms. This part is never trained."""
    h = normalise(x, samples)[..., None].astype(dtype)
    for i, stride in enumerate(cfg["strides"]):
        name = f"subsampling.conv_layers.{i}"
        h = _gelu(_norm(_conv(h, p, name + ".conv", stride), p, name + ".layer_norm", 1e-5))
    return h


def _layer(h, p, on, cfg, key, dropout, layerdrop):
    keys = [None] * 4 if key is None else jax.random.split(key, 4)
    b, t, d = h.shape
    keep = 1.0
    if key is not None and layerdrop:  # some clips pass this layer by
        keep = jax.random.bernoulli(keys[3], 1 - layerdrop, (b, 1, 1)).astype(h.dtype)
    r = _norm(h, p, "layer_norm", cfg["eps"])
    q, k, v = (_dense(r, p, f"attention.{n}_proj").reshape(b, t, cfg["heads"], -1) for n in "qkv")
    a = jnp.einsum("bqhd,bkhd->bhqk", q, k).astype(jnp.float32) * (d // cfg["heads"]) ** -0.5
    a = jax.nn.softmax(jnp.where(on[:, None, None, :], a, -1e30), -1).astype(h.dtype)
    r = _dense(jnp.einsum("bhqk,bkhd->bqhd", a, v).reshape(b, t, d), p, "attention.out_proj")
    h = h + keep * _drop(r, dropout, keys[0])
    r = _gelu(_dense(_norm(h, p, "final_layer_norm", cfg["eps"]), p, "feed_forward.intermediate_dense"))
    r = _dense(_drop(r, dropout, keys[1]), p, "feed_forward.output_dense")
    return h + keep * _drop(r, dropout, keys[2])


def forward(p, x, samples, cfg, *, key=None, dropout=0.0, layerdrop=0.0, dtype=jnp.float32, remat=False, fetch=None):
    """int16 sound [clips, samples] -> letter scores [clips, frames, letters] and the real frames of each clip.

    ``fetch`` makes the weights of one layer ready just before they are used.
    """
    h = lax.stop_gradient(convolutions(p, x, samples, cfg, dtype))
    keys = [None] * 2 if key is None else jax.random.split(key, 2)
    frames = frames_of(samples, cfg)
    on = jnp.arange(h.shape[1])[None] < frames[:, None]
    h = _dense(_norm(h, p, "subsampling.layer_norm", cfg["eps"]), p, "subsampling.projection")
    h = h * on[..., None].astype(h.dtype)
    half = p["encode_positions.conv.weight"].shape[-1] // 2
    # One frame less on the right than PyTorch pads and then cuts off again.
    h = h + _gelu(_conv(h, p, "encode_positions.conv", 1, [(half, half - 1)], cfg["pos_groups"]))

    layers = {k[7:]: v for k, v in p.items() if k.startswith("layers.")}
    depth = len(next(iter(layers.values())))

    def body(h, xs):
        lp, k = xs
        return _layer(h, fetch(lp) if fetch else lp, on, cfg, k, dropout, layerdrop), None

    if remat:
        body = jax.checkpoint(body, prevent_cse=False)
    h, _ = lax.scan(body, h, (layers, None if key is None else jax.random.split(keys[0], depth)))
    h = _drop(_norm(h, p, "layer_norm", cfg["eps"]), dropout, keys[1])
    return _dense(h.astype(jnp.float32), p, "ctc_head"), frames


# ---------------------------------------------------------------- loss
def ctc_loss(logp, frames, labels, lengths, blank):
    """-log P(labels | sound) of each clip; above 1e20 when the clip is too short for its text.

    ``logp`` [clips, frames, letters], ``labels`` [clips, longest] with anything as padding.
    """
    b, t, _ = logp.shape
    n = labels.shape[1]
    path = jnp.full((b, 2 * n + 1), blank, labels.dtype).at[:, 1::2].set(labels)
    emit = jnp.take_along_axis(logp, path[:, None, :], axis=2)
    # A letter may follow the one before it without a blank, unless they are equal.
    skip = jnp.zeros((b, 2 * n + 1), bool).at[:, 3::2].set(labels[:, 1:] != labels[:, :-1])
    never = -1e30
    a = jnp.full((b, 2 * n + 1), never).at[:, :2].set(emit[:, 0, :2])

    def step(a, xs):
        e, on = xs
        one = jnp.pad(a[:, :-1], ((0, 0), (1, 0)), constant_values=never)
        two = jnp.where(skip, jnp.pad(a[:, :-2], ((0, 0), (2, 0)), constant_values=never), never)
        new = jax.nn.logsumexp(jnp.stack([a, one, two]), 0) + e
        return jnp.where(on[:, None], jnp.maximum(new, never), a), None

    on = jnp.arange(1, t)[:, None] < frames[None]
    a, _ = lax.scan(step, a, (emit[:, 1:].transpose(1, 0, 2), on))
    end = 2 * lengths
    last = jnp.take_along_axis(a, jnp.stack([end, jnp.maximum(end - 1, 0)], 1), 1)
    return -jnp.where(lengths > 0, jax.nn.logsumexp(last, 1), last[:, 0])

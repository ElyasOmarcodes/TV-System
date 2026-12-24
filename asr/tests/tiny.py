"""A very small omniASR-CTC checkpoint with random weights, made without PyTorch."""

import json

import numpy as np

from fakes import LETTERS, say
from ghag import LANGS
from ghag.text import letters

KERNELS, STRIDES = [10, 3, 3, 3, 3, 2, 2], [5, 2, 2, 2, 2, 2, 2]


def base(folder, width=48, layers=2, conv=16, heads=4, seed=0):
    from safetensors.numpy import save_file

    folder.mkdir(parents=True, exist_ok=True)
    rng, w = np.random.default_rng(seed), {}

    def dense(name, n_in, n_out):
        w[f"{name}.weight"], w[f"{name}.bias"] = rng.normal(0, n_in**-0.5, (n_out, n_in)), np.zeros(n_out)

    def norm(name, n):
        w[f"{name}.weight"], w[f"{name}.bias"] = np.ones(n), np.zeros(n)

    tower = "model.audio_tower."
    for i, k in enumerate(KERNELS):
        n_in = 1 if i == 0 else conv
        w[f"{tower}subsampling.conv_layers.{i}.conv.weight"] = rng.normal(0, (n_in * k) ** -0.5, (conv, n_in, k))
        w[f"{tower}subsampling.conv_layers.{i}.conv.bias"] = np.zeros(conv)
        norm(f"{tower}subsampling.conv_layers.{i}.layer_norm", conv)
    norm(tower + "subsampling.layer_norm", conv)
    dense(tower + "subsampling.projection", conv, width)
    w[tower + "encode_positions.conv.weight"] = rng.normal(0, 0.01, (width, width // 16, 128))
    w[tower + "encode_positions.conv.bias"] = np.zeros(width)
    for i in range(layers):
        at = f"{tower}layers.{i}."
        for n in ("q_proj", "k_proj", "v_proj", "out_proj"):
            dense(f"{at}attention.{n}", width, width)
        dense(at + "feed_forward.intermediate_dense", width, 2 * width)
        dense(at + "feed_forward.output_dense", 2 * width, width)
        norm(at + "layer_norm", width)
        norm(at + "final_layer_norm", width)
    norm(tower + "layer_norm", width)
    vocab = ["<s>", "<pad>", "</s>", "<unk>", " ", *LETTERS, *sorted(letters(LANGS) - set(LETTERS) - {" "})]
    dense("ctc_head", width, len(vocab))
    save_file({k: v.astype(np.float32) for k, v in w.items()}, str(folder / "model.safetensors"))
    audio = dict(hidden_size=width, intermediate_size=2 * width, num_hidden_layers=layers, num_attention_heads=heads, conv_dim=[conv] * 7,
                 conv_kernel=KERNELS, conv_stride=STRIDES, conv_bias=True, num_conv_pos_embeddings=128, num_conv_pos_embedding_groups=16,
                 layer_norm_eps=1e-5, hidden_dropout=0.0, activation_dropout=0.0, attention_dropout=0.0, layerdrop=0.0, model_type="omniasr_audio")
    (folder / "config.json").write_text(json.dumps(dict(
        model_type="omniasr_ctc", architectures=["OmniASRForCTC"], vocab_size=len(vocab), blank_token_id=0, pad_token_id=1, bos_token_id=0,
        eos_token_id=2, ctc_loss_reduction="mean", ctc_zero_infinity=True, audio_config=audio)))
    special = [dict(id=i, content=c, single_word=False, lstrip=False, rstrip=False, normalized=False, special=True) for i, c in enumerate(vocab[:4])]
    whole = [{"Sequence": {"id": "A", "type_id": 0}}]
    (folder / "tokenizer.json").write_text(json.dumps(dict(
        version="1.0", truncation=None, padding=None, added_tokens=special, normalizer=None,
        pre_tokenizer=dict(type="Split", pattern={"String": " "}, behavior="MergedWithNext", invert=False),
        post_processor=dict(type="TemplateProcessing", single=whole, pair=[*whole, {"Sequence": {"id": "B", "type_id": 1}}], special_tokens={}),
        decoder=dict(type="Fuse"), model=dict(type="Unigram", unk_id=3, vocab=[[c, 0.0] for c in vocab], byte_fallback=False))))
    (folder / "tokenizer_config.json").write_text(json.dumps(dict(
        backend="tokenizers", tokenizer_class="ParakeetTokenizer", processor_class="OmniASRCTCProcessor", bos_token="<s>", pad_token="<pad>",
        eos_token="</s>", unk_token="<unk>", clean_up_tokenization_spaces=False, padding=True, padding_side="right", return_tensors="pt")))
    (folder / "processor_config.json").write_text(json.dumps(dict(processor_class="OmniASRCTCProcessor", feature_extractor=dict(
        feature_extractor_type="OmniASRFeatureExtractor", do_normalize=True, feature_size=1, padding_side="right", padding_value=0,
        return_attention_mask=True, sampling_rate=16000))))
    return folder


def clips(n, seed):
    """Invented words, spoken as tones: (name, 16-bit sound, text)."""
    rng = np.random.default_rng(seed)
    for i in range(n):
        text = " ".join("".join(rng.choice(list(LETTERS), rng.integers(2, 5))) for _ in range(rng.integers(1, 4)))
        yield f"c{i}", (say(text, 0.2) * 32767).astype(np.int16), text

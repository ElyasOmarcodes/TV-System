"""Turns a training repository into a tidy model page on Hugging Face.

    python -m ghag.publish --run USER/ghag-ps-300m --to USER/sammaa-300m --version v0.1

The training repository keeps checkpoints in folders, so its page shows no size,
no card and no versions. This puts ``best/`` at the top of a second repository
with a model card written from the measured results, and tags the version. The
new repository is private unless ``--public`` is given.
"""
from __future__ import annotations

import argparse
import json
import shutil
import tempfile
from pathlib import Path

LANG = {"ps": "Pashto", "fa": "Persian", "ar": "Arabic", "en": "English"}
SOURCE = {"cv22": "Common Voice 22", "cv28": "Common Voice 28", "fleurs": "FLEURS", "omni-pst": "Omnilingual, Central Pashto",
          "omni-pbt": "Omnilingual, Southern Pashto", "omni-pbu": "Omnilingual, Northern Pashto"}
SCENE = {"clean": "Clean", "phone": "Phone call", "field": "Field report", "music": "Over music", "nasheed": "Over a nasheed", "radio": "Radio"}


def mean(values) -> float:
    values = list(values)
    return sum(values) / len(values)


def compare(base: list[dict] | None, ours: list[dict]) -> str:
    """Tables of word error rates, next to the base model's where we have them."""
    old = {(r["scene"], r["lang"], r["source"]): r["wer"] for r in base or []}
    out = ["| Language | Test set | Clips | Base model | **This model** |", "|---|---|--:|--:|--:|"]
    clean = [r for r in ours if r["scene"] == "clean"]
    for r in sorted(clean, key=lambda r: (list(LANG).index(r["lang"]), r["source"])):
        was = old.get(("clean", r["lang"], r["source"]))
        out.append(f"| {LANG[r['lang']]} | {SOURCE.get(r['source'], r['source'])} | {r['clips']} | {'–' if was is None else f'{was:.1f}'} | **{r['wer']:.1f}** |")
    scenes = [s for s in SCENE if any(r["scene"] == s for r in ours)]
    if len(scenes) > 1:
        out += ["", "Pashto in other conditions, mean over the test sets. The noise, music and line effects are **added by computer** "
                    "to the same clips; real broadcasts can be harder.", "", "| Condition | Base model | **This model** |", "|---|--:|--:|"]
        for s in scenes:
            mine = [r for r in ours if r["scene"] == s and r["lang"] == "ps"]
            if not mine:
                continue
            was = [old[k] for r in mine if (k := (s, "ps", r["source"])) in old]
            out.append(f"| {SCENE[s]} | {f'{mean(was):.1f}' if len(was) == len(mine) else '–'} | **{mean(r['wer'] for r in mine):.1f}** |")
    return "\n".join(out)


def card(repo: str, version: str, base_model: str, steps: int | None, base, ours, title: str = "") -> str:
    name = repo.split("/")[1]
    index = [dict(task=dict(type="automatic-speech-recognition"), dataset=dict(name=f"{SOURCE.get(r['source'], r['source'])} ({r['lang']})", type=r["source"]),
                  metrics=[dict(type="wer", value=r["wer"])]) for r in ours or [] if r["scene"] == "clean"]
    meta = dict(language=list(LANG), license="apache-2.0", library_name="transformers", pipeline_tag="automatic-speech-recognition",
                base_model=base_model, tags=["pashto", "asr", "ctc", "captions"], metrics=["wer"])
    if index:
        meta["model-index"] = [dict(name=name, results=index)]
    # JSON is YAML, so nothing needs quoting by hand.
    head = "\n".join(f"{k}: {json.dumps(v, ensure_ascii=False)}" for k, v in meta.items())
    results = compare(base, ours) if ours else "Not measured yet."
    trained = f" for {steps:,} steps" if steps else ""
    return f"""---
{head}
---

# {title or name}

**د پښتو غږ په متن اړول.** دا موډل پښتو خبرې په ژوندۍ بڼه په لیکلي متن اړوي، او فارسي، عربي او انګلیسي هم پېژني.

Speech recognition for **Pashto** captions, which also knows Persian, Arabic and English.

| | |
|---|---|
| Version | `{version}` |
| Base model | [{base_model}](https://huggingface.co/{base_model}) |
| Type | CTC: fast, and it does not invent sentences in silence |
| Input | 16 kHz mono audio |
| Output | Lower-case text without punctuation |

## Results

Word error rate in %, lower is better, on recordings kept out of training.

{results}

## Use

```python
import torch, soundfile as sf
from transformers import AutoModelForCTC, AutoProcessor

name = "{repo}"
processor = AutoProcessor.from_pretrained(name)
model = AutoModelForCTC.from_pretrained(name).eval()

audio, rate = sf.read("speech.wav", dtype="float32")  # mono, 16 kHz, up to 40 seconds
inputs = processor([audio], sampling_rate=rate, return_tensors="pt", padding=True)
with torch.inference_mode():
    ids = model(**inputs).logits.argmax(-1)
print(processor.batch_decode(ids, skip_special_tokens=True)[0])
```

## Training

Fine-tuned{trained} from the base model on FLEURS (CC-BY-4.0), Meta's Omnilingual ASR corpus (CC-BY-4.0) and
Common Voice (CC0), with phone lines, street noise, music, chanting and radio mixed in by computer.

## Limits

- Names, numbers and words from other languages are often misspelled.
- Singing and nasheeds were only imitated in training and testing.
- Check the text by eye before you rely on it.
"""


def results_of(path: Path) -> list[dict] | None:
    return json.loads(path.read_text(encoding="utf-8"))["table"] if path.exists() else None


def last_step(log: Path) -> int | None:
    lines = log.read_text(encoding="utf-8").splitlines() if log.exists() else []
    return json.loads(lines[-1])["step"] if lines else None


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--run", required=True, help="training repository")
    p.add_argument("--to", required=True, help="repository of the model page")
    p.add_argument("--version", required=True, help="for example v0.1")
    p.add_argument("--base", default="hf-audio/omniasr-ctc-300m-v2")
    p.add_argument("--title", default="", help="heading of the page, in any script")
    p.add_argument("--public", action="store_true")
    a = p.parse_args(argv)
    if a.run == a.to:
        p.error("--to must be another repository; the training needs its own")
    from huggingface_hub import HfApi, snapshot_download

    api = HfApi()
    api.create_repo(a.to, private=not a.public, exist_ok=True)
    if a.version in {t.name for t in api.list_repo_refs(a.to).tags}:
        raise SystemExit(f"{a.to} already has {a.version}; choose the next number")
    with tempfile.TemporaryDirectory() as d:
        run = Path(snapshot_download(a.run, local_dir=f"{d}/run", allow_patterns=["best/*", "log.jsonl", "eval-*.json"]))
        ours = results_of(run / "eval-ours.json")
        if ours is None:
            print("WARNING: no eval-ours.json yet, the page will show no results", flush=True)
        page = Path(d) / "page"
        shutil.move(run / "best", page)
        (page / "README.md").write_text(card(a.to, a.version, a.base, last_step(run / "log.jsonl"), results_of(run / "eval-base.json"), ours, a.title), encoding="utf-8")
        api.upload_folder(repo_id=a.to, folder_path=page, commit_message=a.version)
    api.create_tag(a.to, tag=a.version)
    print(f"done: https://huggingface.co/{a.to}")


if __name__ == "__main__":
    main()

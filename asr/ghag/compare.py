"""Which model writes Pashto best? The same clips for all of them, one model after the other.

    python -u -m ghag.compare        # any machine with one graphics card, such as Kaggle's or the free Colab

It trains nothing and changes no model. The clips are tests that ours was not trained on: sentences read
aloud (FLEURS) and free speech in three kinds of Pashto (Omnilingual). The table goes to the private
dataset of the radio after every model, so that a session that is cut short is not lost.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

PY = sys.executable
OURS = "ghag-ps-1b-gpu"
OTHERS = {
    "Whisper Turbo پښتو": "whisper:nassimjp/whisper-v1-pashto-turbo",
    "BuzzASR": "whisper:BuzzASR/pashto",
    "پښتو غږ medium": "whisper:Nasimbahar/pashto-ghag-whisper-medium-asr",
    "SeamlessM4T": "seamless:facebook/seamless-m4t-v2-large",
}


def lines(got: dict[str, dict]) -> list[str]:
    """The table worth sending to somebody: wrong words of a hundred, the best on top."""
    sources = sorted({k for v in got.values() for k in v})
    mean = {name: sum(v.values()) / len(v) for name, v in got.items() if v}
    out = ["", "=" * 70, "wrong Pashto words of a hundred (less is better):", "  " + "".join(f"{s:>12}" for s in [*sources, "mean"])]
    for name in sorted(mean, key=mean.get):
        out.append("  " + "".join(f"{got[name].get(s, float('nan')):12.1f}" for s in sources) + f"{mean[name]:12.1f}   {name}")
    return out + ["=" * 70]


def measure(name: str, spec: str, manifest: Path, folder: Path, clips: int, more: str = "") -> dict | None:
    """WER of each source; None when the model does not run here."""
    out = folder / f"{len(list(folder.glob('*.json')))}.json"
    print(f"\n### {name}", flush=True)
    code = subprocess.run([PY, "-u", "-m", "ghag.evaluate", "--model", spec, "--manifest", str(manifest), "--per-source", str(clips),
                           "--max-seconds", "28", "--out", str(out), *more.split()]).returncode
    if code or not out.exists():
        print(f"WARNING: {name} failed with {code}, going on without it", flush=True)
        return None
    return {r["source"]: r["wer"] for r in json.loads(out.read_text(encoding="utf-8"))["table"]}


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--clips", type=int, default=100, help="of each of the four sources")
    p.add_argument("--work", type=Path, default=Path("/tmp/ghag-compare"))
    a = p.parse_args(argv)
    if not os.environ.get("HF_TOKEN"):
        raise SystemExit("HF_TOKEN نشته.")
    if "GPU " not in subprocess.run("nvidia-smi -L", shell=True, capture_output=True, text=True).stdout:
        raise SystemExit("دلته GPU نشته. په Kaggle کې Accelerator → GPU T4 x2، په Colab کې Runtime → Change runtime type → T4 GPU وټاکئ او بیا یې وچلوئ.")
    os.environ |= dict(HF_HUB_DISABLE_PROGRESS_BARS="1", TOKENIZERS_PARALLELISM="false", HF_HOME=str(a.work / "hf"))
    from huggingface_hub import HfApi, snapshot_download

    api = HfApi()
    user = api.whoami()["name"]
    results = a.work / "results"
    results.mkdir(parents=True, exist_ok=True)
    subprocess.run([PY, "-m", "ghag.data", "--out", str(a.work / "data"), "--sources", "fleurs,omni", "--splits", "test", "--langs", "ps"], check=True)
    test = a.work / "data/test.jsonl"
    ours = str(Path(snapshot_download(f"{user}/{OURS}", allow_patterns=["best/*"], local_dir=a.work / "ours")) / "best")
    # As our captions are written: with the word memory; and by its ears alone, as the others are.
    todo = [("سمّاع", ours, "--memory"), ("سمّاع، بې د کلمو له کتابه", ours, ""), *((n, s, "") for n, s in OTHERS.items())]
    got = {}
    for name, spec, more in todo:
        if (wer := measure(name, spec, test, results, a.clips, more)) is not None:
            got[name] = wer
            print("\n".join(lines(got)), flush=True)
            try:
                api.upload_file(path_or_fileobj=json.dumps(got, ensure_ascii=False, indent=1).encode(), path_in_repo="compare/latest.json",
                                repo_id=f"{user}/ghag-radio", repo_type="dataset", commit_message="which model writes best")
            except Exception as e:
                print(f"WARNING: not saved: {type(e).__name__}: {str(e)[:200]}", flush=True)
        shutil.rmtree(a.work / "hf/hub", ignore_errors=True)  # the disk of a free machine is small
    print("پای. د پورته جدول انځور راولېږئ." if got else "هېڅ موډل ونه چلېد. دا لاګ راولېږئ.")


if __name__ == "__main__":
    main()

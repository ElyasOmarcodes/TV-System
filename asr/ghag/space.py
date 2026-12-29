"""Puts a trained model on a Hugging Face Space: a page to try it, and an address for the app.

    HF_TOKEN=... python -m ghag.space --to sammaa

The Space is private and uses the free shared GPUs (ZeroGPU). An account without a plan may have
two such Spaces once it is 30 days old. The model stays in its own private repository, which is
mounted into the Space, so the Space holds no token. Should mounting ever be refused, set
HF_READ_TOKEN to a token of the type Read: the Space then fetches the model with that one.
Run this again after more training: the Space then starts anew with the latest model.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import tempfile
import time
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
RUN = "ghag-ps-1b-gpu"  # the best model so far
FILES = ("__init__.py", "align.py", "audio.py", "captions.py", "hear.py", "quiet.py", "models.py", "text.py", "words.py", "ps_spelling.tsv", "ps_words.bin", "fa_words.bin", "ar_words.txt")


def gather(folder: Path) -> Path:
    """Everything the Space is made of."""
    shutil.copytree(HERE.parent / "space", folder, dirs_exist_ok=True)
    (folder / "ghag").mkdir(exist_ok=True)
    for name in FILES:
        shutil.copy(HERE / name, folder / "ghag")
    channels = HERE.parents[1] / "catalog/channels.json"
    if channels.exists():
        shutil.copy(channels, folder)
    return folder


def create(api, run: str, to: str, hardware: str, public: bool, read_token: str | None = None):
    from huggingface_hub import Volume
    from huggingface_hub.errors import HfHubHTTPError, RepositoryNotFoundError

    try:
        if "ghag/hear.py" not in api.list_repo_files(to, repo_type="space"):
            raise SystemExit(f"{to} is another Space of yours. Choose a new name with --to.")
    except RepositoryNotFoundError:
        pass
    volumes = [] if read_token else [Volume(type="model", source=run, path="best", mount_path="/model", read_only=True)]
    try:
        api.create_repo(to, repo_type="space", private=not public, exist_ok=True, space_sdk="gradio", space_hardware=hardware,
                        space_volumes=volumes or None, space_variables=[dict(key="MODEL_REPO", value=run)])
        api.add_space_variable(to, "MODEL_REPO", run)  # a Space that was there already keeps its old one otherwise
        now = api.get_space_runtime(to)
        if hardware not in (now.hardware, now.requested_hardware):
            api.request_space_hardware(to, hardware)
        if [v.source for v in now.volumes or []] != [v.source for v in volumes]:
            api.set_space_volumes(to, volumes)
        if read_token:
            api.add_space_secret(to, "HF_TOKEN", read_token)
    except HfHubHTTPError as e:
        raise SystemExit(f"Hugging Face did not allow the Space: {e.server_message or e}")


def wait(api, to: str, version: str, minutes: float = 40, every: float = 10, tell=print) -> str:
    """Follows the Space until ``version`` of it runs, or something fails."""
    begun, stage = time.monotonic(), None
    while time.monotonic() - begun < minutes * 60:
        try:
            now = api.get_space_runtime(to)
        except OSError as e:  # a moment without network
            tell(f"asking again: {e}")
            time.sleep(every)
            continue
        if now.stage != stage:
            stage = str(now.stage)
            tell(f"{time.monotonic() - begun:5.0f} s  {stage}")
        if (stage == "RUNNING" and now.raw.get("sha") == version) or "ERROR" in stage or stage in ("STOPPED", "PAUSED"):
            return stage
        time.sleep(every)
    return f"{stage} after {minutes:.0f} minutes"


def ask(url: str, token: str | None, sound: bytes | None = None) -> dict:
    head = {"Content-Type": "audio/flac"} | ({"Authorization": f"Bearer {token}"} if token else {})
    with urllib.request.urlopen(urllib.request.Request(url, sound, head), timeout=120) as r:
        return json.loads(r.read())


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--run", default=RUN, help="training repository, with the model in best/; your own when no owner is named")
    p.add_argument("--to", required=True, help="name of the Space")
    p.add_argument("--hardware", default="zero-a10g", help="zero-a10g is free; cpu-basic needs the PRO plan")
    p.add_argument("--public", action="store_true", help="everybody may use it")
    a = p.parse_args(argv)
    from huggingface_hub import HfApi, get_token

    api = HfApi()
    a.run, a.to = (name if "/" in name else f"{api.whoami()['name']}/{name}" for name in (a.run, a.to))
    if not api.file_exists(a.run, "best/model.safetensors"):
        raise SystemExit(f"{a.run} has no model in best/ yet")
    with tempfile.TemporaryDirectory() as d:
        folder = gather(Path(d))
        sample = (folder / "sample.flac").read_bytes()
        create(api, a.run, a.to, a.hardware, a.public, os.getenv("HF_READ_TOKEN"))
        before = api.space_info(a.to).sha
        version = api.upload_folder(repo_id=a.to, repo_type="space", folder_path=folder, commit_message="سمّاع", delete_patterns="*.py").oid
    if version == before:  # only the model is new
        api.restart_space(a.to)
        time.sleep(20)  # until it has stopped
    print(f"https://huggingface.co/spaces/{a.to} is being built, about ten minutes", flush=True)
    stage = wait(api, a.to, version, tell=lambda s: print(s, flush=True))
    if stage != "RUNNING":
        for build in (True, False):
            print(f"\n---- {'build' if build else 'run'} log ----")
            try:
                print("\n".join(line.rstrip() for line in list(api.fetch_space_logs(a.to, build=build))[-60:]))
            except (OSError, ValueError) as e:
                print("not available:", e)
        raise SystemExit(f"The Space does not run: {stage}")
    host, token = api.space_info(a.to).host, get_token()
    print(ask(f"{host}/about", token))
    print("sample:", ask(f"{host}/caption?langs=ps,fa", token, sample)["text"])
    print(f"\nPage:            https://huggingface.co/spaces/{a.to}\nAddress for the app: {host}")


if __name__ == "__main__":
    main()

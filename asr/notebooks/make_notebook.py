"""Writes kaggle_train.ipynb. Edit here, then run: python notebooks/make_notebook.py"""

import json
from pathlib import Path

REPO = "https://github.com/elyasomarcodes/tv-system"
BRANCH = "claude/keen-planck-3471lt"

CELLS = [
    ("md", """# غږ — د پښتو کپشن موډل روزل

**مخکې له پیله (یوازې یو ځل):**

1. ښي لور ته `Session options` → `Accelerator` → **GPU T4 x2**، او `Internet` → **On**.
2. `Add-ons` → `Secrets` کې دا دوه کیلي ورکړئ:
   - `HF_TOKEN` — له https://huggingface.co/settings/tokens څخه، د **Write** اجازې سره. موډل ستاسو په خپل حساب کې **شخصي** ساتل کېږي.
   - `MDC_API_KEY` — له https://mozilladatacollective.com څخه. د `asr/README.md` د ډیټا هره پاڼه پرانیزئ او شرایط یې ومنئ. (که نه وي، روزنه بیا هم کېږي، خو د لږې ډیټا سره.)
3. `Save Version` → **Save & Run All**.

هر ځل شاوخوا ۸ ساعته روزي، بیا پخپله ودرېږي. د دوام لپاره بیا `Save & Run All` ووهئ: له همغه ځایه پیلېږي چې پاتې و."""),
    ("code", f"""import os, subprocess, sys, time
T0 = time.time()
from kaggle_secrets import UserSecretsClient

def secret(name):
    try:
        return UserSecretsClient().get_secret(name)
    except Exception:
        return None

HF_TOKEN, MDC = secret('HF_TOKEN'), secret('MDC_API_KEY')
assert HF_TOKEN, 'HF_TOKEN په Secrets کې نشته؛ بې له دې به روزل شوی موډل ورک شي'
os.environ['HF_TOKEN'] = HF_TOKEN
if MDC:
    os.environ['MDC_API_KEY'] = MDC

def sh(cmd):
    print('$', cmd, flush=True)
    subprocess.run(cmd, shell=True, check=True)

WORK = '/tmp/ghag'  # big temporary disk; results go to Hugging Face
os.makedirs(WORK, exist_ok=True)
sh(f'git clone -q --depth 1 -b {BRANCH} {REPO} {{WORK}}/repo')
os.chdir(f'{{WORK}}/repo/asr')
sh(f'{{sys.executable}} -m pip install -q -e .[train,mozilla,dev]')
sh(f'{{sys.executable}} -m pytest -q')
sh('nvidia-smi -L')"""),
    ("code", """from huggingface_hub import HfApi, snapshot_download
api = HfApi()
RUN = 'ps-300m'                                  # یا 'ps-1b'
CONFIG = f'configs/kaggle-t4x2-{RUN[3:]}.json'
MODEL_REPO = f"{api.whoami()['name']}/ghag-{RUN}"
api.create_repo(MODEL_REPO, private=True, exist_ok=True)
# د تېرې ناستې نښه (که وي)
snapshot_download(MODEL_REPO, local_dir=f'out/{RUN}')
print(MODEL_REPO, os.listdir(f'out/{RUN}'))"""),
    ("code", """# ۱) ډیټا
extra = '--mozilla small' if MDC else ''
sh(f'{sys.executable} -m ghag.data --out data --sources fleurs,omni,cv22 {extra}')
# ۲) اوږد غږونه په وقفو پرې کول
for s in ('train', 'dev'):
    sh(f'{sys.executable} -m ghag.align --model hf-audio/omniasr-ctc-300m-v2 --manifest data/{s}.jsonl --out data/{s}-cut.jsonl --clips data/audio/cut')
# ۳) نا تایید شوي غږونه چاڼول
sh(f'{sys.executable} -m ghag.label check --model hf-audio/omniasr-ctc-1b-v2 --manifest data/unchecked.jsonl --out data/checked.jsonl')"""),
    ("code", """# ۴) روزنه
import threading
# Kaggle ends a session without asking; leave room for the evaluation and the upload.
hours = 8.0 - (time.time() - T0) / 3600
stop = threading.Event()
def upload():
    api.upload_folder(repo_id=MODEL_REPO, folder_path=f'out/{RUN}', ignore_patterns=['*.tmp/*', '*.old/*'], commit_message='training')
def backup():
    while not stop.wait(3600):
        try:
            upload()
        except Exception as e:   # a failed hourly copy must not end the training
            print('backup failed:', e, flush=True)
t = threading.Thread(target=backup, daemon=True); t.start()
try:
    sh(f'accelerate launch --multi_gpu --num_processes 2 -m ghag.train --config {CONFIG} --set max_hours={hours:.2f} '
       '''--set 'train=["data/train-cut.jsonl","data/checked.jsonl"]' --set dev=data/dev-cut.jsonl''')
finally:
    stop.set(); t.join(); upload()"""),
    ("code", """# ۵) اندازه: پخوانی موډل د نوي پر وړاندې
for name, m in (('base', 'hf-audio/omniasr-ctc-300m-v2' if RUN == 'ps-300m' else 'hf-audio/omniasr-ctc-1b-v2'), ('ours', f'out/{RUN}/best')):
    sh(f'{sys.executable} -m ghag.evaluate --model {m} --manifest data/test.jsonl --per-source 200 '
       f'--scenes clean,phone,field,music,nasheed,radio --out out/{RUN}/eval-{name}.json')
upload()"""),
]


def main():
    cells = []
    for i, (kind, text) in enumerate(CELLS):
        c = dict(cell_type="markdown" if kind == "md" else "code", id=f"c{i}", metadata={}, source=text.splitlines(True))
        if kind == "code":
            c |= dict(execution_count=None, outputs=[])
        cells.append(c)
    nb = dict(cells=cells, nbformat=4, nbformat_minor=5, metadata=dict(
        kernelspec=dict(name="python3", display_name="Python 3", language="python"), language_info=dict(name="python"),
        accelerator="GPU"))
    out = Path(__file__).with_name("kaggle_train.ipynb")
    out.write_text(json.dumps(nb, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()

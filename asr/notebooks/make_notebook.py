"""Writes the notebooks for Kaggle. Edit here, then run: python notebooks/make_notebook.py"""

import json
from pathlib import Path

REPO = "https://github.com/elyasomarcodes/tv-system"
BRANCH = "claude/keen-planck-3471lt"

# The notebooks only fetch the code and start it: a repair in the repository needs no new import.
START = f"""import os, subprocess, sys, time
os.environ['GHAG_STARTED'] = str(time.time())
from kaggle_secrets import UserSecretsClient

for name in ('HF_TOKEN', 'MDC_API_KEY', 'HF_READ_TOKEN'):
    try:
        os.environ[name] = UserSecretsClient().get_secret(name).strip()
    except Exception as e:   # HF_READ_TOKEN یوازې هغه وخت په کار دی چې لاګ یې وغواړي
        print(name, '-', type(e).__name__)
assert os.environ.get('HF_TOKEN'), 'HF_TOKEN نشته: Add-ons → Secrets کې یې مخې ته نښه ولګوئ'

def sh(cmd):
    print('$', cmd, flush=True)
    subprocess.run(cmd, shell=True, check=True)

sh('git clone -q --depth 1 -b {BRANCH} {REPO} /tmp/ghag')
os.chdir('/tmp/ghag/asr')
"""

TPU = [
    ("md", """# سمّاع — قوي روزنه په TPU کې

سمّاع (۱ ملیارد وزنونه) د سلګونو ساعتونو پښتو غږ سره روزي. دا د GPU له ساعتونو **نه** لګېږي؛ TPU خپل جلا ۲۰ ساعته په اوونۍ کې لري.

**مخکې له پیله:**

1. `Session options` → `Accelerator` → **TPU v5e-8**، او `Internet` → **On**.
2. `Add-ons` → `Secrets` → د `HF_TOKEN` او `MDC_API_KEY` **دواړو** مخې ته نښه ولګوئ.
3. `Save Version` → **Save & Run All (Commit)** → `Save`.

شاوخوا ۸ نیم ساعته چلېږي او پخپله ودرېږي. تلیفون بندولی شئ. ښه شوی موډل هر ۲۰ دقیقې وروسته ستاسو Hugging Face ته ځي (`ghag-ps-1b-gpu`، هماغه موډل چې GPU یې هم روزي). بله ورځ یې بیا وچلوئ: له همدې ځایه دوام کوي."""),
    ("code", START + """# jax دلته له مخکې شته او باید بدل نه شي
sh(f'{sys.executable} -m pip install -q soundfile soxr pyarrow safetensors huggingface_hub pytest "datacollective>=0.8.1,<0.9"')"""),
    ("code", """sh(f'{sys.executable} -u -m ghag.session tpu')"""),
]

TRAIN = [
    ("md", """# سمّاع — قوي روزنه په GPU کې

ستاسو روزل شوی سمّاع (۱ ملیارد وزنونه) له هماغه ځایه نور هم روزي. هره ناسته نوي غږونه اوري.

**نوی:** که د راډیو ثبتونه ولرئ (`ghag-radio`)، لومړی دوه موډلونه د هغو متن لیکي (تر ۱۰۰ دقیقو)، او یوازې هغه ټوټې زده کوي چې دواړو یو شان لیکلي وي. نو تر روزنې مخکې شاوخوا دوه نیم ساعته چمتووالی عادي خبره ده.

**مخکې له پیله:**

1. `Session options` → `Accelerator` → **GPU T4 x2**، او `Internet` → **On**.
2. `Add-ons` → `Secrets` → د `HF_TOKEN` او `MDC_API_KEY` **دواړو** مخې ته نښه ولګوئ.
3. `Save Version` → **Save & Run All (Commit)** → `Save`.

شاوخوا ۱۱ ساعته چلېږي او پخپله ودرېږي. ښه شوی موډل هر ۲۰ دقیقې وروسته ستاسو Hugging Face ته ځي (`ghag-ps-1b-gpu`).

**دویمه ناسته:** چې لومړۍ پای ته ورسېده، همدا کتابچه بیا د ۳ ګام په شان وچلوئ. له تېر ځایه پخپله دوام کوي."""),
    ("code", START + """sh(f'{sys.executable} -m pip install -q -e .[train,mozilla,dev]')"""),
    ("code", """sh(f'{sys.executable} -u -m ghag.session gpu')"""),
]

HEAR = [
    ("md", """# سمّاع — د راډیو د پاتې ثبتونو لیکل

دا کتابچه موډل **نه روزي**. یوازې د راډیو هغه ثبتونه پر متن بدلوي چې لا نه دي لیکل شوي. نو د TPU له روزنې سره یو ځای چلېدلی شي. دوه موډلونه یې لیکي: سمّاع او Whisper. روزنې ته یوازې هغه ټوټې ځي چې دواړو یې نږدې یو شان متن لیکلی وي.

**مخکې له پیله:**

1. `Session options` → `Accelerator` → **GPU T4 x2**، او `Internet` → **On**.
2. `Add-ons` → `Secrets` → د `HF_TOKEN` مخې ته نښه ولګوئ.
3. `Save Version` → **Save & Run All (Commit)** → `Save`.

د ۳۵۰ ساعتو غږ لپاره شاوخوا ۷ ساعته چلېږي. چې ټول ولیکل شي، پخپله ودرېږي (تر ۸ نیمو ساعتو زیات نه چلېږي)، او هر څه ستاسو په شخصي Hugging Face کې ساتي (`ghag-radio`)."""),
    ("code", START + """sh(f'{sys.executable} -m pip install -q -e .[train,mozilla,dev]')"""),
    ("code", """sh(f'{sys.executable} -u -m ghag.session hear')"""),
]

SPACE = [
    ("md", """# سمّاع — موډل په Hugging Face کې چالانول

دا کتابچه تر ټولو ښه روزل شوی موډل په Hugging Face کې په یوه **شخصي** پاڼه (Space) کې چالانوي. هلته یې ازمویلی شئ، او د راډیو اپ «غږلیک» هم له همغه ځایه کپشن اخلي.

**مخکې له پیله:**

1. `Session options` → `Internet` → **On**. `Accelerator` → **None** (GPU ته اړتیا نشته، ستاسو د اوونۍ ساعتونه نه لګېږي).
2. `Add-ons` → `Secrets` → د `HF_TOKEN` مخې ته نښه ولګوئ.
3. `Save Version` → **Save & Run All (Commit)** → `Save`.

شاوخوا ۳۰ دقیقې وروسته د لاګ په پای کې د پاڼې پته او د اپ پته لیکل کېږي. ورسره د **ښوونځي** سرور هم جوړېږي: هغه ځای چې ستاسو ملګري د «سمّاع ښوونځی» له پروګرام څخه غږ او متن ورته لېږي. هر ځل چې موډل نوی شي، همدا بیا وچلوئ."""),
    ("code", START + """sh(f'{sys.executable} -m pip install -q "huggingface_hub>=2.8,<3"')
sh(f'{sys.executable} -m ghag.space --to sammaa')"""),
]

RADIO = [
    ("md", """# سمّاع — د افغان راډیو ثبت

د پښتو راډیو او تلویزیون **اصلي خبرې** ثبتوي، چې سمّاع ورځنۍ خبرې هم زده کړي. ثبتونه یوازې ستاسو په **شخصي** Hugging Face کې ساتل کېږي (`ghag-radio`).

**مخکې له پیله:**

1. `Session options` → `Accelerator` → **None** (GPU ته اړتیا نشته، ساعتونه یې نه لګېږي)، او `Internet` → **On**.
2. `Add-ons` → `Secrets` → د `HF_TOKEN` مخې ته نښه ولګوئ.
3. `Save Version` → **Save & Run All (Commit)** → `Save`.

شاوخوا ۱۱ ساعته چلېږي او پخپله ودرېږي. تلیفون بندولی شئ."""),
    ("code", START + """sh('ffmpeg -version | head -1')
sh(f'{sys.executable} -m pip install -q "huggingface_hub>=2.8,<3"')"""),
    ("code", """sh(f'{sys.executable} -u -m ghag.record --hours 11')"""),
]


COLAB = [
    ("md", """# سمّاع — په Google Colab کې ازموینه

دا کتابچه هېڅ موډل **نه روزي** او هېڅ نه بدلوي. یوازې سمّاع، درې پښتو Whisper موډلونه او SeamlessM4T پر **هماغو غږونو** ازمويي، چې وګورو کوم یې پښتو تر ټولو سمه لیکي. د Kaggle له ساعتونو څخه څه نه لګوي.

**مخکې له پیله:**

1. `Runtime` → `Change runtime type` → **T4 GPU** → `Save`.
2. کیڼ لور ته د کیلي نښه 🔑 → `Add new secret` → نوم: `HF_TOKEN`، ارزښت: ستاسو د Hugging Face د Write کیلي → `Notebook access` چالان کړئ.
3. `Runtime` → `Run all`.

پاڼه تر پایه **خلاصه وساتئ**. په پای کې یو جدول ښکاره کېږي؛ د هغه انځور راولېږئ."""),
    ("code", f"""import os, subprocess, sys
from google.colab import userdata

os.environ['HF_TOKEN'] = userdata.get('HF_TOKEN').strip()

def sh(cmd):
    print('$', cmd, flush=True)
    with subprocess.Popen(cmd, shell=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace') as p:
        for line in p.stdout:   # Colab یوازې هغه څه ښيي چې همدا کتابچه یې چاپ کړي
            print(line, end='', flush=True)
    assert p.returncode == 0, 'ودرېد. دا لاګ راولېږئ.'

os.chdir('/content')
sh('rm -rf ghag && git clone -q --depth 1 -b {BRANCH} {REPO} ghag')
os.chdir('/content/ghag/asr')
sh(f'{{sys.executable}} -m pip install -q -e . tiktoken sentencepiece protobuf')"""),
    ("code", """sh(f'{sys.executable} -u -m ghag.compare')"""),
]


COMPARE = [
    ("md", """# سمّاع — کوم موډل پښتو تر ټولو سمه لیکي؟

دا کتابچه هېڅ موډل **نه روزي** او هېڅ نه بدلوي. سمّاع، درې پښتو Whisper موډلونه او SeamlessM4T پر **هماغو غږونو** ازمويي. په شا کې چلېږي: پاڼه بندولی شئ.

**مخکې له پیله:**

1. `Session options` → `Accelerator` → **GPU T4 x2**، او `Internet` → **On**.
2. `Add-ons` → `Secrets` → د `HF_TOKEN` مخې ته نښه ولګوئ.
3. `Save Version` → **Save & Run All (Commit)** → `Save`.

جدول د لاګ په پای کې دی، او ستاسو په شخصي Hugging Face کې هم خوندي کېږي (`ghag-radio`)."""),
    ("code", START + """sh(f'{sys.executable} -m pip install -q -e . tiktoken sentencepiece protobuf')"""),
    ("code", """sh(f'{sys.executable} -u -m ghag.compare')"""),
]


def notebook(name: str, parts: list, accelerator: str | None = None):
    cells = []
    for i, (kind, text) in enumerate(parts):
        c = dict(cell_type="markdown" if kind == "md" else "code", id=f"c{i}", metadata={}, source=text.splitlines(True))
        if kind == "code":
            c |= dict(execution_count=None, outputs=[])
        cells.append(c)
    nb = dict(cells=cells, nbformat=4, nbformat_minor=5, metadata=dict(
        kernelspec=dict(name="python3", display_name="Python 3", language="python"), language_info=dict(name="python"),
        **(dict(accelerator=accelerator) if accelerator else {})))
    Path(__file__).with_name(name).write_text(json.dumps(nb, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    notebook("kaggle_tpu.ipynb", TPU, "TPU")
    notebook("kaggle_train.ipynb", TRAIN, "GPU")
    notebook("kaggle_hear.ipynb", HEAR, "GPU")
    notebook("kaggle_space.ipynb", SPACE)
    notebook("kaggle_radio.ipynb", RADIO)
    notebook("colab_compare.ipynb", COLAB, "GPU")
    notebook("kaggle_compare.ipynb", COMPARE, "GPU")

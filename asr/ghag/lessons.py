"""What people taught in the class, on its way into a training session on Kaggle.

    python -m ghag.lessons pack --bucket OWNER/ghag-class --out DIR --packs DIR --test FILE
    python -m ghag.lessons done --bucket OWNER/ghag-class --out DIR --log out/log.jsonl

``pack`` takes the newest order of the owner: the clips he accepted, of the people he chose, and everything that
was in the orders before it. One clip of twenty is kept out and goes to the tests. ``done`` writes beside the
order how the training ended, and the app shows it.
"""

from __future__ import annotations

import argparse
import collections
import json
import time
from pathlib import Path

import numpy as np

from .classroom import for_test
from .text import clean


class Bucket:
    def __init__(self, name: str, folder: Path):
        from huggingface_hub import HfApi

        self.api, self.name, self.folder = HfApi(), name, Path(folder)

    def names(self) -> set[str]:
        return {f.path for f in self.api.list_bucket_tree(self.name, recursive=True) if hasattr(f, "size")}

    def get(self, names: list[str]) -> list[Path]:
        for n in names:
            (self.folder / n).parent.mkdir(parents=True, exist_ok=True)
        for k in range(0, len(names), 500):
            self.api.download_bucket_files(self.name, [(n, self.folder / n) for n in names[k : k + 500]])
        return [self.folder / n for n in names]

    def put(self, name: str, what: dict):
        self.api.batch_bucket_files(self.name, add=[(json.dumps(what, ensure_ascii=False).encode(), name)])


def read(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def lessons(bucket) -> tuple[dict | None, list[dict]]:
    """The newest order and its clips. A clip the owner has refused since then is not among them."""
    names = bucket.names()
    orders = sorted(n for n in names if n.startswith("orders/"))
    if not orders:
        return None, []
    order = read(bucket.get([orders[-1]])[0])
    clips = {}
    for p in bucket.get(sorted(n for n in names if n.startswith("book/"))):
        clips |= read(p)
    wanted = [clips[k] for k in order["clips"] if k in clips and clips[k]["state"] == "yes"]
    return order, [c for c in wanted if f"sound/{c['who']}/{c['id']}.flac" in names]


def pack(bucket, out: Path, packs: Path, test: Path, held_texts=frozenset(), now=time.time) -> dict:
    from .audio import read_audio
    from .packs import write_pack

    order, clips = lessons(bucket)
    if not clips:
        print("the class has no order", flush=True)
        return dict(clips=0, hours=0.0)
    paths = dict(zip((c["id"] for c in clips), bucket.get([f"sound/{c['who']}/{c['id']}.flac" for c in clips])))
    by = collections.defaultdict(list)
    tests = []
    for c in clips:
        if for_test(c):
            tests.append(dict(audio=str(paths[c["id"]].resolve()), duration=c["seconds"], text=clean(c["text"], c["lang"]), lang=c["lang"], source="class",
                              split="test", speaker=c["who"], license="given by the speaker"))
        else:
            by[(c["who"], c["lang"])].append(c)
    held = held_texts | {r["text"] for r in tests}
    hours, many = 0.0, 0
    for (who, lang), mine in by.items():
        sounds = ((c["id"], (np.clip(read_audio(paths[c["id"]]), -1, 1) * 32767).astype(np.int16), c["text"]) for c in mine)
        got = write_pack(packs / f"class-{who}-{lang}", sounds, held, lang, "class", "given by the speaker")
        hours, many = hours + got["hours"], many + got["clips"]
        print(got, flush=True)
    test.parent.mkdir(parents=True, exist_ok=True)
    test.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in tests), encoding="utf-8")
    (out / "order.json").write_text(json.dumps(dict(id=order["id"], clips=many, hours=round(hours, 2), started=int(now()))), encoding="utf-8")
    bucket.put(f"trained/{order['id']}.json", read(out / "order.json"))
    print(f"class: order {order['id']}: {many} clips, {hours:.2f} h to learn from, {len(tests)} for the tests", flush=True)
    return dict(clips=many, hours=hours)


def by_language(dev: dict) -> dict:
    """Wrong words in percent, for every language: the mean of its test sets."""
    of = collections.defaultdict(list)
    for k, v in dev.items():
        if "/" in k:
            of[k.split("/")[0]].append(v["wer"] if isinstance(v, dict) else v)
    return {l: round(sum(v) / len(v), 1) for l, v in sorted(of.items())}


def done(bucket, out: Path, log: Path, now=time.time) -> dict | None:
    if not (out / "order.json").exists():
        return None
    rows = [json.loads(l) for l in log.read_text(encoding="utf-8").splitlines() if l.strip()] if log.exists() else []
    rows = [r for r in rows if "dev" in r and "score" in r]
    # Tests that came later changed the score: only rows with the same tests as the last one compare with it.
    rows = [r for r in rows if r["dev"].keys() == rows[-1]["dev"].keys()]
    said = read(out / "order.json")
    if len(rows) > 1:
        best = min(rows, key=lambda r: r["score"])
        said |= dict(ended=int(now()), better=best["score"] < rows[0]["score"], before=by_language(rows[0]["dev"]), after=by_language(best["dev"]))
    else:
        said |= dict(stopped=int(now()))
    bucket.put(f"trained/{said['id']}.json", said)
    print("class:", json.dumps(said), flush=True)
    return said


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    k, d = sub.add_parser("pack"), sub.add_parser("done")
    for q in (k, d):
        q.add_argument("--bucket", required=True)
        q.add_argument("--out", type=Path, required=True)
    k.add_argument("--packs", type=Path, required=True)
    k.add_argument("--test", type=Path, required=True)
    k.add_argument("--held", action="append", default=[], help="manifests whose texts must not be trained on")
    d.add_argument("--log", type=Path, required=True)
    a = p.parse_args(argv)
    a.out.mkdir(parents=True, exist_ok=True)
    bucket = Bucket(a.bucket, a.out / "bucket")
    if a.cmd == "done":
        done(bucket, a.out, a.log)
        return
    from .packs import held_texts

    pack(bucket, a.out, a.packs, a.test, frozenset(held_texts(a.held)))


if __name__ == "__main__":
    main()

"""Makes ``ghag/ar_words.txt``: how usual the 20,000 most usual Arabic words are, only to know Arabic when it is heard.

    python tools/collect_arabic.py /somewhere/with/100MB
"""

import collections
import math
import re
import sys
import unicodedata
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
from ghag import text as T  # noqa: E402
from ghag.packs import fetch  # noqa: E402

URL = "hf://HuggingFaceFW/fineweb-2/data/arb_Arab/test/000_00000.parquet"
CUT, MOST = re.compile(f"[^{re.escape(T._LETTERS['ar'])}]+"), 20_000


def main(work: Path):
    import pyarrow.parquet as pq

    many = collections.Counter()
    for b in pq.ParquetFile(fetch(URL, work / "arabic.parquet")).iter_batches(batch_size=1000, columns=["text"]):
        for page in b.column(0).to_pylist():
            page = T._MARKS.sub("", T._HIDDEN.sub("", unicodedata.normalize("NFKC", page))).translate(T._TABLES["ar"])
            many.update(filter(None, CUT.split(page)))
    whole = many.total()
    lines = [f"{w} {-math.log(n / whole):.1f}\n" for w, n in many.most_common(MOST)]
    (HERE / "ghag/ar_words.txt").write_text("".join(lines), encoding="utf-8")


if __name__ == "__main__":
    main(Path(sys.argv[1]))

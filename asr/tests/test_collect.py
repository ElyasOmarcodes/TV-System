"""The tool behind the spelling table, the word memory and the app's word list, on a few invented pages."""

import lzma
import struct
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parents[1] / "tools"))
W = pytest.importorskip("collect_words")
from ghag.words import Words  # noqa: E402

RIGHT = "دا کار په کابل کې کېږي، او خلک وایي چې د کابل ښار ښکلی دی.\nد کابل خلک په دې کار خوښ دي."
MIXED = "دا کار په کابل کې کیږي، او خلک وایي چې دکابل ښار ښکلی دی.\nخلک پدې کار خوښ دي او وایي چې ښه دی."
CARELESS = "دا کار په کابل کی کیږی، خلک وایی چی دا ښکلی دی او ښه دی."
DARI = "این کار در کابل انجام می‌شود و مردم می‌گویند که شهر زیبا است."


def test_one_spelling_and_who_follows_whom(tmp_path, monkeypatch):
    monkeypatch.setattr(W, "PAIR", 2)
    monkeypatch.setattr(W, "THREE", 2)
    monkeypatch.setattr(W, "APP_PAIR", 2)
    monkeypatch.setattr(W, "fetch", lambda url, dst: dst)
    # Every page is another one, or the repeated lines would be left out.
    page = [f"{text}\n{'ب' * (i % 40 + 2)} {'ت' * (i // 40 + 2)}" for text, n in ((RIGHT, 700), (MIXED, 40), (CARELESS, 900), (DARI, 900)) for i in range(n)]
    with lzma.open(tmp_path / "cc100.xz", "wt", encoding="utf-8") as f:
        f.write("\n\n".join(page))
    W.main([str(tmp_path), "--only", "cc100", "--out", str(tmp_path), "--workers", "1"])
    rules = dict(l.split("\t") for l in (tmp_path / "ps_spelling.tsv").read_text(encoding="utf-8").splitlines())
    assert rules["کیږي"] == "کېږي" and rules["دکابل"] == "د کابل" and rules["پدې"] == "په دې" and "ښکلی" not in rules
    text = (tmp_path / "cc100.txt").read_text(encoding="utf-8")
    assert "شهر" not in text and "وایی" not in text

    words = Words(tmp_path / "ps_words.bin")
    n = words.numbers
    assert "کیږي" not in n and "شهر" not in n
    assert words.chance(0, n["کابل"], n["کې"]) > words.chance(0, n["کابل"], n["خلک"])
    data = (tmp_path / "ps_lexicon.bin").read_bytes()
    kind, many, letters, pairs, total = struct.unpack_from("<4sIIId", data)
    assert kind == b"PSL1" and pairs > 5 and data[24 : 24 + letters].decode().split("\n")[:many] == words.words[:many]
    assert len(data) == 24 + (letters + 3) // 4 * 4 + 4 * (many + 1) + 3 * pairs + many

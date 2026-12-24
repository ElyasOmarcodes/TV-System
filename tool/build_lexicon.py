"""Builds assets/ps_lexicon.bin: how Pashto words are written, and which
words follow each other, for lib/captions/spelling.dart.

    xz -dc ps.txt.xz | python3 tool/build_lexicon.py assets/ps_lexicon.bin

ps.txt.xz is the Pashto part of CC-100 (web text from CommonCrawl,
https://data.statmt.org/cc-100/). Only word counts are kept, no text.
"""
import math, re, struct, sys
from collections import Counter
from multiprocessing import Pool

WORD = re.compile(r"[\u0621-\u063a\u0641-\u06d5\u06ee-\u06ef\u064b-\u0655\u0670\u200c]+")
MARKS = re.compile('[\u064b-\u0655\u0670\u0640]')
# Pages that write «کی», «چي» or Arabic ك teach the wrong spelling.
BAD = re.compile('[كىے]|(^| )(کي|چي|چى|دئ|ئې|چی|کی|وایی|کوی)( |$)')
MIN_WORD, MIN_PAIR, MAX_WORDS = 40, 6, 60000

def canon(w):
    return w[:-1].replace('ي', 'ی') + w[-1] if len(w) > 1 else w

def words(line):
    out = []
    for w in WORD.findall(line):
        w = MARKS.sub('', w).strip('\u200c')
        if w: out.append(canon(w))
    return out

def work(lines):
    u, b = Counter(), Counter()
    for l in lines:
        if 'ې' not in l or BAD.search(l): continue
        ws = words(l)
        u.update(ws); b.update(zip(ws, ws[1:]))
    return u, Counter({k: v for k, v in b.items() if v > 1})

def chunks(n=60000):
    c = []
    for l in sys.stdin:
        c.append(l)
        if len(c) >= n: yield c; c = []
    if c: yield c

def q(c): return min(255, round(12 * math.log(c)))

if __name__ == '__main__':
    U, B = Counter(), Counter()
    with Pool() as p:
        for u, b in p.imap_unordered(work, chunks()): U.update(u); B.update(b)
    V = [w for w, c in U.most_common(MAX_WORDS) if c >= MIN_WORD]
    ID = {w: i for i, w in enumerate(V)}
    rows = [[] for _ in V]
    for (a, b), c in B.items():
        if c >= MIN_PAIR and a in ID and b in ID: rows[ID[a]].append((ID[b], c))
    text = '\n'.join(V).encode()
    with open(sys.argv[1], 'wb') as f:
        n = sum(map(len, rows))
        f.write(struct.pack('<4sIIId', b'PSL1', len(V), len(text), n, float(sum(U.values()))))
        f.write(text); f.write(b'\0' * (-len(text) % 4))
        at = 0
        for r in rows: f.write(struct.pack('<I', at)); at += len(r)
        f.write(struct.pack('<I', at))
        for r in rows:
            r.sort(); f.write(struct.pack('<%dH' % len(r), *[i for i, _ in r]))
        f.write(bytes(q(U[w]) for w in V))
        for r in rows: f.write(bytes(q(c) for _, c in r))
    print(len(V), 'words', n, 'pairs')

# The sound net

Trains the small net (31,379 weights) that tells voice, music and telephone
apart (`lib/captions/dsp/scene_net.dart`). It works on 40 mel bands × 3 s,
every half second.

1. `prep.py`: speech (FLEURS ps/fa/en), music (GTZAN-style genre set), noise →
   features. `prep2.py`: speech in echoing rooms.
2. `pseudo.py`, `pseudo2.py`: passages of recorded stations on which an earlier
   net is sure and whose kind is known (a music station, a news voice).
3. `train.py <minutes> <out.pt> <seed> --pseudo`: mixes beds at random
   loudness, telephone filters and codecs, room echo.
4. `export.py <in.pt> lib/captions/dsp/scene_weights.dart`: 8-bit weights as text.

The scripts expect the downloads in `dl/` and the recordings in `raw/`
(16 kHz mono, 16 bit) beside them; neither is in the repository.

Held-out synthetic mixes: voice 98.2 %, music 96.7 %, telephone 98.0 % right.
On recorded stations the analyser also asks whether the pauses of the voice are
filled (see `analyzer.dart`), which halved false music in echoing halls.

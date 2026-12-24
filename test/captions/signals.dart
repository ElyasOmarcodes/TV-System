// Synthetic broadcast audio for the caption engine tests.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tv_system/captions/types.dart';

/// Noise-like carrier made of [count] random sinusoids between [lo] and
/// [hi] Hz (strictly band-limited, unlike filtered noise).
class Carrier {
  Carrier(this.lo, this.hi, {int count = 48, int seed = 1}) {
    final r = math.Random(seed);
    for (var i = 0; i < count; i++) {
      _w.add(2 * math.pi * (lo + r.nextDouble() * (hi - lo)) / kSampleRate);
      _p.add(r.nextDouble() * 2 * math.pi);
    }
  }

  final double lo;
  final double hi;
  final List<double> _w = [];
  final List<double> _p = [];
  int _n = 0;

  double next() {
    var s = 0.0;
    for (var i = 0; i < _w.length; i++) {
      s += math.sin(_w[i] * _n + _p[i]);
    }
    _n++;
    return s / math.sqrt(_w.length / 2);
  }
}

/// Speech-like audio: syllables of 120-220 ms with short gaps and a
/// longer pause every ~1.5 s.
Int16List speechLike(double seconds, {bool phone = false, int seed = 7, double level = 0.25}) {
  final r = math.Random(seed);
  final c = phone ? Carrier(320, 3350, seed: seed) : Carrier(90, 7600, seed: seed);
  final n = (seconds * kSampleRate).round();
  final out = Int16List(n);
  var i = 0;
  var sinceBreath = 0;
  while (i < n) {
    final syl = ((0.12 + r.nextDouble() * 0.1) * kSampleRate).round();
    final amp = level * (0.5 + r.nextDouble() * 0.5);
    for (var k = 0; k < syl && i < n; k++, i++) {
      final env = math.sin(math.pi * k / syl);
      out[i] = (c.next() * env * amp * 32767).clamp(-32768, 32767).toInt();
    }
    sinceBreath += syl;
    final gap = sinceBreath > 1.5 * kSampleRate
        ? ((0.3 + r.nextDouble() * 0.3) * kSampleRate).round()
        : ((0.06 + r.nextDouble() * 0.09) * kSampleRate).round();
    if (sinceBreath > 1.5 * kSampleRate) sinceBreath = 0;
    for (var k = 0; k < gap && i < n; k++, i++) {
      out[i] = (c.next() * 0.002 * 32767).toInt();
    }
  }
  return out;
}

/// Music-like audio: chords of harmonics, steady loudness, no gaps.
Int16List musicLike(double seconds, {double level = 0.2}) {
  final n = (seconds * kSampleRate).round();
  final out = Int16List(n);
  const chords = [
    [220.0, 277.2, 329.6],
    [196.0, 246.9, 293.7],
    [174.6, 220.0, 261.6],
    [246.9, 311.1, 370.0],
  ];
  for (var i = 0; i < n; i++) {
    final t = i / kSampleRate;
    final chord = chords[(t / 0.5).floor() % chords.length];
    var s = 0.0;
    for (final f in chord) {
      for (var h = 1; h <= 8; h++) {
        s += math.sin(2 * math.pi * f * h * t) / h;
      }
    }
    out[i] = (s / 8 * level * 32767).clamp(-32768, 32767).toInt();
  }
  return out;
}

/// [a] with [b] under it.
Int16List mixed(Int16List a, Int16List b) =>
    Int16List.fromList([for (var i = 0; i < a.length; i++) (a[i] + (i < b.length ? b[i] : 0)).clamp(-32768, 32767)]);

Int16List silence(double seconds) => Int16List((seconds * kSampleRate).round());

Int16List concat(List<Int16List> parts) {
  final out = Int16List(parts.fold(0, (n, p) => n + p.length));
  var o = 0;
  for (final p in parts) {
    out.setRange(o, o + p.length, p);
    o += p.length;
  }
  return out;
}

/// Splits into 100 ms blocks.
List<Int16List> blocks(Int16List pcm) => [
      for (var i = 0; i + kBlockSamples <= pcm.length; i += kBlockSamples)
        Int16List.sublistView(pcm, i, i + kBlockSamples),
    ];

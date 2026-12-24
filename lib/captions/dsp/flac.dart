import 'dart:math' as math;
import 'dart:typed_data';

import '../types.dart';

/// Packs 16-bit mono PCM as FLAC.
///
/// Speech becomes about half as big as WAV: a check request goes up twice
/// as fast on a slow line (measured: the same text comes back), and an
/// alert's sound takes half the space.
///
/// Without [keep] nothing is lost. With it, the bits that lie more than
/// [keep] decibels under the sound around them are rounded away: far under
/// the noise of any broadcast, and a third less to send.
Uint8List flacBytes(Int16List pcm, {int sampleRate = kSampleRate, int? keep}) {
  final w = _Bits();
  w.bytes([0x66, 0x4C, 0x61, 0x43]); // "fLaC"
  w.put(0x80, 8); // the only metadata block: STREAMINFO
  w.put(34, 24);
  w.put(_block, 16);
  w.put(_block, 16);
  w.put(0, 24);
  w.put(0, 24);
  w.put(sampleRate, 20);
  w.put(0, 3); // one channel
  w.put(15, 5); // 16 bits
  w.put(0, 4);
  w.put(pcm.length, 32);
  for (var i = 0; i < 16; i++) {
    w.put(0, 8); // no checksum of the whole
  }
  var frame = 0;
  for (var at = 0; at < pcm.length; at += _block) {
    final end = at + _block < pcm.length ? at + _block : pcm.length;
    final part = Int16List.sublistView(pcm, at, end);
    _frame(w, part, frame++, keep == null ? 0 : _spare(part, keep));
  }
  return w.take();
}

const _block = 4096;

/// How many of the lowest bits of [s] lie more than [keep] dB under it.
int _spare(Int16List s, int keep) {
  var sum = 0.0;
  for (final x in s) {
    sum += x * x;
  }
  final rms = math.sqrt(sum / s.length);
  // Rounding to steps of q makes a noise of q / √12.
  final step = rms * math.pow(10, -keep / 20) * math.sqrt(12);
  return step < 2 ? 0 : (math.log(step) / math.ln2).floor().clamp(0, 8);
}

void _frame(_Bits w, Int16List pcm, int number, int spare) {
  final start = w.length;
  var s = pcm;
  if (spare > 0) {
    final half = 1 << (spare - 1), most = 32767 >> spare;
    s = Int16List(pcm.length);
    for (var i = 0; i < s.length; i++) {
      s[i] = math.min((pcm[i] + half) >> spare, most);
    }
  }
  w.put(0xFFF8, 16);
  w.put(7, 4); // the size follows (16 bits)
  w.put(0, 4); // rate as in STREAMINFO
  w.put(0, 4); // mono
  w.put(4, 3); // 16 bits
  w.put(0, 1);
  _utf8(w, number);
  w.put(s.length - 1, 16);
  w.put(_crc8(w.view(start)), 8);

  // The fixed predictor whose errors are smallest.
  var order = 0;
  var best = 1 << 62;
  final r = List<Int32List>.generate(5, (_) => Int32List(s.length));
  r[0].setAll(0, s);
  for (var o = 1; o < 5; o++) {
    for (var i = o; i < s.length; i++) {
      r[o][i] = r[o - 1][i] - r[o - 1][i - 1];
    }
  }
  for (var o = 0; o < 5 && s.length > 4; o++) {
    var sum = 0;
    for (var i = 4; i < s.length; i++) {
      sum += r[o][i].abs();
    }
    if (sum < best) {
      best = sum;
      order = o;
    }
  }
  w.put(0, 1);
  w.put(8 + order, 6);
  if (spare == 0) {
    w.put(0, 1);
  } else {
    w.put(1, 1);
    w.put(1, spare); // so many bits are nought in every sample
  }
  for (var i = 0; i < order; i++) {
    w.put(s[i] & 0xFFFF >> spare, 16 - spare);
  }
  // Rice codes, with their own size for each of 16 parts.
  final parts = s.length == _block ? 4 : 0;
  w.put(0, 2);
  w.put(parts, 4);
  final size = s.length >> parts;
  final e = r[order];
  for (var p = 0; p < 1 << parts; p++) {
    final from = p == 0 ? order : p * size;
    final to = parts == 0 ? s.length : (p + 1) * size;
    var sum = 0;
    for (var i = from; i < to; i++) {
      sum += e[i] >= 0 ? e[i] * 2 : -e[i] * 2 - 1;
    }
    final n = to - from;
    var k = 0;
    while (k < 14 && n << (k + 1) <= sum) {
      k++;
    }
    w.put(k, 4);
    for (var i = from; i < to; i++) {
      final u = e[i] >= 0 ? e[i] * 2 : -e[i] * 2 - 1;
      var q = u >> k;
      while (q >= 24) {
        w.put(0, 24);
        q -= 24;
      }
      w.put(1, q + 1);
      if (k > 0) w.put(u & ((1 << k) - 1), k);
    }
  }
  w.align();
  w.put(_crc16(w.view(start)), 16);
}

void _utf8(_Bits w, int n) {
  if (n < 0x80) {
    w.put(n, 8);
  } else if (n < 0x800) {
    w.put(0xC0 | n >> 6, 8);
    w.put(0x80 | n & 0x3F, 8);
  } else {
    w.put(0xE0 | n >> 12, 8);
    w.put(0x80 | n >> 6 & 0x3F, 8);
    w.put(0x80 | n & 0x3F, 8);
  }
}

int _crc8(Uint8List b) {
  var c = 0;
  for (final x in b) {
    c ^= x;
    for (var i = 0; i < 8; i++) {
      c = c & 0x80 != 0 ? (c << 1 ^ 0x07) & 0xFF : c << 1;
    }
  }
  return c;
}

final Uint16List _table16 = () {
  final t = Uint16List(256);
  for (var i = 0; i < 256; i++) {
    var c = i << 8;
    for (var k = 0; k < 8; k++) {
      c = c & 0x8000 != 0 ? (c << 1 ^ 0x8005) & 0xFFFF : c << 1;
    }
    t[i] = c;
  }
  return t;
}();

int _crc16(Uint8List b) {
  var c = 0;
  for (final x in b) {
    c = (c << 8 & 0xFFFF) ^ _table16[c >> 8 ^ x];
  }
  return c;
}

class _Bits {
  Uint8List _b = Uint8List(1 << 16);
  int length = 0;
  int _acc = 0;
  int _n = 0;

  /// Writes the lowest [n] bits of [v] (n ≤ 32).
  void put(int v, int n) {
    if (n > 24) {
      put(v >> 16, n - 16);
      put(v & 0xFFFF, 16);
      return;
    }
    _acc = _acc << n | v & ((1 << n) - 1);
    _n += n;
    while (_n >= 8) {
      _n -= 8;
      if (length == _b.length) _b = Uint8List(_b.length * 2)..setAll(0, _b);
      _b[length++] = _acc >> _n & 0xFF;
    }
    _acc &= (1 << _n) - 1;
  }

  void bytes(List<int> l) {
    for (final x in l) {
      put(x, 8);
    }
  }

  void align() {
    if (_n > 0) put(0, 8 - _n);
  }

  Uint8List view(int from) => Uint8List.sublistView(_b, from, length);
  Uint8List take() => Uint8List.sublistView(_b, 0, length);
}

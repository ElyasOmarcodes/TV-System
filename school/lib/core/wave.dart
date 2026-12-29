import 'dart:math' as math;
import 'dart:typed_data';

/// The shape of a clip: the loudest moment in each of [bars] equal parts of
/// it, 0 to 1. Whoever corrects a text sees where somebody speaks and goes
/// back to that word. Null for a sound that is not FLAC of one channel.
List<double>? waveOf(Uint8List flac, {int bars = 72}) {
  try {
    final s = _Flac(flac).read();
    if (s.isEmpty) return null;
    final out = List.filled(bars, 0.0);
    for (var i = 0; i < s.length; i++) {
      final k = i * bars ~/ s.length, v = s[i].abs().toDouble();
      if (v > out[k]) out[k] = v;
    }
    final top = out.reduce(math.max);
    if (top == 0) return out;
    // Quiet syllables must be seen beside loud ones.
    return [for (final v in out) math.pow(v / top, 0.6).toDouble()];
  } catch (_) {
    return null;
  }
}

class _Flac {
  _Flac(this._b);
  final Uint8List _b;
  int _at = 0; // in bits

  int _bits(int n) {
    var v = 0;
    while (n > 0) {
      final free = 8 - (_at & 7), take = math.min(free, n);
      v = (v << take) | ((_b[_at >> 3] >> (free - take)) & ((1 << take) - 1));
      _at += take;
      n -= take;
    }
    return v;
  }

  int _signed(int n) {
    final v = _bits(n);
    return v >= 1 << (n - 1) ? v - (1 << n) : v;
  }

  int _zeros() {
    var n = 0;
    while (_bits(1) == 0) {
      n++;
    }
    return n;
  }

  Int32List read() {
    if (_bits(32) != 0x664C6143) throw const FormatException('not FLAC');
    var deep = 16, all = 0;
    while (true) {
      final last = _bits(1) == 1, type = _bits(7), size = _bits(24), next = _at + size * 8;
      if (type == 0) {
        _at += 80 + 20;
        if (_bits(3) != 0) throw const FormatException('more than one channel');
        deep = _bits(5) + 1;
        all = _bits(4) * 0x100000000 + _bits(32);
      }
      _at = next;
      if (last) break;
    }
    final out = Int32List(all);
    var done = 0;
    while (done < all) {
      final s = _frame(deep);
      for (final v in s) {
        if (done < all) out[done++] = v;
      }
    }
    return out;
  }

  Int32List _frame(int deep) {
    if (_bits(14) != 0x3FFE) throw const FormatException('lost');
    _at += 2;
    final size = _bits(4), rate = _bits(4);
    if (_bits(4) != 0) throw const FormatException('more than one channel');
    final own = _bits(3);
    _at += 1;
    // The number of the frame, as long as its first byte says.
    final first = _bits(8);
    for (var m = 0x40; first >= 0xC0 && first & m != 0; m >>= 1) {
      _at += 8;
    }
    final n = switch (size) {
      1 => 192,
      6 => _bits(8) + 1,
      7 => _bits(16) + 1,
      < 6 => 576 << (size - 2),
      _ => 256 << (size - 8),
    };
    _at += switch (rate) { 12 => 8, 13 || 14 => 16, _ => 0 };
    _at += 8;
    final s = _part(n, switch (own) { 1 => 8, 2 => 12, 4 => 16, 5 => 20, 6 => 24, _ => deep });
    _at = (_at + 7) & ~7;
    _at += 16;
    return s;
  }

  Int32List _part(int n, int deep) {
    _at += 1;
    final type = _bits(6);
    final spare = _bits(1) == 1 ? _zeros() + 1 : 0;
    deep -= spare;
    final s = Int32List(n);
    if (type == 0) {
      s.fillRange(0, n, _signed(deep));
    } else if (type == 1) {
      for (var i = 0; i < n; i++) {
        s[i] = _signed(deep);
      }
    } else {
      final fixed = type < 32, order = fixed ? type - 8 : type - 31;
      if (order < 0 || (fixed && order > 4)) throw const FormatException('unknown');
      for (var i = 0; i < order; i++) {
        s[i] = _signed(deep);
      }
      var by = const [<int>[], [1], [2, -1], [3, -3, 1], [4, -6, 4, -1]][fixed ? order : 0], down = 0;
      if (!fixed) {
        final fine = _bits(4) + 1;
        down = _signed(5);
        by = [for (var i = 0; i < order; i++) _signed(fine)];
      }
      _rest(s, order);
      for (var i = order; i < n; i++) {
        var sum = 0;
        for (var k = 0; k < order; k++) {
          sum += by[k] * s[i - 1 - k];
        }
        s[i] += sum >> down;
      }
    }
    if (spare > 0) {
      for (var i = 0; i < n; i++) {
        s[i] <<= spare;
      }
    }
    return s;
  }

  void _rest(Int32List s, int order) {
    final wide = _bits(2) == 1 ? 5 : 4, parts = 1 << _bits(4), each = s.length ~/ parts;
    var i = order;
    for (var p = 0; p < parts; p++) {
      final k = _bits(wide), end = (p + 1) * each;
      if (k == (1 << wide) - 1) {
        final raw = _bits(5);
        for (; i < end; i++) {
          s[i] = raw == 0 ? 0 : _signed(raw);
        }
      } else {
        for (; i < end; i++) {
          final v = (_zeros() << k) | _bits(k);
          s[i] = (v >> 1) ^ -(v & 1);
        }
      }
    }
  }
}

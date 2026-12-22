import 'dart:math' as math;
import 'dart:typed_data';

/// Radix-2 FFT for power spectra of real frames (size 512 in the analyser).
class PowerFft {
  PowerFft(this.size)
      : assert(size > 1 && (size & (size - 1)) == 0, 'size must be 2^k'),
        _re = Float64List(size),
        _im = Float64List(size),
        _cos = Float64List(size ~/ 2),
        _sin = Float64List(size ~/ 2),
        _rev = Int32List(size) {
    for (var i = 0; i < size ~/ 2; i++) {
      _cos[i] = math.cos(-2 * math.pi * i / size);
      _sin[i] = math.sin(-2 * math.pi * i / size);
    }
    var bits = 0;
    while ((1 << bits) < size) {
      bits++;
    }
    for (var i = 0; i < size; i++) {
      var r = 0;
      for (var b = 0; b < bits; b++) {
        if ((i >> b) & 1 == 1) r |= 1 << (bits - 1 - b);
      }
      _rev[i] = r;
    }
  }

  final int size;
  final Float64List _re;
  final Float64List _im;
  final Float64List _cos;
  final Float64List _sin;
  final Int32List _rev;

  /// Writes |X[k]|² for k = 0..size/2 into [out] (length size/2 + 1).
  /// [input] may be shorter than [size]; the rest is zero.
  void power(Float64List input, Float64List out) {
    final n = size;
    for (var i = 0; i < n; i++) {
      final j = _rev[i];
      _re[j] = i < input.length ? input[i] : 0.0;
      _im[j] = 0.0;
    }
    for (var len = 2; len <= n; len <<= 1) {
      final half = len >> 1;
      final step = n ~/ len;
      for (var start = 0; start < n; start += len) {
        for (var k = 0; k < half; k++) {
          final wr = _cos[k * step];
          final wi = _sin[k * step];
          final a = start + k;
          final b = a + half;
          final xr = _re[b] * wr - _im[b] * wi;
          final xi = _re[b] * wi + _im[b] * wr;
          _re[b] = _re[a] - xr;
          _im[b] = _im[a] - xi;
          _re[a] += xr;
          _im[a] += xi;
        }
      }
    }
    for (var k = 0; k <= n ~/ 2; k++) {
      out[k] = _re[k] * _re[k] + _im[k] * _im[k];
    }
  }
}

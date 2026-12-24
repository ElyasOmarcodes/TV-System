import 'dart:math' as math;
import 'dart:typed_data';

/// Turns the raw radio samples of an RTL-SDR stick into sound: broadcast
/// FM (75 kHz deviation) → 48 kHz mono, 16 bit.
///
/// With [wide] the stick runs at 960 kS/s, tuned 240 kHz beside the
/// station, so that the spike every such stick has in its middle is not in
/// the sound; without it at 240 kS/s, a quarter of the data, for a stick
/// that is reached over a network.
class FmDemodulator {
  FmDemodulator({this.wide = true})
      : _pre = wide ? _lowpass(32, 105000 / 960000) : Float64List(0),
        _audio = _lowpass(120, 15500 / 240000) {
    _preI = Float64List(_pre.length);
    _preQ = Float64List(_pre.length);
    _hist = Float64List(_audio.length);
  }

  final bool wide;
  static const audioRate = 48000;
  int get sampleRate => wide ? 960000 : 240000;

  /// Where the stick is tuned to hear [hz].
  int centre(int hz) => wide ? hz + 240000 : hz;

  final Float64List _pre;
  final Float64List _audio;
  late final Float64List _preI, _preQ, _hist;
  int _preAt = 0, _phase = 0, _keep = 0, _histAt = 0, _audioKeep = 0;
  double _li = 1, _lq = 0, _de = 0;
  int? _odd;

  double _sum = 0, _sum2 = 0, _turn = 0;
  int _n = 0;

  /// How clean the station is, 0–1, since the last question: an FM signal
  /// has a steady strength, noise has not. Tuned one step beside a station
  /// the strength is steady too, but the wave turns all the time.
  double takeQuality() {
    if (_n == 0) return 0;
    final mean = _sum / _n;
    final dev = math.sqrt(math.max(0, _sum2 / _n - mean * mean));
    final beside = (_turn / _n).abs() * 240000 / (2 * math.pi); // Hz
    _sum = _sum2 = _turn = 0;
    _n = 0;
    if (mean <= 0) return 0;
    final off = ((beside - 25000) / 50000).clamp(0.0, 1.0);
    return (1 - dev / mean / 0.52).clamp(0.0, 1.0) * (1 - off);
  }

  static Float64List _lowpass(int taps, double cut) {
    final h = Float64List(taps);
    var sum = 0.0;
    for (var i = 0; i < taps; i++) {
      final x = i - (taps - 1) / 2;
      final s = x == 0 ? 2 * cut : math.sin(2 * math.pi * cut * x) / (math.pi * x);
      h[i] = s * (0.54 - 0.46 * math.cos(2 * math.pi * i / (taps - 1)));
      sum += h[i];
    }
    for (var i = 0; i < taps; i++) {
      h[i] /= sum;
    }
    return h;
  }

  /// [iq]: unsigned bytes, I and Q in turn.
  Int16List process(Uint8List iq) {
    final out = Int16List(iq.length ~/ (wide ? 40 : 10) + 2);
    var o = 0;
    var i = 0;
    int? first = _odd;
    _odd = null;
    if (first == null && iq.length.isOdd || first != null && iq.length.isEven) {
      _odd = iq[iq.length - 1];
    }
    final end = _odd == null ? iq.length : iq.length - 1;
    // 50 µs de-emphasis, as in Asia and Europe.
    final a = 1 - math.exp(-1 / (audioRate * 50e-6));
    const gain = 240000 / (2 * math.pi * 75000) * 26000;
    while (i < end) {
      final int bi, bq;
      if (first != null) {
        bi = first;
        first = null;
        bq = iq[i++];
      } else {
        bi = iq[i];
        bq = iq[i + 1];
        i += 2;
      }
      var x = bi - 127.4, y = bq - 127.4;
      if (wide) {
        // The station is 240 kHz below the middle: turn it there (a
        // quarter turn per sample), keep 105 kHz each side, every 4th.
        switch (_phase) {
          case 1:
            final t = x;
            x = -y;
            y = t;
          case 2:
            x = -x;
            y = -y;
          case 3:
            final t = x;
            x = y;
            y = -t;
        }
        _phase = (_phase + 1) & 3;
        _preI[_preAt] = x;
        _preQ[_preAt] = y;
        _preAt = (_preAt + 1) & 31;
        if (++_keep < 4) continue;
        _keep = 0;
        x = 0;
        y = 0;
        for (var k = 0; k < 32; k++) {
          final h = _pre[k], p = (_preAt + k) & 31;
          x += h * _preI[p];
          y += h * _preQ[p];
        }
      }
      final m = math.sqrt(x * x + y * y);
      _sum += m;
      _sum2 += m * m;
      _n++;
      // How far the wave turned since the last sample is the sound.
      final d = math.atan2(y * _li - x * _lq, x * _li + y * _lq);
      _li = x;
      _lq = y;
      _turn += d;
      _hist[_histAt] = d;
      _histAt = _histAt + 1 == 120 ? 0 : _histAt + 1;
      if (++_audioKeep < 5) continue;
      _audioKeep = 0;
      var s = 0.0;
      var p = _histAt;
      for (var k = 0; k < 120; k++) {
        s += _audio[k] * _hist[p];
        if (++p == 120) p = 0;
      }
      _de += a * (s - _de);
      final v = (_de * gain).round();
      out[o++] = v > 32767 ? 32767 : (v < -32768 ? -32768 : v);
    }
    return Int16List.sublistView(out, 0, o);
  }
}

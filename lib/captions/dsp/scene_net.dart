import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../types.dart';
import 'fft.dart';
import 'scene_weights.dart';
import 'voices.dart';

/// Keeps the last three seconds as a picture of 40 tone bands and asks the
/// net what it hears.
class SceneEar {
  static const frames = 150; // 3 s
  static const bands = 40;

  /// Frames between two decisions (0.5 s).
  static const hop = 25;

  final _mel = Float32List(frames * bands); // a ring of frames
  int _n = 0;

  void add(Float64List spectrum) {
    final o = (_n % frames) * bands;
    for (var b = 0; b < bands; b++) {
      final (from, w) = _bank[b];
      var s = 0.0;
      for (var i = 0; i < w.length; i++) {
        s += spectrum[from + i] * w[i];
      }
      _mel[o + b] = math.log(s + 1e-9);
    }
    _n++;
  }

  /// The last frame as [Sketch] bytes.
  void pack(Uint8List out, int offset) {
    final o = ((_n - 1) % frames) * bands;
    for (var b = 0; b < bands; b++) {
      out[offset + b] = Sketch.pack(_mel[o + b]);
    }
  }

  /// Voice, music, telephone line; null in the first three seconds.
  (double, double, double)? listen() {
    if (_n < frames) return null;
    final x = Float32List(frames * bands); // frame by frame, oldest first
    final first = (_n % frames) * bands;
    x.setRange(0, x.length - first, _mel, first);
    x.setRange(x.length - first, x.length, _mel);
    var mean = 0.0;
    for (final v in x) {
      mean += v;
    }
    mean /= x.length;
    for (var i = 0; i < x.length; i++) {
      final v = x[i] - mean;
      x[i] = (v < -10 ? -10 : v) / 3;
    }
    return SceneNet.shared.run(x);
  }

  /// How sure the net is of a voice anywhere in [pcm] (at least 0.5 s).
  static double voiceIn(Int16List pcm) {
    const frame = 320;
    final n = pcm.length ~/ frame;
    if (n < 25) return 1;
    final ear = SceneEar();
    final fft = PowerFft(512);
    final buf = Float64List(frame), spec = Float64List(257);
    var sum = 0.0;
    var count = 0;
    // A short clip is heard several times over.
    final all = n < frames ? ((frames + n - 1) ~/ n) * n : n;
    for (var f = 0; f < all; f++) {
      final o = (f % n) * frame;
      for (var i = 0; i < frame; i++) {
        buf[i] = pcm[o + i] / 32768.0 * _hann[i];
      }
      fft.power(buf, spec);
      ear.add(spec);
      if (f + 1 >= frames && (f + 1 - frames) % (hop * 2) == 0) {
        sum += ear.listen()!.$1;
        count++;
      }
    }
    return count == 0 ? 1 : sum / count;
  }

  static final _hann = Float64List.fromList(
      [for (var i = 0; i < 320; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / 319)]);

  /// Triangles on the mel scale, 60–7900 Hz, each with weight 1 in all.
  static final List<(int, Float32List)> _bank = () {
    double mel(double f) => 2595 * math.log(1 + f / 700) / math.ln10;
    double hz(double m) => 700 * (math.pow(10, m / 2595) - 1).toDouble();
    const bin = kSampleRate / 512;
    final lo = mel(60), hi = mel(7900);
    final e = [for (var i = 0; i < bands + 2; i++) hz(lo + (hi - lo) * i / (bands + 1))];
    return [
      for (var b = 0; b < bands; b++)
        () {
          final w = <double>[
            for (var k = 0; k <= 256; k++)
              math.max(0.0, math.min((k * bin - e[b]) / (e[b + 1] - e[b]), (e[b + 2] - k * bin) / (e[b + 2] - e[b + 1]))),
          ];
          var from = w.indexWhere((v) => v > 0);
          if (from < 0) {
            from = (e[b + 1] / bin).round();
            return (from, Float32List.fromList([1]));
          }
          final to = w.lastIndexWhere((v) => v > 0) + 1;
          final sum = w.reduce((x, y) => x + y);
          return (from, Float32List.fromList([for (var k = from; k < to; k++) w[k] / sum]));
        }(),
    ];
  }();
}

/// Three layers over time, then the mean and the highest of each channel
/// through two small full layers. Trained by tool/scene_net (PyTorch);
/// weights in 8 bits with one scale for each output.
class SceneNet {
  SceneNet._(this._layers);

  static final shared = SceneNet._(_read());

  final List<_Layer> _layers;

  static List<_Layer> _read() {
    final bytes = base64Decode(sceneWeights);
    final d = ByteData.sublistView(bytes);
    var o = 1;
    return [
      for (var l = 0; l < bytes[0]; l++)
        () {
          final outs = d.getUint16(o, Endian.little), ins = d.getUint16(o + 2, Endian.little);
          final size = bytes[o + 4], stride = bytes[o + 5];
          o += 6;
          final bias = Float32List(outs), w = Float32List(outs * ins * size);
          for (var i = 0; i < outs; i++) {
            bias[i] = d.getFloat32(o, Endian.little);
            final scale = d.getFloat32(o + 4, Endian.little);
            o += 8;
            for (var k = 0; k < ins * size; k++) {
              w[i * ins * size + k] = d.getInt8(o++) * scale;
            }
          }
          return _Layer(outs, ins, size, stride, w, bias);
        }(),
    ];
  }

  (double, double, double) run(Float32List x) {
    var t = SceneEar.frames;
    var v = x;
    for (final l in _layers.take(3)) {
      (v, t) = l.over(v, t);
    }
    final c = _layers[2].outs;
    final h = Float32List(2 * c);
    for (var i = 0; i < c; i++) {
      var sum = 0.0, top = 0.0;
      for (var f = 0; f < t; f++) {
        final a = v[f * c + i];
        sum += a;
        if (a > top) top = a;
      }
      h[i] = sum / t;
      h[c + i] = top;
    }
    final (a, _) = _layers[3].over(h, 1);
    final (y, _) = _layers[4].over(a, 1, last: true);
    double p(double z) => 1 / (1 + math.exp(-z));
    return (p(y[0]), p(y[1]), p(y[2]));
  }
}

class _Layer {
  _Layer(this.outs, this.ins, this.size, this.stride, this.w, this.bias);

  final int outs, ins, size, stride;

  /// For each output, [size] steps of [ins] weights.
  final Float32List w, bias;

  (Float32List, int) over(Float32List x, int frames, {bool last = false}) {
    final t = (frames - size) ~/ stride + 1;
    final y = Float32List(t * outs);
    final span = ins * size;
    for (var f = 0; f < t; f++) {
      final from = f * stride * ins;
      for (var o = 0; o < outs; o++) {
        var s = 0.0;
        final at = o * span;
        for (var k = 0; k < span; k++) {
          s += x[from + k] * w[at + k];
        }
        s += bias[o];
        y[f * outs + o] = last || s > 0 ? s : 0;
      }
    }
    return (y, t);
  }
}

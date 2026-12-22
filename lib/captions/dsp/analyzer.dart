import 'dart:math' as math;
import 'dart:typed_data';

import '../types.dart';
import 'fft.dart';

/// Listens to 16 kHz PCM and tells, every 100 ms block, how loud it is,
/// whether someone is speaking, and what is on air: speech, music,
/// silence, or a caller on the phone.
///
/// Classic broadcast-monitoring features, cheap enough for a phone
/// (5 FFTs of 512 points per block):
/// - speech vs music: speech has syllables and short pauses, so its
///   loudness swings (standard deviation of frame dB over 1 s) and many
///   frames fall below half the mean energy ("low energy frame ratio");
///   music fills the pauses. Measured on Afghan radio and TV streams
///   (RTA, Taranum, Shariat, Afghanistan International): speech 8-14 dB
///   swing and 0.43-0.52 low-energy ratio, music 4 dB and 0.25.
/// - phone callers: telephone audio has no energy above ~3.4 kHz and
///   below ~300 Hz. Some stations encode their whole stream narrowband,
///   so the detector compares with the channel's own studio sound and
///   only fires on a clear drop from it.
class AudioAnalyzer {
  AudioAnalyzer();

  static const int _frame = 320; // 20 ms
  static const int _framesPerBlock = kBlockSamples ~/ _frame; // 5
  static const int _framesPerWindow = 50; // 1 s
  static const int _historyFrames = 150; // 3 s, for the noise floor

  final PowerFft _fft = PowerFft(512);
  final Float64List _win = _hann(_frame);
  final Float64List _buf = Float64List(_frame);
  final Float64List _spec = Float64List(257);

  // Frame history (dB) for the noise floor.
  final Float64List _hist = Float64List(_historyFrames)..fillRange(0, _historyFrames, -90);
  int _histPos = 0;
  double _floor = -90;

  // Current 1 s window.
  final List<double> _wDb = [];
  final List<double> _wHf = [];
  final List<double> _wLow = [];

  // Decisions.
  final List<double> _scores = [];
  double _smoothed = 0.5;
  AudioScene _scene = AudioScene.unknown;
  AudioScene _base = AudioScene.unknown;
  int _silent = 0;
  int _musicVotes = 0;
  int _speechVotes = 0;

  // Phone detection against the channel's own studio sound.
  double? _hfBase;
  double? _lowBase;
  int _phoneVotes = 0;
  int _widebandVotes = 0;
  bool _phone = false;

  AudioScene get scene => _scene;
  double get speechScore => _smoothed;
  double get noiseFloorDb => _floor;

  /// Analyses one block (normally [kBlockSamples] samples).
  BlockInfo analyze(Int16List block) {
    _floor = _percentile(_hist, 0.1);
    var voicedFrames = 0;
    var energySum = 0.0;
    var frames = 0;
    for (var f = 0; f + _frame <= block.length; f += _frame) {
      final (energy, voiced) = _frameOf(block, f);
      energySum += energy;
      frames++;
      if (voiced) voicedFrames++;
    }
    final db = frames == 0 ? -90.0 : _db(energySum / frames);
    return BlockInfo(
      db: db,
      voiced: frames == 0 ? 0 : voicedFrames / frames,
      scene: _scene,
      speechScore: _smoothed,
    );
  }

  (double energy, bool voiced) _frameOf(Int16List s, int offset) {
    var e = 0.0;
    for (var i = 0; i < _frame; i++) {
      final x = s[offset + i] / 32768.0;
      e += x * x;
      _buf[i] = x * _win[i];
    }
    e = e / _frame + 1e-10;
    final db = _db(e);
    _hist[_histPos] = db;
    _histPos = (_histPos + 1) % _historyFrames;
    // Voice activity: clearly above the recent floor. 6 dB still catches
    // a presenter talking over a music bed.
    final voiced = db > _floor + 6 && db > -50;

    _fft.power(_buf, _spec);
    var low = 0.0, mid = 0.0, hi = 0.0;
    for (var k = 2; k <= 7; k++) {
      low += _spec[k]; // 62-219 Hz
    }
    for (var k = 8; k <= 108; k++) {
      mid += _spec[k]; // 250-3375 Hz
    }
    for (var k = 116; k <= 249; k++) {
      hi += _spec[k]; // 3625-7781 Hz
    }
    _wDb.add(db);
    if (voiced) {
      final m = mid + 1e-12;
      _wHf.add(hi / (m + hi));
      _wLow.add(low / (low + m));
    }
    if (_wDb.length >= _framesPerWindow) _decide();
    return (e, voiced);
  }

  void _decide() {
    final n = _wDb.length;
    var mean = 0.0;
    var linMean = 0.0;
    var peak = -200.0;
    for (final d in _wDb) {
      mean += d;
      linMean += math.pow(10, d / 10);
      if (d > peak) peak = d;
    }
    mean /= n;
    linMean /= n;
    var varSum = 0.0;
    var lowEnergy = 0;
    for (final d in _wDb) {
      varSum += (d - mean) * (d - mean);
      if (math.pow(10, d / 10) < 0.5 * linMean) lowEnergy++;
    }
    final dbStd = math.sqrt(varSum / n);
    final lef = lowEnergy / n;
    final score = 0.6 * _clamp((dbStd - 5) / 5) + 0.4 * _clamp((lef - 0.25) / 0.2);

    _scores.add(score);
    if (_scores.length > 3) _scores.removeAt(0);
    _smoothed = _scores.reduce((a, b) => a + b) / _scores.length;

    // Silence: by absolute loudness only. (Steady music has no frames
    // above its own floor, yet it is not silence.)
    if (mean < -50 || peak < -45) {
      _silent++;
    } else {
      _silent = 0;
    }

    // Speech or music, with hysteresis: entering music needs 2 windows in
    // a row (about 3-4 s with the smoothing), back to speech needs 1.
    if (_smoothed < 0.3) {
      _musicVotes++;
      _speechVotes = 0;
    } else if (_smoothed > 0.5) {
      _speechVotes++;
      _musicVotes = 0;
    }
    if (_base != AudioScene.music && _musicVotes >= 2) {
      _base = AudioScene.music;
    } else if (_base != AudioScene.speech && _speechVotes >= 1) {
      _base = AudioScene.speech;
    } else if (_base == AudioScene.unknown && _scores.length >= 2) {
      _base = AudioScene.speech; // undecided: never drop possible speech
    }

    // Phone caller: a clear drop from the channel's studio bandwidth.
    if (_base == AudioScene.speech && _wHf.length >= 10) {
      final hf = _median(_wHf);
      final low = _median(_wLow);
      final hfBase = _hfBase;
      final lowBase = _lowBase;
      if (hfBase == null || lowBase == null) {
        _hfBase = hf;
        _lowBase = low;
      } else {
        final wideband = hfBase > 0.003;
        final drop = wideband && hf < 0.15 * hfBase && low < 0.35 * lowBase;
        if (drop) {
          _phoneVotes++;
          _widebandVotes = 0;
        } else {
          _phoneVotes = 0;
          if (hf > 0.4 * hfBase) _widebandVotes++;
        }
        if (!_phone && _phoneVotes >= 3) _phone = true;
        if (_phone && _widebandVotes >= 2) _phone = false;
        if (!_phone && !drop) {
          // Learn the studio sound slowly.
          _hfBase = hfBase * 0.95 + hf * 0.05;
          _lowBase = lowBase * 0.95 + low * 0.05;
        }
      }
    }

    if (_silent >= 2) {
      _scene = AudioScene.silence;
    } else if (_base == AudioScene.speech && _phone) {
      _scene = AudioScene.phone;
    } else {
      _scene = _base;
    }

    _wDb.clear();
    _wHf.clear();
    _wLow.clear();
  }

  static double _db(double energy) => 10 * math.log(energy) / math.ln10;

  static double _clamp(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  static double _median(List<double> v) {
    final s = [...v]..sort();
    return s[s.length ~/ 2];
  }

  static double _percentile(Float64List v, double p) {
    final s = Float64List.fromList(v)..sort();
    return s[(p * (s.length - 1)).round()];
  }

  static Float64List _hann(int n) {
    final w = Float64List(n);
    for (var i = 0; i < n; i++) {
      w[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / (n - 1));
    }
    return w;
  }

  /// Frames of [_frame] samples per block (for tests).
  static int get framesPerBlock => _framesPerBlock;

  /// The speech score (0 music … 1 speech) of a whole clip, from its own
  /// loudness swings. Scene labels lag by a second or two after a song
  /// ends; this does not, so a presenter's first words are not dropped.
  static double speechScoreOf(Int16List pcm) {
    final dbs = <double>[];
    for (var f = 0; f + _frame <= pcm.length; f += _frame) {
      var e = 0.0;
      for (var i = 0; i < _frame; i++) {
        final x = pcm[f + i] / 32768.0;
        e += x * x;
      }
      dbs.add(_db(e / _frame + 1e-10));
    }
    if (dbs.length < 10) return 1;
    var mean = 0.0, lin = 0.0;
    for (final d in dbs) {
      mean += d;
      lin += math.pow(10, d / 10);
    }
    mean /= dbs.length;
    lin /= dbs.length;
    var v = 0.0;
    var low = 0;
    for (final d in dbs) {
      v += (d - mean) * (d - mean);
      if (math.pow(10, d / 10) < 0.5 * lin) low++;
    }
    final std = math.sqrt(v / dbs.length);
    final lef = low / dbs.length;
    return 0.6 * _clamp((std - 5) / 5) + 0.4 * _clamp((lef - 0.25) / 0.2);
  }
}

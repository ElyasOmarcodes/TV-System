import 'dart:math' as math;
import 'dart:typed_data';

import '../types.dart';
import 'fft.dart';
import 'scene_net.dart';
import 'voices.dart';

/// Listens to 16 kHz PCM and tells, every 100 ms block, how loud it is,
/// whether someone is speaking, and what is on air: speech, music, speech
/// over music, a caller on the phone, or silence.
///
/// The scene comes from a small neural net ([SceneNet], 31,000 weights)
/// that hears the last three seconds twice a second and says separately
/// how sure it is of a voice, of music and of a telephone line. Those are
/// smoothed, and each has to be clear for a moment before the scene
/// changes, so a pause or a jingle's first note does not flip it.
///
/// A telephone is told by its edge: above 4 kHz nothing is left ([ToneEdge]
/// over the last seconds). A dark voice or an old tape has no such edge.
/// Some stations send everything like that: a call is only found where
/// higher tones were heard before.
class AudioAnalyzer {
  AudioAnalyzer();

  static const int _frame = 320; // 20 ms
  static const int _framesPerBlock = kBlockSamples ~/ _frame; // 5
  static const int _historyFrames = 150; // 3 s, for the noise floor

  /// A decision is about this long before the newest sound: the net hears
  /// what comes after a moment too.
  static const int lag = kSampleRate * 5 ~/ 4;

  /// The telephone is found by the look of several seconds.
  static int lagOf(AudioScene s) => s == AudioScene.phone ? kSampleRate * 7 ~/ 2 : lag;

  final PowerFft _fft = PowerFft(512);
  final Float64List _win = _hann(_frame);
  final Float64List _buf = Float64List(_frame);
  final Float64List _spec = Float64List(257);
  final _ear = SceneEar();

  // Frame history (dB) for the noise floor.
  final Float64List _hist = Float64List(_historyFrames)..fillRange(0, _historyFrames, -90);
  int _histPos = 0;

  // 6 s of the same, for how deep the pauses are.
  final Float64List _long = Float64List(300)..fillRange(0, 300, -90);
  int _longCount = 0;
  double _floor = -90;

  // Since the last decision.
  final List<double> _wDb = [];

  // The tone bands of this block, and of the last seconds.
  Uint8List _sketch = Uint8List(_framesPerBlock * Sketch.bands);
  int _sketched = 0;
  final _late = <Uint8List>[];
  static const _lateBlocks = 50;

  AudioScene _scene = AudioScene.unknown;
  AudioScene _next = AudioScene.unknown;
  int _votes = 0;
  double? _s, _m; // voice, music: smoothed
  bool _voice = true, _music = false;
  PhoneSign _phone = PhoneSign.none;
  bool _filled = true;
  int _silent = 0;
  int _wide = 0;
  double _tune = 0; // music, over the last ten seconds

  /// What the net said last: voice and music (0–1).
  (double, double) get heard => (_s ?? 0.5, _m ?? 0);

  AudioScene get scene => _scene;
  double get speechScore => _s ?? 0.5;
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
    final sketch = _sketched == frames ? _sketch : Uint8List.sublistView(_sketch, 0, frames * Sketch.bands);
    _sketch = Uint8List(_framesPerBlock * Sketch.bands);
    _sketched = 0;
    _late.add(sketch);
    if (_late.length > _lateBlocks) _late.removeAt(0);
    return BlockInfo(
      db: db,
      voiced: frames == 0 ? 0 : voicedFrames / frames,
      scene: _scene,
      speechScore: speechScore,
      musicScore: _m ?? 0,
      sketch: sketch,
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
    _long[_longCount++ % _long.length] = db;
    // Voice activity: clearly above the recent floor. 6 dB still catches
    // a presenter talking over a music bed.
    final voiced = db > _floor + 6 && db > -60;

    _fft.power(_buf, _spec);
    _ear.add(_spec);
    if (_sketched < _framesPerBlock) _ear.pack(_sketch, _sketched++ * Sketch.bands);
    _wDb.add(db);
    if (_wDb.length >= SceneEar.hop) _decide();
    return (e, voiced);
  }

  void _decide() {
    var mean = 0.0, peak = -200.0;
    for (final d in _wDb) {
      mean += d;
      if (d > peak) peak = d;
    }
    mean /= _wDb.length;
    // Some stations are very quiet: then the net has to hear nothing too.
    final still = mean < -64 || peak < -58 || ((mean < -52 || peak < -47) && speechScore < 0.4 && (_m ?? 0) < 0.4);
    _silent = still ? _silent + 1 : 0;
    _wDb.clear();

    final p = _ear.listen();
    if (p == null) {
      if (_silent >= 3) _scene = AudioScene.silence;
      return;
    }
    double mix(double? old, double now) => old == null ? now : old + (now - old) * 0.55;
    final s = _s = mix(_s, p.$1), m = _m = mix(_m, p.$2);
    _voice = _voice ? s > 0.35 : s > 0.55;
    _music = _music ? m > 0.4 : m > 0.62;
    // Music under a voice fills its pauses. In an echoing hall the net may
    // take the echo for music, but there the pauses are deep: on recorded
    // stations 12 to 22 dB under a news bed, 25 and more without one.
    if (_longCount >= _long.length) {
      final depth = _percentile(_long, 0.9) - _percentile(_long, 0.08);
      _filled = _filled ? depth < 28 : depth < 24;
    }
    final narrow = _silent > 0 ? null : _telephone();
    if (narrow == PhoneSign.none) _wide++;
    if (_silent == 0) {
      _phone = _voice && _wide >= 3 ? narrow ?? _phone : PhoneSign.none;
      // Music that has lost its top, or has no bass, is no caller. (The net
      // now and then takes a voice without its ground tone for music.)
      _tune = _tune + (m - _tune) * 0.1;
      if (_phone == PhoneSign.dull ? m >= 0.5 : _tune >= 0.85) _phone = PhoneSign.none;
    } else if (_silent >= 6) {
      _phone = PhoneSign.none;
    }

    final now = _silent >= 3
        ? AudioScene.silence
        : _phone != PhoneSign.none
            ? AudioScene.phone
            : _voice
                ? (_music && _filled ? AudioScene.bed : AudioScene.speech)
                : _music || m > 0.3
                    ? AudioScene.music
                    // Street noise, applause: as before, never lose speech.
                    : _scene == AudioScene.unknown || _scene == AudioScene.silence
                        ? AudioScene.speech
                        : _scene;
    if (now == _scene) {
      _votes = 0;
    } else {
      _votes = now == _next ? _votes + 1 : 1;
      _next = now;
      // Voices are taken up at once; the rest must last a little.
      final needed = switch (now) {
        AudioScene.silence => 1,
        AudioScene.speech => _scene == AudioScene.bed || _scene == AudioScene.phone ? 3 : 1,
        AudioScene.phone || AudioScene.bed => _scene == AudioScene.music ? 2 : 3,
        _ => 3,
      };
      if (_votes >= needed || _scene == AudioScene.unknown) {
        _scene = now;
        _votes = 0;
      }
    }
  }

  PhoneSign? _telephone() {
    if (_late.length < 30) return null;
    final all = Uint8List(_late.fold(0, (n, b) => n + b.length));
    var o = 0;
    for (final b in _late) {
      all.setAll(o, b);
      o += b.length;
    }
    return (ToneEdge()..add(all)).telephone(before: _phone);
  }

  static double _db(double energy) => 10 * math.log(energy) / math.ln10;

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

  /// How sure the net is of a voice in a whole clip (0–1). Scene labels
  /// lag by a second or two after a song ends; this does not, so a
  /// presenter's first words are not dropped.
  static double speechScoreOf(Int16List pcm) => SceneEar.voiceIn(pcm);
}

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'flac.dart';

/// The microphone: 16 kHz, one channel, untouched by the phone's own
/// filters (the model has to learn from real rooms).
class Microphone {
  AudioRecorder? _r;

  static const rate = 16000;

  /// The sound as it comes; null when the person did not allow it.
  Future<Stream<Uint8List>?> open() async {
    final r = _r = AudioRecorder();
    if (!await r.hasPermission()) return null;
    unawaited(WakelockPlus.enable().catchError((_) {})); // a phone that sleeps does not hear
    return r.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: rate, numChannels: 1));
  }

  Future<void> pause() async => _r?.pause();
  Future<void> resume() async => _r?.resume();

  Future<void> close() async {
    final r = _r;
    _r = null;
    unawaited(WakelockPlus.disable().catchError((_) {}));
    try {
      await r?.stop();
      await r?.dispose();
    } catch (_) {} // it was never open
  }
}

enum VoiceState { off, on, paused, done, failed }

/// One recording: begun, paused, ended, and packed for the way.
class VoiceRecording extends ChangeNotifier {
  VoiceRecording(this._mic);

  final Microphone _mic;
  final _bytes = BytesBuilder(copy: true);
  StreamSubscription<Uint8List>? _sub;
  bool _gone = false;

  static const longest = Duration(minutes: 20);

  VoiceState state = VoiceState.off;
  String? error;

  /// How loud it is now, 0 to 1.
  double level = 0;

  /// The loudest it was: a microphone that hears nothing shows at once.
  double peak = 0;

  Duration get length => Duration(milliseconds: _bytes.length ~/ 2 * 1000 ~/ Microphone.rate);

  Future<void> start() async {
    try {
      final sound = await _mic.open();
      if (_gone) return await _mic.close();
      if (sound == null) {
        await _mic.close();
        return _set(VoiceState.failed, 'اپ ته د مایکروفون اجازه ورکړئ: د تلیفون تنظیمات ← اپونه ← د سمّاع ښوونځی ← اجازې.');
      }
      _sub = sound.listen(_hear, onError: (_) => stop());
      _set(VoiceState.on);
    } catch (e) {
      debugPrint('microphone: $e');
      await _mic.close();
      _set(VoiceState.failed, 'مایکروفون ونه موندل شو، یا یې بل اپ کاروي.');
    }
  }

  void _hear(Uint8List b) {
    if (state != VoiceState.on) return;
    _bytes.add(b);
    final d = ByteData.sublistView(b);
    var sum = 0.0;
    final n = b.length ~/ 2;
    for (var i = 0; i < n; i++) {
      final v = d.getInt16(i * 2, Endian.little) / 32768;
      sum += v * v;
    }
    if (n > 0) {
      final db = 10 * math.log(sum / n + 1e-9) / math.ln10;
      level = ((db + 60) / 50).clamp(0.0, 1.0);
      peak = math.max(peak, level);
    }
    notifyListeners();
    if (length >= longest) stop();
  }

  Future<void> pause() async {
    if (state != VoiceState.on) return;
    _set(VoiceState.paused);
    await _mic.pause();
  }

  Future<void> resume() async {
    if (state != VoiceState.paused) return;
    await _mic.resume();
    _set(VoiceState.on);
  }

  Future<void> stop() async {
    if (state != VoiceState.on && state != VoiceState.paused) return;
    _set(VoiceState.done);
    await _sub?.cancel();
    await _mic.close();
  }

  /// The whole recording as a FLAC file.
  Future<Uint8List> pack() => _pack(_bytes.toBytes());

  /// Away from the thread that draws: twenty minutes take a while.
  static Future<Uint8List> _pack(Uint8List pcm) => compute(_flac, pcm);
  static Uint8List _flac(Uint8List pcm) => flacBytes(Int16List.sublistView(pcm, 0, pcm.length ~/ 2 * 2), sampleRate: Microphone.rate);

  void _set(VoiceState s, [String? e]) {
    state = s;
    error = e;
    level = 0;
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    unawaited(_sub?.cancel());
    unawaited(_mic.close());
    super.dispose();
  }
}

import 'dart:typed_data';

import '../types.dart';
import 'analyzer.dart';

/// A stretch of speech cut at a natural pause, for engines that
/// transcribe clip by clip.
class SpeechSegment {
  SpeechSegment({
    required this.pcm,
    required this.startSample,
    required this.voicedShare,
    required this.musicShare,
    required this.phone,
    required this.endedAt,
    this.speechScore = 1,
  });

  final Int16List pcm;
  final int startSample;

  /// Share of blocks with voice (0-1).
  final double voicedShare;

  /// Share of blocks the analyser called music (of those it had decided).
  final double musicShare;

  /// [AudioAnalyzer.speechScoreOf] of the clip.
  final double speechScore;

  /// Most of the segment was telephone-band audio.
  final bool phone;

  /// When its last block was released (for latency).
  final DateTime endedAt;

  Duration get duration =>
      Duration(microseconds: pcm.length * 1000000 ~/ kSampleRate);

  /// [blocks] as one clip.
  factory SpeechSegment.of(List<AudioBlock> blocks) {
    final voiced = blocks.where((b) => b.info.isVoiced).length;
    final known = blocks.where((b) => b.info.scene != AudioScene.unknown).length;
    final music = blocks.where((b) => b.info.scene == AudioScene.music).length;
    final phone = blocks.where((b) => b.info.scene == AudioScene.phone).length;
    final total = blocks.fold<int>(0, (n, b) => n + b.pcm.length);
    final pcm = Int16List(total);
    var o = 0;
    for (final b in blocks) {
      pcm.setRange(o, o + b.pcm.length, b.pcm);
      o += b.pcm.length;
    }
    return SpeechSegment(
      pcm: pcm,
      startSample: blocks.first.startSample,
      voicedShare: voiced / blocks.length,
      musicShare: known == 0 ? 0 : music / known,
      phone: phone * 2 > blocks.length,
      endedAt: blocks.last.releasedAt ?? DateTime.now(),
      speechScore: AudioAnalyzer.speechScoreOf(pcm),
    );
  }
}

/// Cuts the block stream into segments of about [target] length at
/// pauses, never shorter than [min] unless speech stops, never longer
/// than [max]. Silence before speech is dropped except a short pre-roll.
///
/// The latency of clip-based captions is roughly the segment length plus
/// the request time, so segments are kept short (3-6 s) while still long
/// enough to give the model whole phrases.
class Segmenter {
  Segmenter({
    this.min = const Duration(milliseconds: 1600),
    this.target = const Duration(milliseconds: 3500),
    this.max = const Duration(milliseconds: 6500),
    this.pause = const Duration(milliseconds: 300),
  });

  Duration min;
  Duration target;
  Duration max;
  final Duration pause;

  final List<AudioBlock> _blocks = [];
  final List<AudioBlock> _preRoll = [];
  int _quietRun = 0;
  bool _inSpeech = false;

  int _ms(Duration d) => d.inMilliseconds;
  int get _lengthMs => _blocks.length * kBlockDuration.inMilliseconds;

  /// Adds a block; returns a finished segment when one is cut.
  SpeechSegment? add(AudioBlock b) {
    final speaking = b.info.isVoiced && b.info.scene != AudioScene.silence;
    if (!_inSpeech) {
      if (speaking) {
        _inSpeech = true;
        _blocks
          ..addAll(_preRoll)
          ..add(b);
        _preRoll.clear();
        _quietRun = 0;
      } else {
        _preRoll.add(b);
        if (_preRoll.length > 2) _preRoll.removeAt(0);
      }
      return null;
    }
    _blocks.add(b);
    _quietRun = speaking ? 0 : _quietRun + 1;
    final quietMs = _quietRun * kBlockDuration.inMilliseconds;
    final len = _lengthMs;
    final cut = len >= _ms(max) ||
        (len >= _ms(target) && _quietRun >= 1) ||
        (len >= _ms(min) && quietMs >= _ms(pause)) ||
        quietMs >= 800; // speech stopped
    return cut ? _finish() : null;
  }

  /// Ends the current segment now (stream end).
  SpeechSegment? flush() => _blocks.isEmpty ? null : _finish();

  SpeechSegment? _finish() {
    final blocks = [..._blocks];
    _blocks.clear();
    _inSpeech = false;
    _quietRun = 0;
    // Trailing quiet blocks only add cost.
    while (blocks.length > 1 && !blocks.last.info.isVoiced) {
      blocks.removeLast();
    }
    final voiced = blocks.where((b) => b.info.isVoiced).length;
    if (voiced < 4) return null; // under ~0.4 s of voice: a cough or a click
    return SpeechSegment.of(blocks);
  }
}

/// 16-bit mono WAV file bytes for [pcm] at [kSampleRate].
Uint8List wavBytes(Int16List pcm, {int sampleRate = kSampleRate}) {
  final dataLen = pcm.length * 2;
  final out = Uint8List(44 + dataLen);
  final h = ByteData.sublistView(out);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      out[at + i] = s.codeUnitAt(i);
    }
  }

  ascii(0, 'RIFF');
  h.setUint32(4, 36 + dataLen, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  h.setUint32(16, 16, Endian.little); // PCM header size
  h.setUint16(20, 1, Endian.little); // PCM
  h.setUint16(22, 1, Endian.little); // mono
  h.setUint32(24, sampleRate, Endian.little);
  h.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  h.setUint16(32, 2, Endian.little); // block align
  h.setUint16(34, 16, Endian.little); // bits
  ascii(36, 'data');
  h.setUint32(40, dataLen, Endian.little);
  final bytes = pcm.buffer.asUint8List(pcm.offsetInBytes, dataLen);
  out.setRange(44, 44 + dataLen, bytes);
  return out;
}

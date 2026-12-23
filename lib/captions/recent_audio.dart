import 'dart:collection';
import 'dart:typed_data';

import 'types.dart';

/// The last [keep] of a channel's sound, so that the words an alert is
/// about can be saved with the sound around them.
class RecentAudio {
  RecentAudio({this.keep = const Duration(minutes: 4)});

  final Duration keep;
  final _blocks = ListQueue<AudioBlock>();

  void add(AudioBlock b) {
    _blocks.add(b);
    final max = keep.inMilliseconds ~/ kBlockDuration.inMilliseconds;
    while (_blocks.length > max) {
      _blocks.removeFirst();
    }
  }

  int get start => _blocks.isEmpty ? 0 : _blocks.first.startSample;
  int get end => _blocks.isEmpty ? 0 : _blocks.last.endSample;

  /// The sound between two places on the session's audio clock.
  Int16List slice(int from, int to) {
    final parts = between(from, to);
    final out = Int16List(parts.fold(0, (n, b) => n + b.pcm.length));
    var o = 0;
    for (final b in parts) {
      out.setRange(o, o + b.pcm.length, b.pcm);
      o += b.pcm.length;
    }
    return out;
  }

  /// The blocks that have sound of this stretch.
  List<AudioBlock> between(int from, int to) => [for (final b in _blocks) if (b.endSample > from && b.startSample < to) b];

  AudioBlock? get last => _blocks.isEmpty ? null : _blocks.last;

  /// The block that has [sample].
  AudioBlock? at(int sample) {
    if (_blocks.isEmpty) return null;
    final i = (sample - start) ~/ kBlockSamples;
    return i < 0 || i >= _blocks.length ? null : _blocks.elementAt(i);
  }

  /// The place of broadcast time [t] on the session's clock.
  int? sampleAt(double t) {
    // Blocks follow each other: the distance to the last one tells it.
    final b = last;
    final at = b?.streamTime;
    if (b == null || at == null) return null;
    final guess = b.startSample + ((t - at) * kSampleRate).round();
    final g = this.at(guess)?.streamTime;
    if (guess >= b.startSample || (g != null && (t - g).abs() < 0.3)) return guess;
    // After a gap in the broadcast.
    for (final x in _blocks) {
      final s = x.streamTime;
      if (s != null && s + 0.1 > t) return x.startSample + ((t - s) * kSampleRate).round().clamp(0, kBlockSamples);
    }
    return guess;
  }

  /// Most of the sound between two places is [scene].
  bool mostly(AudioScene scene, int from, int to) {
    var n = 0, all = 0;
    for (final b in _blocks) {
      if (b.endSample <= from || b.startSample >= to) continue;
      all++;
      if (b.scene == scene) n++;
    }
    return all > 0 && n * 2 >= all;
  }

  /// The analyser decides a moment late: from [from] on it was [scene].
  void relabel(AudioScene scene, int from) {
    for (final b in _blocks.toList().reversed) {
      if (b.endSample <= from) break;
      b.scene = scene;
    }
  }

  /// The broadcast time of [sample] on the relay's clock.
  double? streamTime(int sample) {
    for (final b in _blocks) {
      if (b.endSample > sample) {
        final t = b.streamTime;
        return t == null ? null : t + (sample - b.startSample) / kSampleRate;
      }
    }
    final last = _blocks.isEmpty ? null : _blocks.last;
    final t = last?.streamTime;
    return t == null ? null : t + (sample - last!.startSample) / kSampleRate;
  }

  void clear() => _blocks.clear();
}

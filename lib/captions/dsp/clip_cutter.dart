import 'dart:math' as math;

import '../types.dart';
import 'segmenter.dart';

/// Cuts the sound into clips for our own model.
///
/// The model hears a clip as a whole, so two things count (measured on
/// spontaneous Pashto, 6.5 minutes, before training; words that are wrong):
/// - where it is cut: in the quietest moment instead of the first quiet
///   tenth of a second, 35 % instead of 38 % with clips of up to 12 s;
/// - how long it is: 34 % with up to 20 s, 42 % with up to 6.5 s.
///
/// A long clip needs time, so it is as long as the listener's reserve
/// allows: its text has to be there when its first word is heard.
class ClipCutter {
  static const _longest = 200; // blocks of 0.1 s
  static const _unheard = 120; // nobody listens: not more than 12 s late
  static const _shortest = 70; // shorter ones cost more than they save
  static const _around = 3; // quiet blocks kept beside the speech

  /// What the longest clip needs: its own twenty seconds, and the way to its
  /// text. A player that stays this far behind the broadcast shows every
  /// word with its sound.
  static const lead = 30.0;

  /// Seconds from the end of a clip to its text, for each of its seconds.
  double get cost => _cost;
  double _cost = 0.25;

  /// A clip of [sound] had its text after [took].
  void learn(Duration sound, Duration took) {
    final c = took.inMilliseconds / math.max(1000, sound.inMilliseconds);
    _cost += (math.min(c, 2) - _cost) * 0.3;
  }

  List<AudioBlock> _blocks = [];
  int _quiet = 0;
  bool _voiced = false;

  static bool _speaks(AudioBlock b) => b.info.isVoiced && b.info.scene != AudioScene.silence;

  /// Adds a block; returns a clip when one is complete.
  SpeechSegment? add(AudioBlock b) {
    _blocks.add(b);
    if (_speaks(b)) {
      _voiced = true;
      _quiet = 0;
    } else {
      _quiet++;
    }
    if (!_voiced) {
      if (_blocks.length > _around) _blocks.removeAt(0);
      return null;
    }
    final n = _blocks.length, said = n - _quiet;
    if (_quiet >= 10) return _cut(said + _around); // speech stopped
    // The time left before the first word is heard, less what the text needs.
    final ahead = b.ahead;
    final spare = ahead == null ? null : ahead - n * 0.1 - 1 - 1.5 * cost * n * 0.1;
    final hurry = spare != null && spare < 3;
    if (_quiet >= 4 && said >= (hurry || ahead == null ? 45 : 80)) return _cut(n - _quiet ~/ 2);
    if (n >= (ahead == null ? _unheard : _longest) || (spare != null && spare < 0 && n >= _shortest)) {
      return _cut(_quietest(math.max(40, n * 2 ~/ 5), n - 2));
    }
    return null;
  }

  /// The end of the sound.
  SpeechSegment? flush() => _voiced ? _cut(math.min(_blocks.length, _blocks.length - _quiet + _around)) : null;

  /// The block before which, between [from] and [to], it is quietest (the
  /// last of them).
  int _quietest(int from, int to) {
    double power(int i) => math.pow(10, _blocks[i].info.db / 10).toDouble();
    var at = to;
    var least = double.infinity;
    for (var i = from; i <= to; i++) {
      final p = power(i - 1) + power(i);
      if (p <= least) (least, at) = (p, i);
    }
    return at;
  }

  SpeechSegment? _cut(int at) {
    final clip = _blocks.sublist(0, at);
    _blocks = _blocks.sublist(at);
    _voiced = _blocks.any(_speaks);
    if (!_voiced && _blocks.length > _around) _blocks = _blocks.sublist(_blocks.length - _around);
    _quiet = _blocks.length - 1 - _blocks.lastIndexWhere(_speaks);
    // Under 0.4 s of voice: a cough or a click.
    return clip.where((b) => b.info.isVoiced).length < 4 ? null : SpeechSegment.of(clip);
  }
}

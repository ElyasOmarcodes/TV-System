import 'types.dart';

/// Where voice is, block by block, on the session's audio clock: turns "4 s
/// into this line" into "this many of its words have been said". Pauses do
/// not count, so words do not run on while a speaker breathes.
class VoiceMap {
  static const _keep = 9000; // 15 minutes
  final _sum = <int>[0]; // voiced blocks before each block
  int _first = 0; // number of the first block kept

  void add(AudioBlock b) {
    final n = b.startSample ~/ kBlockSamples;
    // (Blocks come in order, without gaps.)
    if (n < _first + _sum.length - 1) return;
    _sum.add(_sum.last + (b.info.isVoiced ? 1 : 0));
    if (_sum.length > _keep + 1000) {
      _sum.removeRange(0, 1000);
      _first += 1000;
    }
  }

  double _voicedBefore(int sample) {
    final x = sample / kBlockSamples - _first;
    if (x <= 0) return _sum.first.toDouble();
    final i = x.floor();
    if (i >= _sum.length - 1) return _sum.last.toDouble();
    return _sum[i] + (_sum[i + 1] - _sum[i]) * (x - i);
  }

  /// The share (0–1) of the speech between [from] and [to] said by [at].
  double share(int from, int to, int at) {
    if (at >= to) return 1;
    if (at <= from) return 0;
    final a = _voicedBefore(from), all = _voicedBefore(to) - a;
    if (all < 1) return (at - from) / (to - from);
    return ((_voicedBefore(at) - a) / all).clamp(0, 1);
  }
}

/// What the viewer sees at this moment.
class CaptionView {
  const CaptionView({required this.lines, this.said = '', this.ahead = '', this.current, this.timed = false});

  static const empty = CaptionView(lines: 0);

  /// How many of the assembler's lines are over (from the first).
  final int lines;

  /// The words of the line being spoken: heard already, and still to come.
  final String said;
  final String ahead;

  /// The finished line [said] and [ahead] belong to; null while its text
  /// is still being recognised.
  final CaptionLine? current;

  /// In step with the sound of the player.
  final bool timed;

  @override
  bool operator ==(Object other) =>
      other is CaptionView &&
      other.lines == lines &&
      other.said == said &&
      other.ahead == ahead &&
      other.current == current &&
      other.timed == timed;

  @override
  int get hashCode => Object.hash(lines, said, ahead, current, timed);
}

/// Shows text when it is heard.
///
/// The player keeps 10 to 16 s of the broadcast in hand, and the caption
/// engine reads that part at once: the text of a sentence is written, and
/// mostly checked, before the viewer hears it. The presenter holds it back
/// and lights up word after word with the voice.
class CaptionPresenter {
  final voice = VoiceMap();

  /// The eye needs the word a little before the ear.
  static const _early = kSampleRate * 15 ~/ 100;

  int? _key;
  int _shown = 0;

  /// [at]: the sample that is heard now, null when nobody listens (then
  /// everything known is shown). [open] is the unfinished text, spoken
  /// between [openFrom] and [openTo], its words at [openTimes].
  CaptionView show(List<CaptionLine> lines, {required String open, int? openFrom, int? openTo, List<int>? openTimes, int? at}) {
    if (at == null) return CaptionView(lines: lines.length, said: open);
    final now = at + _early;
    // The last line that has begun. (Lines without a place count as over.)
    var n = lines.length;
    while (n > 0) {
      final f = lines[n - 1].from;
      if (f == null || f <= now) break;
      n--;
    }
    if (n > 0) {
      final l = lines[n - 1];
      final from = l.from, to = l.to;
      if (from != null && to != null && to > now && l.kind == LineKind.speech) {
        final (said, ahead) = _cut(l.text, from, to, now, l.times);
        return CaptionView(lines: n - 1, said: said, ahead: ahead, current: l, timed: true);
      }
    }
    // Only when every finished line is over: the text still being heard.
    if (n == lines.length && open.isNotEmpty && (openFrom == null || openFrom <= now)) {
      if (openFrom == null || openTo == null) return CaptionView(lines: n, said: open, timed: true);
      final (said, ahead) = _cut(open, openFrom, openTo, now, openTimes);
      return CaptionView(lines: n, said: said, ahead: ahead, timed: true);
    }
    return CaptionView(lines: n, timed: true);
  }

  (String, String) _cut(String text, int from, int to, int now, [List<int>? times]) {
    final words = text.split(' ');
    var count = 0;
    if (times != null && times.length == words.length) {
      // It is known when each word begins.
      while (count < words.length && times[count] <= now) {
        count++;
      }
    } else {
      final share = voice.share(from, to, now);
      final total = text.length + 1;
      var chars = 0;
      // A word lights up when it begins.
      while (count < words.length && chars / total < share) {
        chars += words[count].length + 1;
        count++;
      }
    }
    // Words that were lit stay lit when the text is replaced.
    if (_key == from) {
      if (count < _shown) count = _shown.clamp(0, words.length);
    } else {
      _key = from;
    }
    _shown = count;
    return (words.take(count).join(' '), words.skip(count).join(' '));
  }
}

import 'dart:math' as math;
import 'dart:typed_data';

import 'wave.dart';

/// When a word is said, in seconds.
typedef Span = ({double from, double to});

/// The words that were heard in a sound, and when.
class Said {
  const Said(this.words, this.spans) : assert(words.length == spans.length);

  /// As the server tells it: from, to, from, to … in hundredths of a second.
  /// Null when that does not belong to this text.
  static Said? of(String text, List<int>? at) {
    final words = _split(text);
    if (at == null || words.isEmpty || at.length != words.length * 2) return null;
    return Said(words, [for (var i = 0; i < at.length; i += 2) (from: at[i] / 100, to: at[i + 1] / 100)]);
  }

  /// From the sound alone, as long as the server has said nothing: the letters
  /// are shared out over the moments in which somebody speaks.
  static Said? guess(String text, Uint8List flac, double seconds) {
    final words = _split(text);
    final wave = waveOf(flac, bars: math.max(10, (seconds * 50).round()));
    if (words.isEmpty || wave == null || seconds <= 0) return null;
    final loud = ([...wave]..sort())[wave.length * 9 ~/ 10] * 0.38;
    // A word goes on over the short stop of a letter.
    final voice = [for (var i = 0; i < wave.length; i++) wave.skip(math.max(0, i - 4)).take(9).any((v) => v > loud)];
    final all = voice.where((v) => v).length, letters = words.fold(0, (a, w) => a + _weight(w));
    if (all == 0) return null;
    final one = seconds / wave.length, spans = <Span>[];
    var i = 0, heard = 0, read = 0;
    double reach(double part, {required bool end}) {
      while (i < voice.length && (heard < part * all || (!end && !voice[i]))) {
        if (voice[i++]) heard++;
      }
      return i * one;
    }

    for (final w in words) {
      final from = reach(read / letters, end: false);
      read += _weight(w);
      spans.add((from: from, to: math.max(from, reach(read / letters, end: true))));
    }
    return Said(words, spans);
  }

  final List<String> words;
  final List<Span> spans;

  /// When the words of another writing of the same sound are said: those that
  /// are the same where they were heard, those between them shared out.
  List<Span> when(List<String> shown) {
    if (words.isEmpty || shown.isEmpty) return const [];
    final a = [for (final w in words) _bare(w)], b = [for (final w in shown) _bare(w)];
    final out = List<Span?>.filled(shown.length, null);
    for (final (i, j) in _same(a, b)) {
      out[j] = spans[i];
    }
    var i = 0;
    var at = spans.first.from;
    while (i < out.length) {
      if (out[i] case final s?) {
        at = s.to;
        i++;
        continue;
      }
      var j = i;
      while (j < out.length && out[j] == null) {
        j++;
      }
      final end = math.max(at, j < out.length ? out[j]!.from : spans.last.to);
      final all = [for (var k = i; k < j; k++) _weight(shown[k])].fold(0, (x, y) => x + y);
      final from = at;
      var done = 0;
      for (var k = i; k < j; k++) {
        final a = from + (end - from) * done / all;
        done += _weight(shown[k]);
        out[k] = (from: a, to: from + (end - from) * done / all);
      }
      at = end;
      i = j;
    }
    return [for (final s in out) s!];
  }

  static List<String> _split(String text) => text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  static int _weight(String w) => math.max(1, _bare(w).length) + 1;

  /// Only what is heard of a word: one letter for those that sound alike.
  static String _bare(String w) => w
      .toLowerCase()
      .replaceAll(RegExp('[\u064b-\u0652\u0670\u0640\u200c.,!?;:"\'()\\[\\]«»،؛؟…–—-]'), '')
      .replaceAll(RegExp('[يىېۍئ]'), 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll('ګ', 'گ')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp('[أإآ]'), 'ا');

  /// The longest row of words that are in both.
  static List<(int, int)> _same(List<String> a, List<String> b) {
    final n = a.length, m = b.length;
    final best = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        best[i][j] = a[i].isNotEmpty && a[i] == b[j] ? best[i + 1][j + 1] + 1 : math.max(best[i + 1][j], best[i][j + 1]);
      }
    }
    final out = <(int, int)>[];
    for (var i = 0, j = 0; i < n && j < m;) {
      if (a[i].isNotEmpty && a[i] == b[j] && best[i][j] == best[i + 1][j + 1] + 1) {
        out.add((i++, j++));
      } else {
        best[i + 1][j] >= best[i][j + 1] ? i++ : j++;
      }
    }
    return out;
  }
}

/// The word that is heard at [t]. It stays lit over the short stop before the
/// next one, not over a long silence.
int? wordAt(List<Span> spans, double t) {
  const early = 0.06; // a letter is written down a little after it began
  var lo = 0, hi = spans.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    spans[mid].from - early <= t ? lo = mid + 1 : hi = mid;
  }
  final i = lo - 1;
  if (i < 0) return null;
  return t < spans[i].to + 0.45 ? i : null;
}

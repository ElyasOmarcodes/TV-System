import 'dart:math' as math;

import 'text_fix.dart';

/// The places of the words of a text that was written anew.
///
/// The second ear says when each word begins. Spelling, or the words of
/// the Quran put in place of what was heard, can change their number:
/// words that are the same keep their place, those between them share the
/// time between.
List<int> retime(List<String> was, List<int> times, List<String> now, {required int end}) {
  if (was.isEmpty || now.isEmpty) return List.filled(now.length, times.isEmpty ? end : times.first);
  if (was.length == now.length) return times;
  final a = [for (final w in was) foldWord(w)], b = [for (final w in now) foldWord(w)];
  // The longest run of words both have, near the diagonal.
  final n = a.length, m = b.length;
  final best = List.generate(n + 1, (_) => List<double>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      final like = a[i].isNotEmpty && a[i] == b[j] ? 1.0 : (_near(a[i], b[j]) ? 0.6 : 0.0);
      best[i][j] = math.max(like > 0 ? like + best[i + 1][j + 1] : 0, math.max(best[i + 1][j], best[i][j + 1]));
    }
  }
  final out = List<int>.filled(m, -1);
  var i = 0, j = 0;
  while (i < n && j < m) {
    final like = a[i].isNotEmpty && a[i] == b[j] ? 1.0 : (_near(a[i], b[j]) ? 0.6 : 0.0);
    if (like > 0 && (best[i][j] - like - best[i + 1][j + 1]).abs() < 1e-9) {
      out[j++] = times[i++];
    } else if (best[i + 1][j] >= best[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  // Between two words that are known, by the letters.
  var k = 0;
  while (k < m) {
    if (out[k] >= 0) {
      k++;
      continue;
    }
    var e = k;
    while (e < m && out[e] < 0) {
      e++;
    }
    final t0 = k == 0 ? times.first : out[k - 1], t1 = e == m ? math.max(end, t0) : out[e];
    final lead = k == 0 ? 0 : now[k - 1].length + 1;
    var all = lead;
    for (var x = k; x < e; x++) {
      all += now[x].length + 1;
    }
    var at = lead;
    for (var x = k; x < e; x++) {
      out[x] = t0 + (t1 - t0) * at ~/ math.max(1, all);
      at += now[x].length + 1;
    }
    k = e;
  }
  return out;
}

/// Two writings of one word: most letters are the same.
bool _near(String a, String b) {
  final n = math.max(a.length, b.length);
  if (n < 3 || (a.length - b.length).abs() > 2) return false;
  final rest = b.split('');
  return a.split('').where(rest.remove).length * 3 >= n * 2;
}

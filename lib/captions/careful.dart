import 'dart:math' as math;

import 'text_fix.dart';

/// Lets a text model correct the spelling of a caption, never its meaning.
///
/// The text model did not hear the speaker: all it knows is what our speech
/// model wrote. So its answer is not taken as it is. It is laid beside the
/// caption word by word, and every change has to look like a correction of
/// what was heard:
/// * a word may be written another way that sounds the same («ډیر» →
///   «ډېر», «توکه» → «توګه»), be split or joined («ندي» → «نه دي»);
/// * another word that only sounds much alike is taken where the speech
///   model was unsure of its own;
/// * a "not" that comes or goes, a number that changes, a word nobody said
///   and a word left out are never taken: there the caption stays.
class CarefulFix {
  const CarefulFix(this.text, this.taken, this.refused);

  /// The caption with the changes that were taken.
  final String text;

  /// How many places were changed, and how many the model wanted to change
  /// but may not.
  final int taken;
  final int refused;

  /// The model wrote something of its own rather than a correction.
  bool get strayed => refused >= 3 && refused > taken * 2;
}

/// [heard] corrected as far as [wanted] can be trusted. [unsure]: the words
/// ([foldWord]) of which the speech model was not certain.
CarefulFix carefully(String heard, String wanted, {Set<String> unsure = const {}}) {
  final a = _words(heard), b = _words(wanted);
  if (a.isEmpty || b.isEmpty) return CarefulFix(heard, 0, b.length);
  final out = <String>[];
  var taken = 0, refused = 0;
  for (final (i0, i1, j0, j1) in _pairUp(a, b)) {
    final was = a.sublist(i0, i1), now = b.sublist(j0, j1);
    if (_same(was, now)) {
      out.addAll(now); // marks at most («.», «؟»)
    } else if (_mayBecome(was, now, unsure)) {
      out.addAll(now);
      taken++;
    } else {
      out.addAll(was);
      refused++;
    }
  }
  return CarefulFix(out.join(' '), taken, refused);
}

List<String> _words(String s) => s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// Letters and digits only, for comparing; the joiner of «می‌رود» is no letter.
String _bare(String w) {
  final b = StringBuffer();
  for (final r in w.toLowerCase().runes) {
    if (r >= 0x064B && r <= 0x065F || r == 0x0670 || r == 0x0640) continue;
    if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(r - 0x06F0 + 0x30);
    } else if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(r - 0x0660 + 0x30);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString().replaceAll(_mark, '');
}

final _mark = RegExp(r'[^\p{L}\p{N}]', unicode: true);

bool _same(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (_bare(a[i]) != _bare(b[i])) return false;
  }
  return true;
}

/// Which words of [b] stand for which of [a]: the cheapest way through both,
/// where up to three words may stand for up to three.
List<(int, int, int, int)> _pairUp(List<String> a, List<String> b) {
  final x = [for (final w in a) _bare(w)], y = [for (final w in b) _bare(w)];
  final n = x.length, m = y.length;
  const alone = 1.1; // a word that has no partner
  final cost = List.generate(n + 1, (_) => List<double>.filled(m + 1, double.infinity));
  final from = List.generate(n + 1, (_) => List<(int, int)>.filled(m + 1, (0, 0)));
  cost[0][0] = 0;
  for (var i = 0; i <= n; i++) {
    for (var j = 0; j <= m; j++) {
      if (i == 0 && j == 0) continue;
      void via(int di, int dj, double price) {
        if (i < di || j < dj) return;
        final c = cost[i - di][j - dj] + price;
        if (c < cost[i][j]) {
          cost[i][j] = c;
          from[i][j] = (di, dj);
        }
      }

      if (i > 0 && j > 0) via(1, 1, x[i - 1] == y[j - 1] ? 0 : 0.05 + 1.6 * _apart(x[i - 1], y[j - 1]));
      via(1, 0, alone);
      via(0, 1, j > 0 && _glue.contains(foldWord(b[j - 1])) ? 0.12 : alone);
      for (final (di, dj) in const [(1, 2), (2, 1), (2, 2), (1, 3), (3, 1)]) {
        if (i < di || j < dj) continue;
        final p = x.sublist(i - di, i).join(), q = y.sublist(j - dj, j).join();
        final d = _apart(p, q);
        // Split and joined words have nearly the same letters. (Two for two:
        // only a space that moved, or a wrong word would hide behind a right one.)
        if (d < (di == dj ? 0.12 : 0.35)) via(di, dj, 0.15 + (di + dj - 1) * 0.8 * d);
      }
    }
  }
  final out = <(int, int, int, int)>[];
  for (var i = n, j = m; i > 0 || j > 0;) {
    final (di, dj) = from[i][j];
    out.add((i - di, i, j - dj, j));
    i -= di;
    j -= dj;
  }
  return out.reversed.toList();
}

bool _mayBecome(List<String> was, List<String> now, Set<String> unsure) {
  // Small words that hold a sentence together are often swallowed.
  if (was.isEmpty) return now.length == 1 && _glue.contains(foldWord(now.single));
  if (now.isEmpty) return false;
  final a = was.map(_bare).join(), b = now.map(_bare).join();
  // Only marks (a lone «-»).
  if (a.isEmpty || b.isEmpty) return a == b;
  if (_numbers(was) != _numbers(now)) return false;
  if (_denies(was, now) || _opposite(was, now)) return false;
  final (hard, soft) = _changes(a, b);
  final long = math.max(a.length, b.length);
  // It sounds the same.
  if (hard == 0 && soft <= 1) return long > 2 || soft == 0;
  if (!was.any((w) => unsure.contains(foldWord(w)))) return hard == 0 && soft <= 2 && long >= 7;
  return long >= 3 && hard + 0.5 * soft <= 0.36 * long;
}

const _glue = {'د', 'چی', 'کی', 'را'};

// ------------------------------------------------------------------ numbers

const _count = {
  'یو', 'یوه', 'دوه', 'دوی', 'دری', 'څلور', 'پنځه', 'شپږ', 'اووه', 'اوه', 'اته', 'نهه', 'لس', 'یوولس', 'دوولس', 'دیارلس', 'څوارلس', //
  'پنځلس', 'شپاړس', 'اوولس', 'اتلس', 'نولس', 'شل', 'دیرش', 'څلویښت', 'پنځوس', 'شپیته', 'اویا', 'اتیا', 'نوی', 'سل', 'سوه', 'زره', 'زر', //
  'یک', 'دو', 'سه', 'چهار', 'پنج', 'شش', 'هفت', 'هشت', 'نه', 'ده', 'یازده', 'دوازده', 'سیزده', 'چهارده', 'پانزده', 'شانزده', 'هفده', 'هجده', 'نزده', //
  'بیست', 'سی', 'چهل', 'پنجاه', 'شصت', 'هفتاد', 'هشتاد', 'نود', 'صد', 'هزار', 'میلیون', 'ملیون', 'میلیارد', 'ملیارد', //
  'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'hundred', 'thousand', 'million', 'billion',
};

/// «نه», «ده», «دوی», «نوی», «زره», «دری» are other words, too: they count
/// only as a change from one number to another.
const _alsoWords = {'نه', 'ده', 'دوی', 'نوی', 'زره', 'زر', 'دری', 'سی', 'سه', 'دو', 'یو', 'یوه', 'سل'};

/// The numbers in [ws] that must stay as they are.
String _numbers(List<String> ws) {
  final out = <String>[];
  for (final w in ws) {
    final digits = _bare(w).replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isNotEmpty) out.add(digits);
    final f = foldWord(w);
    if (_count.contains(f) && !_alsoWords.contains(f)) out.add(f);
  }
  return out.join(' ');
}

// ----------------------------------------------------------------- negation

const _not = {'نه', 'مه', 'نشته', 'نیست', 'نیستند', 'نیستم', 'نیستیم', 'نبود', 'نبودند', 'هیڅ', 'هیچ', 'بی', 'not', 'no', 'never', 'without'};

/// Whether one of the two says "not" and the other does not.
bool _denies(List<String> a, List<String> b) {
  final x = a.map((w) => _sound(_bare(w))).join(), y = b.map((w) => _sound(_bare(w))).join();
  final nx = a.any((w) => _not.contains(foldWord(w))), ny = b.any((w) => _not.contains(foldWord(w)));
  // «وکړ» and «ونه کړ», «رود» and «نمی‌رود», «دی» and «ندی», «ممکن» and «ناممکن».
  bool without(String long, String short) {
    if (long.length <= short.length) return false;
    for (final no in const ['نه', 'نا', 'ن', 'مه', 'بی']) {
      for (final lead in const ['', 'و', 'می']) {
        if (long.startsWith(lead + no) && lead + long.substring(lead.length + no.length) == short) return true;
      }
    }
    return false;
  }

  if (without(x, y) || without(y, x)) return true;
  if (nx == ny) return false;
  // «ندي» and «نه دي», «نشي» and «نه شي» both say it.
  final (one, two) = nx ? (y, x) : (x, y);
  return !(one.startsWith('ن') && two.startsWith('ن') || one.startsWith('ون') && two.startsWith('ون'));
}

/// Words that sound alike and say the opposite: only the sound can tell them
/// apart, and the text model has not heard it.
const _opposites = [
  ('بدتر', 'بهتر'),
  ('بدترین', 'بهترین'),
  ('حلال', 'حرام'),
  ('حق', 'ناحق'),
  ('لوړ', 'لږ'),
  ('زیات', 'کم'),
  ('ډیر', 'لږ'),
];

bool _opposite(List<String> a, List<String> b) {
  final x = {for (final w in a) foldWord(w)}, y = {for (final w in b) foldWord(w)};
  return _opposites.any((p) => x.contains(p.$1) && y.contains(p.$2) || x.contains(p.$2) && y.contains(p.$1));
}

// ------------------------------------------------------------------- sounds

const _like = {
  'ي': 'ی', 'ې': 'ی', 'ۍ': 'ی', 'ئ': 'ی', 'ى': 'ی', 'ے': 'ی', 'ك': 'ک', 'گ': 'ک', 'ګ': 'ک', 'ق': 'ک', 'ہ': 'ه', 'ھ': 'ه', 'ة': 'ه', 'ۀ': 'ه', 'ح': 'ه', //
  'ځ': 'ز', 'ذ': 'ز', 'ض': 'ز', 'ظ': 'ز', 'څ': 'س', 'ص': 'س', 'ث': 'س', 'ط': 'ت', 'ټ': 'ت', 'ډ': 'د', 'ړ': 'ر', 'ښ': 'ش', 'ږ': 'ژ', 'ڼ': 'ن', //
  'آ': 'ا', 'أ': 'ا', 'إ': 'ا', 'ؤ': 'و', 'ڈ': 'د', 'ٹ': 'ت', 'ڑ': 'ر', 'ں': 'ن',
};

/// Letters that come and go in spelling: short vowels, ع, final ه.
const _weak = 'اویهعءaeiouh';

String _sound(String w) => [for (var i = 0; i < w.length; i++) _like[w[i]] ?? w[i]].join();

/// How far two words are apart in sound, 0-1.
double _apart(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 1;
  final (hard, soft) = _changes(a, b);
  final tiny = _sound(a) == _sound(b) && a != b ? 0.02 : 0;
  return math.min(1, (hard + 0.5 * soft) / math.max(a.length, b.length) + tiny);
}

/// The letters that differ in sound between two words: hard ones, and
/// soft ones (a weak letter more or less, or one for another).
(int, int) _changes(String a, String b) {
  final x = _sound(a), y = _sound(b);
  // Cost in halves: a soft change 1, a hard one 2; the soft ones are counted along.
  var row = [for (var j = 0; j <= y.length; j++) (0, 0)];
  (int, int) plus((int, int) p, int hard, int soft) => (p.$1 + hard, p.$2 + soft);
  int price((int, int) p) => 2 * p.$1 + p.$2;
  (int, int) drop((int, int) p, String c) => _weak.contains(c) ? plus(p, 0, 1) : plus(p, 1, 0);
  for (var j = 1; j <= y.length; j++) {
    row[j] = drop(row[j - 1], y[j - 1]);
  }
  for (var i = 1; i <= x.length; i++) {
    final next = [drop(row[0], x[i - 1])];
    for (var j = 1; j <= y.length; j++) {
      final c = x[i - 1], d = y[j - 1];
      var best = c == d
          ? row[j - 1]
          : _weak.contains(c) && _weak.contains(d)
              ? plus(row[j - 1], 0, 1)
              : plus(row[j - 1], 1, 0);
      for (final o in [drop(row[j], c), drop(next[j - 1], d)]) {
        if (price(o) < price(best)) best = o;
      }
      next.add(best);
    }
    row = next;
  }
  return row.last;
}

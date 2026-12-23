import 'dart:math' as math;
import 'dart:typed_data';

/// Finds words of the Quran in recognised text and writes them exactly as
/// they stand in the Quran, with their place.
///
/// Speech models write recitation badly: slow, sung Arabic is not what
/// they learned («هست و نحاس» for «شُوَاظٌ مِّن نَّارٍ وَنُحَاسٌ»). But the
/// Quran is a closed text of 78,000 words, so it is enough to recognise
/// *which* words are being recited. The text is Tanzil's
/// (https://tanzil.net), used unchanged.
class Quran {
  Quran._(this._words, this._keys, this._verseOf, this._verses);

  /// The app's copy, once it is loaded.
  static Quran? shared;

  /// Reads assets/quran.txt: `sura|verse|text` lines.
  factory Quran.parse(String text) {
    final words = <String>[], keys = <String>[], verseOf = <int>[];
    final verses = <(int, int)>[];
    for (final line in text.split('\n')) {
      final p = line.trim().split('|');
      if (p.length != 3) continue;
      final sura = int.tryParse(p[0]), verse = int.tryParse(p[1]);
      if (sura == null || verse == null) continue;
      final first = words.length;
      for (final w in p[2].split(' ')) {
        final k = keyOf(w);
        if (k.isEmpty) {
          // A pause mark belongs to the word before it.
          if (words.length > first) words[words.length - 1] = '${words.last} $w';
          continue;
        }
        words.add(w);
        keys.add(k);
        verseOf.add(verses.length);
      }
      verses.add((sura, verse));
    }
    return Quran._(words, keys, verseOf, verses).._index();
  }

  final List<String> _words;
  final List<String> _keys;
  final List<int> _verseOf;
  final List<(int, int)> _verses;
  final _at = <String, List<int>>{};

  /// The writing of each word by its number, and for each writing its
  /// letters and how rare it is.
  late final Int32List _id;
  final _letters = <Uint8List>[];
  final _rare = <double>[];

  /// How a word is written without its vowel signs, by its letters
  /// ([keyOf]): «الا» → «إلا». Only where one writing is by far the usual.
  final bare = <String, String>{};

  int get length => _words.length;

  void _index() {
    for (var i = 0; i < _keys.length; i++) {
      _at.putIfAbsent(_keys[i], () => []).add(i);
    }
    _id = Int32List(_keys.length);
    _at.forEach((k, places) {
      for (final p in places) {
        _id[p] = _letters.length;
      }
      _letters.add(_codes(k));
      _rare.add(math.log(_keys.length / places.length));
      final by = <String, int>{};
      for (final p in places) {
        by.update(_words[p], (n) => n + 1, ifAbsent: () => 1);
      }
      final plain = <String, int>{};
      by.forEach((w, n) => plain.update(w.split(' ').first.replaceAll(_signs, ''), (m) => m + n, ifAbsent: () => n));
      final top = plain.entries.reduce((a, b) => a.value >= b.value ? a : b);
      if (top.value * 4 >= places.length * 3) bare[k] = top.key;
    });
  }

  static final _signs = RegExp('[\u064b-\u065f\u0670\u06d6-\u06ed\u0640]');

  static const _same = {
    'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ؤ': 'و', 'ئ': 'ی', 'ي': 'ی', 'ى': 'ی', 'ې': 'ی', 'ۍ': 'ی', 'ة': 'ه', 'ك': 'ک', 'ہ': 'ه', 'ھ': 'ه', //
    'ء': '', 'ـ': '', '\u200c': '', '\u200d': '',
  };
  static final _letter = RegExp(r'[\u0621-\u063a\u0641-\u064a\u066e-\u06d3]');

  /// A word by its letters: no vowel signs, one shape for alef and ye.
  static String keyOf(String w) {
    final b = StringBuffer();
    for (var i = 0; i < w.length; i++) {
      final c = w[i];
      if (!_letter.hasMatch(c)) continue;
      b.write(_same[c] ?? c);
    }
    return b.toString();
  }

  /// How alike two words sound, 0–1.
  static double alike(String a, String b) => _like(_codes(a), _codes(b));

  /// The letters of a key as small numbers.
  static Uint8List _codes(String key) {
    final out = Uint8List(key.length);
    for (var i = 0; i < out.length; i++) {
      out[i] = key.codeUnitAt(i) & 0xFF; // (all of them are U+06xx)
    }
    return out;
  }

  static var _above = Float64List(64);
  static var _row = Float64List(64);

  /// With [least]: 0 when it cannot come to that much.
  static double _like(Uint8List a, Uint8List b, [double least = 0]) {
    final n = math.max(a.length, b.length);
    if (n == 0) return 1;
    if ((a.length - b.length).abs() > n * 0.5) return 0;
    if (b.length >= _row.length) {
      _above = Float64List(b.length * 2);
      _row = Float64List(b.length * 2);
    }
    var prev = _above, cur = _row;
    for (var j = 0; j <= b.length; j++) {
      prev[j] = j.toDouble();
    }
    final most = (1 - least) * n;
    for (var i = 1; i <= a.length; i++) {
      final x = a[i - 1], sound = _sounds[x], drop = _drops[x];
      var low = cur[0] = i.toDouble();
      for (var j = 1; j <= b.length; j++) {
        final y = b[j - 1];
        var v = prev[j - 1] + (x == y ? 0.0 : (sound == _sounds[y] ? 0.35 : 1.0));
        // A long vowel more or less is not heard as another word.
        final up = prev[j] + drop, left = cur[j - 1] + _drops[y];
        if (up < v) v = up;
        if (left < v) v = left;
        cur[j] = v;
        if (v < low) low = v;
      }
      if (low > most) return 0;
      final t = prev;
      prev = cur;
      cur = t;
    }
    return math.max(0, 1 - prev[b.length] / n);
  }

  static final _drops = Float64List(256)
    ..fillRange(0, 256, 1)
    ..[0x27] = 0.5 // ا
    ..[0x48] = 0.5 // و
    ..[0xCC] = 0.5; // ی

  /// Letters that sound the same to a recognizer have one number.
  static final Uint8List _sounds = () {
    final t = Uint8List.fromList([for (var i = 0; i < 256; i++) i]);
    for (final group in const ['زذظضځ', 'سثصڅ', 'تطټ', 'هحخ', 'کقګگ', 'اع', 'دډ']) {
      for (final c in _codes(group)) {
        t[c] = group.codeUnitAt(0) & 0xFF;
      }
    }
    return t;
  }();

  static final _onlyMarks = RegExp('^[\u06d6-\u06ed﴾]+\$');

  /// Words that only Pashto or Dari has.
  static final _afghanLetters = RegExp('[پټچځڅډړږژښګڼې]');

  /// Everything of the Quran in [text]. [after]: the place the reciter had
  /// reached in the line before; there, a few words are enough.
  ///
  /// [around]: the last place known at all; it decides between verses with
  /// the same words.
  List<QuranHit> find(String text, {int? after, int? around}) {
    // Words with their place in the text; a single «و» belongs to the next.
    final from = <int>[], to = <int>[], keys = <String>[], own = <bool>[];
    int? joinedFrom;
    for (final m in RegExp(r'\S+').allMatches(text)) {
      var k = keyOf(m[0]!);
      if (k.isEmpty) {
        // A pause mark (with the bracket at the end of a verse written
        // before) belongs to the word before it.
        if (to.isNotEmpty && _onlyMarks.hasMatch(m[0]!)) to.last = m.end;
        continue;
      }
      if (k == 'و' && joinedFrom == null) {
        joinedFrom = m.start;
        continue;
      }
      if (joinedFrom != null) k = 'و$k';
      from.add(joinedFrom ?? m.start);
      to.add(m.end);
      keys.add(k);
      own.add(_afghanLetters.hasMatch(m[0]!));
      joinedFrom = null;
    }
    final said = _Said(keys, own, [for (final k in keys) _codes(k)]);
    final hits = <QuranHit>[];
    var lo = 0;
    var next = after;
    while (lo < keys.length) {
      final h = _best(said, lo, next, next ?? around);
      if (h == null) break;
      final (a, b, x, y, sure) = h; // words a..b-1 of the text are x..y-1 of the Quran
      // One or two misheard words before a recited line are the words that
      // stand there.
      final head = a - lo;
      final whole = lo == 0 && head > 0 && head <= 2 && (b - a) >= head * 3 && x - head >= 0 && b == keys.length &&
          !own.take(a).contains(true) &&
          !keys.take(a).any(_at.containsKey);
      // One letter left over from the word before, or the first word twice
      // (it was heard on both sides of a cut).
      final scrap = lo == 0 && head == 1 && ((x == after && keys[0].length == 1) || keys[0] == keys[1]);
      final again = lo == 0 && after != null && x == after - 1 && y > after;
      hits.add(QuranHit._(this, from[whole || scrap ? 0 : a], to[b - 1], whole ? x - head : (again ? x + 1 : x), y, sure));
      next = y;
      lo = b;
    }
    return hits;
  }

  (int, int, int, int, bool)? _best(_Said said, int lo, int? after, int? around) {
    final q = said.keys;
    // Vote for the diagonals on which many rare words meet.
    final n = q.length;
    final votes = _votes ??= Float64List(_keys.length + 4000);
    if (n > 3900) return null;
    var any = false;
    for (var i = lo; i < n; i++) {
      final places = _at[q[i]];
      if (places == null || places.length > 1500) continue;
      any = true;
      final w = _rare[_id[places.first]];
      for (final p in places) {
        votes[p - i + n] += w;
      }
    }
    // (Ordinary Pashto ends here: no two rare words meet.)
    final top = <(int, double)>[];
    if (any) {
      final end = _keys.length + n;
      var a = 0.0, b = votes[0];
      for (var d = 0; d < end; d++) {
        final c = votes[d + 1];
        if (b > 0 && (b >= 11 || a + b + c >= 13)) top.add((d - n, b));
        a = b;
        b = c;
      }
      votes.fillRange(0, end + 1, 0);
      top.sort((a, b) => b.$2.compareTo(a.$2));
    }
    if (top.isEmpty && after == null) return null;
    final starts = <int>{
      if (after != null)
        for (var d = -3; d <= 8; d++) after - lo + d,
      for (final e in top.take(14)) e.$1,
      // Many verses share the words: also those near the last one.
      if (around != null)
        for (final e in top.where((e) => (e.$1 + lo - around).abs() < 1500).take(4)) e.$1,
    };
    (int, int, int, int, bool)? best;
    var bestScore = 0.0;
    for (final d in starts) {
      final a = _align(said, lo, d);
      if (a == null) continue;
      final (i, j, x, y, score, good) = a;
      final near = after != null && x >= after - 3 && x <= after + 12;
      final n = j - i;
      // Alone, four words in a row that no other text has; right after
      // recited words two will do.
      final share = good / n;
      final enough = near ? (good >= 1.5 && share > 0.62) || (good >= 0.95 && n == 1 && q.length - lo <= 2 && (x - after).abs() <= 1) ||
              // One long word, cut a little short, exactly where it is due.
              (good >= 0.8 && n == 1 && q.length - lo == 1 && x == after && q[i].length >= 5) : (good >= 3.4 && share > 0.72 && score > 17) || (good >= 2.7 && share > 0.9 && score > 19);
      if (!enough) continue;
      final s = score + (near ? 6 : 0);
      // The same words stand in many places: the one that comes next.
      if (s > bestScore + 1e-9 ||
          ((s - bestScore).abs() < 1e-9 && around != null && (x - around).abs() < (best!.$3 - around).abs())) {
        bestScore = s;
        best = (i, j, x, y, true);
      }
    }
    if (best == null) return null;
    // Is the place certain?
    if (around == null || (best.$3 - around).abs() > 1500) {
      final (i, j, x, y, _) = best;
      final same = _at[_keys[x]]!.where((p) => p != x && _equal(p, x, y - x)).length;
      best = (i, j, x, y, same == 0);
    }
    return best;
  }

  bool _equal(int p, int x, int n) {
    if (p + n > _keys.length) return false;
    for (var i = 0; i < n; i++) {
      if (_keys[p + i] != _keys[x + i]) return false;
    }
    return true;
  }

  Float64List? _votes;
  static var _score = Float64List(0);
  static var _back = Uint8List(0);

  /// The best local alignment of the words from [lo] with the Quran near
  /// diagonal [d]: text from, to, Quran from, to, score, matched words.
  (int, int, int, int, double, double)? _align(_Said said, int lo, int d) {
    const band = 5, width = band * 2 + 1;
    final n = said.keys.length - lo;
    if (_score.length < (n + 1) * width) {
      _score = Float64List((n + 1) * width * 2);
      _back = Uint8List((n + 1) * width * 2);
    }
    final score = _score..fillRange(0, (n + 1) * width, 0);
    final back = _back..fillRange(0, (n + 1) * width, 0); // 1 both, 2 text only, 3 Quran only
    double likeOf(int i, int x) => said.like[i * 32768 + _id[x]] ??= _like(said.codes[i], _letters[_id[x]], 0.5);
    var best = 0.0;
    var bi = 0, bw = 0;
    for (var i = 1; i <= n; i++) {
      final pashto = said.own[lo + i - 1];
      final drop = pashto ? 13 : 4;
      final row = i * width, above = row - width;
      for (var w = 0; w < width; w++) {
        final x = lo + i - 1 + d + w - band; // word of the Quran on this cell
        if (x < 0 || x >= _keys.length) continue;
        final like = likeOf(lo + i - 1, x);
        final value = like > 0.55 ? like * (2 + 0.6 * _rare[_id[x]]) - 1.0 : -3.5 - (pashto ? 9 : 0);
        var s = score[above + w] + value;
        var from = 1;
        if (w + 1 < width && score[above + w + 1] - drop > s) {
          s = score[above + w + 1] - drop;
          from = 2;
        }
        if (w > 0 && score[row + w - 1] - 2.5 > s) {
          s = score[row + w - 1] - 2.5;
          from = 3;
        }
        if (s <= 0) continue;
        score[row + w] = s;
        back[row + w] = from;
        // It ends with a word that was really said.
        if (s > best && from == 1 && like >= 0.7) {
          best = s;
          bi = i;
          bw = w;
        }
      }
    }
    if (best <= 0) return null;
    // The words that were found to be the same, in their order.
    final pairs = <(int, int, double)>[];
    var i = bi, w = bw;
    while (i > 0 && back[i * width + w] != 0) {
      final x = lo + i - 1 + d + w - band;
      switch (back[i * width + w]) {
        case 1:
          pairs.add((lo + i - 1, x, _like(said.codes[lo + i - 1], _letters[_id[x]])));
          i--;
        case 2:
          i--;
          w++;
        case 3:
          w--;
      }
    }
    var at = pairs.length - 1; // (the first one)
    // It begins with a word that was really said, too.
    while (at >= 0 && pairs[at].$3 < 0.7) {
      at--;
    }
    if (at < 0) return null;
    // The end of one sura is not found before «بسم الله» by a word or two.
    for (var k = at; k > at - 3 && k >= 0; k--) {
      final x = pairs[k].$2;
      if (k == at || _verses[_verseOf[x]].$1 == _verses[_verseOf[pairs[at].$2]].$1) continue;
      if (pairs.first.$2 - x < 4) return null; // «بسم الله» alone is no verse
      at = k;
      best = 0;
      for (final p in pairs.take(k + 1)) {
        best += p.$3 * (2 + 0.6 * _rare[_id[p.$2]]) - 1;
      }
      break;
    }
    var good = 0.0;
    for (final p in pairs.take(at + 1)) {
      good += p.$3;
    }
    final (i0, x0, _) = pairs[at];
    final x1 = pairs.first.$2 + 1;
    if (x1 <= x0) return null;
    return (i0, lo + bi, x0, x1, best, good);
  }

  /// [text] with the Quran in it written right, or null when there is none.
  QuranText? write(String text, {int? after, int? around}) {
    final hits = find(text, after: after, around: around);
    if (hits.isEmpty) return null;
    final b = StringBuffer();
    var at = 0, covered = 0;
    for (final h in hits) {
      final gap = text.substring(at, h.from).replaceAll(RegExp(r'[﴾﴿«»"“”]+\s*$'), '').trim();
      if (gap.isNotEmpty) b.write('$gap ');
      b.write('﴿${h.text}﴾ ');
      covered += h.to - h.from;
      at = h.to;
    }
    final rest = text.substring(at).replaceFirst(RegExp(r'^[\s﴾﴿«»"“”۔.،]+'), '').trim();
    b.write(rest);
    return QuranText(b.toString().trim(), hits, covered / text.trim().length);
  }

  /// Exact words [from]..[to] (word numbers of the Quran).
  String words(int from, int to) => _words.sublist(from.clamp(0, length), to.clamp(0, length)).join(' ');

  /// What comes after word [at]: helps a stronger model to listen.
  String following(int at, {int words = 60}) => this.words(at, at + words);

  String _where(int from, int to) {
    final a = _verses[_verseOf[from]], b = _verses[_verseOf[to - 1]];
    final name = suraNames[a.$1 - 1];
    if (a.$1 != b.$1) return '$name ${a.$2} – ${suraNames[b.$1 - 1]} ${b.$2}';
    return a.$2 == b.$2 ? '$name ${a.$2}' : '$name ${a.$2}–${b.$2}';
  }
}

/// The words of a text that is looked through.
class _Said {
  _Said(this.keys, this.own, this.codes);

  final List<String> keys;

  /// Words with a letter that only Pashto or Dari has.
  final List<bool> own;
  final List<Uint8List> codes;

  /// How alike a word (its number × 32768) and a writing in the Quran are.
  final like = <int, double>{};
}

/// A piece of text that is from the Quran.
class QuranHit {
  const QuranHit._(this._quran, this.from, this.to, this.first, this.last, this.certain);
  final Quran _quran;

  /// In the text.
  final int from;
  final int to;

  /// Words of the Quran, [last] not included.
  final int first;
  final int last;

  /// False: the same words stand in several places.
  final bool certain;

  String get text => _quran.words(first, last);

  /// «الرحمن 35–39».
  String get place => _quran._where(first, last);
}

class QuranText {
  const QuranText(this.text, this.hits, this.share);
  final String text;
  final List<QuranHit> hits;

  /// How much of the text was from the Quran (0–1).
  final double share;

  /// Where, when that is certain.
  String? get place {
    final sure = hits.where((h) => h.certain);
    return sure.isEmpty ? null : sure.map((h) => h.place).toSet().join('، ');
  }

  /// The place the reciter has reached.
  int get end => hits.last.last;
}

const suraNames = [
  'الفاتحة', 'البقرة', 'آل عمران', 'النساء', 'المائدة', 'الأنعام', 'الأعراف', 'الأنفال', 'التوبة', 'يونس', 'هود', 'يوسف', 'الرعد', //
  'إبراهيم', 'الحجر', 'النحل', 'الإسراء', 'الكهف', 'مريم', 'طه', 'الأنبياء', 'الحج', 'المؤمنون', 'النور', 'الفرقان', 'الشعراء',
  'النمل', 'القصص', 'العنكبوت', 'الروم', 'لقمان', 'السجدة', 'الأحزاب', 'سبأ', 'فاطر', 'يس', 'الصافات', 'ص', 'الزمر', 'غافر',
  'فصلت', 'الشورى', 'الزخرف', 'الدخان', 'الجاثية', 'الأحقاف', 'محمد', 'الفتح', 'الحجرات', 'ق', 'الذاريات', 'الطور', 'النجم',
  'القمر', 'الرحمن', 'الواقعة', 'الحديد', 'المجادلة', 'الحشر', 'الممتحنة', 'الصف', 'الجمعة', 'المنافقون', 'التغابن', 'الطلاق',
  'التحريم', 'الملك', 'القلم', 'الحاقة', 'المعارج', 'نوح', 'الجن', 'المزمل', 'المدثر', 'القيامة', 'الإنسان', 'المرسلات', 'النبأ',
  'النازعات', 'عبس', 'التكوير', 'الانفطار', 'المطففين', 'الانشقاق', 'البروج', 'الطارق', 'الأعلى', 'الغاشية', 'الفجر', 'البلد',
  'الشمس', 'الليل', 'الضحى', 'الشرح', 'التين', 'العلق', 'القدر', 'البينة', 'الزلزلة', 'العاديات', 'القارعة', 'التكاثر', 'العصر',
  'الهمزة', 'الفيل', 'قريش', 'الماعون', 'الكوثر', 'الكافرون', 'النصر', 'المسد', 'الإخلاص', 'الفلق', 'الناس',
];

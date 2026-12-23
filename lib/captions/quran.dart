import 'dart:math' as math;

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
  final _weight = <String, double>{};

  int get length => _words.length;

  void _index() {
    for (var i = 0; i < _keys.length; i++) {
      _at.putIfAbsent(_keys[i], () => []).add(i);
    }
    _at.forEach((k, v) => _weight[k] = math.log(_keys.length / v.length));
  }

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
  static double _like(String a, String b) {
    if (a == b) return 1;
    final n = math.max(a.length, b.length);
    if ((a.length - b.length).abs() > n * 0.5) return 0;
    var prev = List<double>.generate(b.length + 1, (i) => i.toDouble());
    for (var i = 1; i <= a.length; i++) {
      final cur = List<double>.filled(b.length + 1, i.toDouble());
      for (var j = 1; j <= b.length; j++) {
        final same = a[i - 1] == b[j - 1]
            ? 0.0
            : _sound(a[i - 1]) == _sound(b[j - 1])
                ? 0.35
                : 1.0;
        // A long vowel more or less is not heard as another word.
        final da = _vowel(a[i - 1]) ? 0.5 : 1.0, db = _vowel(b[j - 1]) ? 0.5 : 1.0;
        cur[j] = math.min(prev[j - 1] + same, math.min(prev[j] + da, cur[j - 1] + db));
      }
      prev = cur;
    }
    return math.max(0, 1 - prev[b.length] / n);
  }

  static bool _vowel(String c) => c == 'ا' || c == 'و' || c == 'ی';
  static String _sound(String c) => switch (c) {
        'ذ' || 'ظ' || 'ض' || 'ز' || 'ځ' => 'ز',
        'ث' || 'ص' || 'س' || 'څ' => 'س',
        'ط' || 'ت' || 'ټ' => 'ت',
        'ح' || 'ه' || 'خ' => 'ه',
        'ق' || 'ک' || 'ګ' || 'گ' => 'ک',
        'ع' || 'ا' => 'ا',
        'د' || 'ډ' => 'د',
        _ => c,
      };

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
      if (k.isEmpty) continue;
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
    final hits = <QuranHit>[];
    var lo = 0;
    var next = after;
    while (lo < keys.length) {
      final h = _best(keys, own, lo, next, next ?? around);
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

  (int, int, int, int, bool)? _best(List<String> q, List<bool> own, int lo, int? after, int? around) {
    // Vote for the diagonals on which many rare words meet.
    final votes = <int, double>{};
    for (var i = lo; i < q.length; i++) {
      final places = _at[q[i]];
      if (places == null || places.length > 1500) continue;
      final w = _weight[q[i]]!;
      for (final p in places) {
        final d = p - i;
        votes[d] = (votes[d] ?? 0) + w;
      }
    }
    // (Ordinary Pashto ends here: no two rare words meet.)
    final top = [
      for (final e in votes.entries)
        if (e.value >= 11 || (votes[e.key - 1] ?? 0) + e.value + (votes[e.key + 1] ?? 0) >= 13) e,
    ]..sort((a, b) => b.value.compareTo(a.value));
    if (top.isEmpty && after == null) return null;
    final alike = <(String, String), double>{};
    final starts = <int>{
      if (after != null)
        for (var d = -3; d <= 8; d++) after - lo + d,
      for (final e in top.take(14)) e.key,
      // Many verses share the words: also those near the last one.
      if (around != null)
        for (final e in top.where((e) => (e.key + lo - around).abs() < 1500).take(4)) e.key,
    };
    (int, int, int, int, bool)? best;
    var bestScore = 0.0;
    for (final d in starts) {
      final a = _align(q, own, lo, d, alike);
      if (a == null) continue;
      final (i, j, x, y, score, good) = a;
      final near = after != null && x >= after - 3 && x <= after + 12;
      final n = j - i;
      // Alone, four words in a row that no other text has; right after
      // recited words two will do.
      final share = good / n;
      final enough = near ? (good >= 1.5 && share > 0.62) || (good >= 0.95 && n == 1 && q.length - lo <= 2) ||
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

  /// The best local alignment of `q[lo…]` with the Quran near diagonal [d]:
  /// text from, to, Quran from, to, score, matched words.
  (int, int, int, int, double, double)? _align(List<String> q, List<bool> own, int lo, int d, Map<(String, String), double> alike) {
    const band = 5;
    final n = q.length - lo;
    final width = band * 2 + 1;
    final score = List.generate(n + 1, (_) => List<double>.filled(width, 0));
    final back = List.generate(n + 1, (_) => List<int>.filled(width, 0)); // 1 both, 2 text only, 3 Quran only
    var best = 0.0;
    var bi = 0, bw = 0;
    for (var i = 1; i <= n; i++) {
      for (var w = 0; w < width; w++) {
        final x = lo + i - 1 + d + w - band; // word of the Quran on this cell
        if (x < 0 || x >= _keys.length) continue;
        final a = q[lo + i - 1], b = _keys[x];
        final like = alike[(a, b)] ??= _like(a, b);
        final pashto = own[lo + i - 1];
        final value = like > 0.55 ? like * (2 + 0.6 * (_weight[b] ?? 0)) - 1.0 : -3.5 - (pashto ? 9 : 0);
        var s = score[i - 1][w] + value;
        var from = 1;
        final drop = pashto ? 13 : 4;
        if (w + 1 < width && score[i - 1][w + 1] - drop > s) {
          s = score[i - 1][w + 1] - drop;
          from = 2;
        }
        if (w > 0 && score[i][w - 1] - 2.5 > s) {
          s = score[i][w - 1] - 2.5;
          from = 3;
        }
        if (s <= 0) continue;
        score[i][w] = s;
        back[i][w] = from;
        // It ends with a word that was really said.
        if (s > best && from == 1 && like >= 0.7) {
          best = s;
          bi = i;
          bw = w;
        }
      }
    }
    if (best <= 0) return null;
    var i = bi, w = bw;
    var good = 0.0;
    var x0 = 0, i0 = 0;
    while (i > 0 && back[i][w] != 0) {
      final x = lo + i - 1 + d + w - band;
      switch (back[i][w]) {
        case 1:
          good += _like(q[lo + i - 1], _keys[x]);
          i--;
          i0 = i;
          x0 = x;
        case 2:
          i--;
          w++;
          i0 = i;
        case 3:
          w--;
          x0 = x;
      }
    }
    // It begins with one, too.
    while (i0 < bi && x0 < _keys.length) {
      final like = _like(q[lo + i0], _keys[x0]);
      if (like >= 0.7) break;
      if (like > 0) good -= like;
      i0++;
      x0++;
    }
    if (i0 >= bi) return null;
    final x1 = lo + bi - 1 + d + bw - band + 1;
    if (x1 <= x0) return null;
    return (lo + i0, lo + bi, x0, x1, best, good);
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

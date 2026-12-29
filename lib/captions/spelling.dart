import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'text_fix.dart';

/// Corrects the spelling of Pashto captions on the device, at once and
/// without the network.
///
/// Speech models hear Pashto well but often write it wrong, and nearly
/// always in the same ways:
/// * the five letters ی ي ې ۍ ئ are mixed up («دوی کوی» for «دوی کوي»);
/// * a letter is written as one that sounds alike («توکه» for «توګه»,
///   «سرګندونه» for «څرګندونه»), or one sound is misheard.
///
/// The word list says how Pashto words are written and which words follow
/// each other (counted in 474 million words of Afghan web text, see
/// tools/collect_words.py of the model's branch). For every word the spellings that sound the
/// same are weighed against the words beside it. A word is replaced only
/// on clear evidence; unknown names stay as they are.
class PashtoSpeller {
  PashtoSpeller._(this._words, this._ids, this._count, this._at, this._next, this._pair, this._total);

  /// The word list of the app, once it is loaded.
  static PashtoSpeller? shared;

  /// Reads assets/ps_lexicon.bin.
  factory PashtoSpeller.parse(Uint8List data) {
    final d = ByteData.sublistView(data);
    if (ascii.decode(data.sublist(0, 4)) != 'PSL1') throw const FormatException('not a word list');
    final n = d.getUint32(4, Endian.little);
    final textBytes = d.getUint32(8, Endian.little);
    final pairs = d.getUint32(12, Endian.little);
    final total = d.getFloat64(16, Endian.little);
    var o = 24;
    final words = utf8.decode(Uint8List.sublistView(data, o, o + textBytes)).split('\n');
    o += (textBytes + 3) & ~3;
    final at = Uint32List(n + 1);
    for (var i = 0; i <= n; i++) {
      at[i] = d.getUint32(o + i * 4, Endian.little);
    }
    o += (n + 1) * 4;
    final next = Uint16List(pairs);
    for (var i = 0; i < pairs; i++) {
      next[i] = d.getUint16(o + i * 2, Endian.little);
    }
    o += pairs * 2;
    final count = Uint8List.sublistView(data, o, o + n);
    o += n;
    final s = PashtoSpeller._(words, {for (var i = 0; i < n; i++) words[i]: i}, count, at, next,
        Uint8List.sublistView(data, o, o + pairs), total);
    s._index();
    return s;
  }

  final List<String> _words;
  final Map<String, int> _ids;
  final Uint8List _count; // 12·ln(count)
  final Uint32List _at;
  final Uint16List _next;
  final Uint8List _pair;
  final double _total;

  final _alike = <String, List<int>>{}; // written without telling the ye letters apart
  final _sound = <String, List<int>>{}; // written by sound alone

  static final _exp = Float64List.fromList([for (var i = 0; i < 256; i++) math.exp(i / 12)]);

  double _c(int id) => _exp[_count[id]];

  void _index() {
    for (var i = 0; i < _words.length; i++) {
      final w = _words[i];
      final a = _alike.putIfAbsent(_skeleton(w), () => []);
      // Words come most frequent first: rare misspellings are left out.
      if (a.length < 6 && (a.isEmpty || _c(i) >= 0.004 * _c(a.first))) a.add(i);
      if (_c(i) >= 100) {
        final p = _soundOf(w);
        if (p.length >= 2) _sound.putIfAbsent(p, () => []).add(i);
      }
    }
  }

  static const _ye = {'ي': 'ی', 'ې': 'ی', 'ۍ': 'ی', 'ئ': 'ی', 'ى': 'ی', 'ے': 'ی', 'ك': 'ک', 'گ': 'ګ', 'ہ': 'ه', 'ة': 'ه', 'ۀ': 'ه', 'ھ': 'ه'};
  static const _like = {
    'ځ': 'ز', 'ذ': 'ز', 'ض': 'ز', 'ظ': 'ز', 'څ': 'س', 'ص': 'س', 'ث': 'س', 'ط': 'ت', 'ټ': 'ت', 'ډ': 'د', 'ړ': 'ر', //
    'ښ': 'ش', 'ږ': 'ژ', 'ڼ': 'ن', 'ق': 'ک', 'ګ': 'ک', 'ح': 'ه', 'ف': 'پ', 'آ': 'ا', 'أ': 'ا', 'إ': 'ا', 'ؤ': 'و', 'ع': '', 'ء': '',
  };
  static const _sounds = 'ابپتجچخدرزژسشغکلمنوهی';

  static String _swap(String w, Map<String, String> m) {
    StringBuffer? b;
    for (var i = 0; i < w.length; i++) {
      final to = m[w[i]];
      if (to != null && b == null) b = StringBuffer(w.substring(0, i));
      b?.write(to ?? w[i]);
    }
    return b?.toString() ?? w;
  }

  static String _skeleton(String w) => _swap(w, _ye);
  static String _soundOf(String w) => _swap(_skeleton(w), _like);

  /// Inside a word Pashto writes ی, whatever the keyboard gave.
  static String _canon(String w) =>
      w.length < 2 ? w : w.substring(0, w.length - 1).replaceAll('ي', 'ی') + w[w.length - 1];

  double _pairs(int a, int b) {
    var lo = _at[a], hi = _at[a + 1] - 1;
    while (lo <= hi) {
      final m = (lo + hi) >> 1;
      final v = _next[m];
      if (v == b) return _exp[_pair[m]];
      if (v < b) {
        lo = m + 1;
      } else {
        hi = m - 1;
      }
    }
    return 0;
  }

  /// ln P(w after p).
  double _p(int? p, int? w) {
    final uni = ((w == null ? 0 : _c(w)) + 0.5) / _total;
    if (p != null && w != null) {
      final b = _pairs(p, w);
      if (b > 0) {
        final cp = _c(p);
        return math.log((b - 0.7) / cp + 0.3 * uni * math.min(1, 50 / cp + 0.2));
      }
    }
    return math.log(0.3 * uni);
  }

  static final _arabic = RegExp('[ةكىأإ]');
  static final _token = RegExp('[\u0621-\u063a\u0641-\u064a\u066e-\u06d5\u06ee\u06ef]+');

  /// [text] with its Pashto words written right; Dari and Arabic stay.
  /// [tongue]: what the speaker talks, where that is known («ناصری» is
  /// «ناصري» in Pashto only). [soundAlike] false: only the ye letters (for
  /// text that is still changing).
  String fix(String text, {bool soundAlike = true, String? tongue}) {
    if (text.length < 2) return text;
    final (ps, fa) = tongueWords(text);
    final pashto = switch (tongue) {
      'ps' => ps >= fa,
      'fa' => ps >= 3 && ps >= fa * 3,
      _ => ps > 0 && ps >= fa,
    };
    if (!pashto) return text;
    final found = _token.allMatches(text).toList();
    if (found.isEmpty) return text;
    final raw = <String>[], ids = <int?>[], skip = <bool>[];
    for (var i = 0; i < found.length; i++) {
      final m = found[i];
      final w = m[0]!;
      final c = _canon(w);
      raw.add(w);
      ids.add(_ids[c]);
      // Vowel signs, joined words and Arabic («الله», «سورة») are not touched.
      bool mark(int at) => at >= 0 && at < text.length && (text.codeUnitAt(at) >= 0x64b && text.codeUnitAt(at) <= 0x670 || text.codeUnitAt(at) == 0x200c);
      skip.add(mark(m.start - 1) || mark(m.end) || w.length > 3 && w.startsWith('ال') || _arabic.hasMatch(w));
    }
    _letters(raw, ids, skip);
    // («وعلیکم السلام ورحمت الله» is the same in both.)
    if (soundAlike && ps > 0) _misheard(raw, ids, skip);
    final out = StringBuffer();
    var at = 0;
    for (var i = 0; i < found.length; i++) {
      out.write(text.substring(at, found[i].start));
      final id = ids[i];
      out.write(id == null || skip[i] ? raw[i] : _words[id]);
      at = found[i].end;
    }
    out.write(text.substring(at));
    return out.toString();
  }

  /// The right ye letters: the best path through the spellings that differ
  /// in them only.
  void _letters(List<String> raw, List<int?> ids, List<bool> skip) {
    const keep = 2.0; // what a change has to win
    var ends = <(int?, double, List<int?>)>[(null, 0, const [])];
    for (var i = 0; i < raw.length; i++) {
      final own = ids[i];
      final cand = <int?>[if (skip[i]) own else ...{...?_alike[_skeleton(raw[i])], own}];
      if (cand.length > 1 && own == null) cand.remove(null);
      final now = <(int?, double, List<int?>)>[];
      for (final x in cand) {
        (int?, double, List<int?>)? best;
        for (final e in ends) {
          final s = e.$2 + _p(e.$1, x) - (x == own ? 0 : keep);
          if (best == null || s > best.$2) best = (x, s, e.$3);
        }
        now.add((x, best!.$2, [...best.$3, x]));
      }
      ends = now;
    }
    var best = ends.first;
    for (final e in ends) {
      if (e.$2 > best.$2) best = e;
    }
    ids.setAll(0, best.$3);
  }

  /// Words that do not fit where they stand, while one that sounds nearly
  /// the same fits well.
  void _misheard(List<String> raw, List<int?> ids, List<bool> skip) {
    const needed = 9.0;
    for (var i = 0; i < raw.length; i++) {
      final w = raw[i];
      if (skip[i] || w.length < 3) continue;
      final own = ids[i];
      if (own != null && _c(own) > 20000) continue;
      final l = i > 0 ? ids[i - 1] : null;
      final r = i + 1 < ids.length ? ids[i + 1] : null;
      if (l == null && r == null) continue;
      double score(int? x) => _p(l, x) + (i + 1 < ids.length ? _p(x, r) : 0);
      final base = score(own);
      var gain = needed;
      int? best;
      void look(String sound, double price) {
        for (final x in _sound[sound] ?? const <int>[]) {
          if (x == own) continue;
          // «…و» is the ending of many («لمنځو»), not a misheard «…ه».
          if (w.endsWith('و') && _words[x].length == w.length && _words[x].startsWith(w.substring(0, w.length - 1))) continue;
          // It has been seen beside one of its neighbours.
          if (!((l != null && _pairs(l, x) >= 5) || (r != null && _pairs(x, r) >= 5))) continue;
          final g = score(x) - base - price;
          if (g > gain) {
            gain = g;
            best = x;
          }
        }
      }

      final p = _soundOf(w);
      look(p, 0);
      if (p.length >= 4) {
        for (var k = 0; k <= p.length; k++) {
          final a = p.substring(0, k);
          if (k < p.length) {
            final b = p.substring(k + 1);
            // A consonant that was heard is not thrown away («لمنځو», prayers, is
            // rare in writing, but it is not «لمنو», skirts).
            if (p.length > 4 && 'اویه'.contains(p[k])) look('$a$b', 2);
            for (var s = 0; s < _sounds.length; s++) {
              if (_sounds[s] != p[k]) look('$a${_sounds[s]}$b', 2);
            }
          }
          final c = p.substring(k);
          for (var s = 0; s < _sounds.length; s++) {
            look('$a${_sounds[s]}$c', 2);
          }
        }
      }
      if (best != null) ids[i] = best;
    }
  }
}

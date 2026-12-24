import 'dart:math' as math;

import 'quran.dart';

/// Arabic in the middle of Pashto and Dari speech: prayers, sayings of the
/// Prophet, the opening of a sermon.
///
/// Speech models write it with Persian letters and without its hamzas
/// («و الغنیمه من کل بر», «والصلا والسلام علی من لا نبی بعده»). Longer
/// stretches are written with Arabic letters here, and the words that are
/// in the Quran the way they stand there; the fixed openings are known by
/// heart. A few Arabic words in a Pashto sentence («ان شاء الله», «صلی الله
/// علیه وسلم») stay as Afghan papers write them.
class Arabic {
  Arabic._(this.quran);

  static final _made = Expando<Arabic>();
  factory Arabic.of(Quran quran) => _made[quran] ??= Arabic._(quran);

  final Quran quran;

  /// «بسم الله», «أعوذ بالله»: with their signs, wherever they are said.
  static const _always = [
    'بِسْمِ اللَّهِ الرَّحْمَـٰنِ الرَّحِيمِ',
    'فَأَعُوذُ بِاللَّهِ مِنَ الشَّيْطَانِ الرَّجِيمِ',
    'أَعُوذُ بِاللَّهِ مِنَ الشَّيْطَانِ الرَّجِيمِ',
  ];

  static const _openings = [
    'أما بعد', 'الحمد لله وحده', 'الحمد لله وكفى وسلام على عباده الذين اصطفى', 'الحمد لله رب العالمين', 'نحمده ونصلي على رسوله الكريم', //
    'نحمده ونصلي على رسوله الكريم أما بعد', 'والصلاة والسلام على من لا نبي بعده أما بعد', 'وعلى آله وأصحابه أجمعين أما بعد',
    'نحمده ونستعينه ونستغفره ونؤمن به ونتوكل عليه', 'ونعوذ بالله من شرور أنفسنا ومن سيئات أعمالنا',
    'من يهده الله فلا مضل له ومن يضلله فلا هادي له',
    'والصلاة والسلام على من لا نبي بعده', 'والصلاة والسلام على رسول الله', 'والصلاة والسلام على رسوله الكريم',
    'والصلاة والسلام على سيد المرسلين', 'والصلاة والسلام على سيد الأنبياء والمرسلين', 'والصلاة والسلام على أشرف الأنبياء والمرسلين',
    'والصلاة والسلام على سيدنا محمد', 'وعلى آله وأصحابه أجمعين', 'وعلى آله وصحبه أجمعين', 'محمد وآله وأصحابه أجمعين',
    'ومن تبعهم بإحسان إلى يوم الدين', 'أشهد أن لا إله إلا الله', 'وأشهد أن محمدا عبده ورسوله', 'وأشهد أن محمدا رسول الله',
    'وحده لا شريك له', 'له الملك وله الحمد', 'وهو على كل شيء قدير', 'لا إله إلا الله محمد رسول الله',
    'اللهم صل على محمد وعلى آل محمد', 'كما صليت على إبراهيم وعلى آل إبراهيم', 'إنك حميد مجيد',
    'اللهم بارك على محمد وعلى آل محمد', 'كما باركت على إبراهيم وعلى آل إبراهيم', 'اللهم صل وسلم على نبينا محمد',
    'سبحان الله وبحمده سبحان الله العظيم', 'سبحانك اللهم وبحمدك وتبارك اسمك وتعالى جدك ولا إله غيرك',
    'لا حول ولا قوة إلا بالله العلي العظيم', 'وصلى الله تعالى على خير خلقه محمد', 'برحمتك يا أرحم الراحمين', 'يا أرحم الراحمين',
    'وآخر دعوانا أن الحمد لله رب العالمين', 'السلام علينا وعلى عباد الله الصالحين', 'قال رسول الله صلى الله عليه وسلم',
    'الله أكبر الله أكبر', 'حي على الصلاة', 'حي على الفلاح', 'قد قامت الصلاة', 'اللهم إني أسألك', 'اللهم إني أعوذ بك من',
  ];

  static final _alwaysKeys = [for (final f in _always) _Formula(f)];
  static final _openingKeys = [for (final f in _openings) _Formula(f)];

  /// Those long enough to be known without other Arabic around them.
  static final _longKeys = [for (final f in _openingKeys) if (f.words.length >= 4 && f.key.length > 16) f];

  static final _marks = RegExp('[\u064b-\u065f\u0670\u06d6-\u06ed\u0640]');
  static final _afghan = RegExp('[پټچځڅډړږژښګگڼېۍ\u200c]');
  static final _tail = RegExp(r'[.!?؟۔…،,;؛:»"”)]+$');
  static final _head = RegExp(r'^[«"“(]+');

  /// Words that say: this is Pashto or Dari.
  static const _others = {
    'د', 'چی', 'کی', 'دی', 'ده', 'یی', 'سره', 'دا', 'هغه', 'موږ', 'تاسو', 'مونږ', 'نه', 'شی', 'شوی', 'وی', 'وه', 'وو', 'کوی', 'په', 'ته', 'پر', 'تر', 'خپل', 'زما', //
    'ستاسو', 'دغه', 'را', 'از', 'است', 'در', 'این', 'آن', 'برای', 'با', 'شد', 'شده', 'بود', 'هستند', 'هست', 'اند', 'کرد', 'کرده', 'می', 'های', 'یک', 'خود', 'تا', 'شما', //
    'که', 'نیز', 'باید', 'شود', 'کند', 'دارد', 'داد', 'روی', 'خوب', 'مه', 'زه', 'یو', 'بیا', 'هر', 'ور', 'حضرت', 'روایت', 'جناب', 'صاحب', 'کسی', 'خدا', 'وایم', 'وایی', //
  };

  /// What only Arabic has among the small words.
  static const _small = {'من', 'فی', 'علی', 'الی', 'عن', 'ان', 'لا', 'ما', 'هو', 'هی', 'هذا', 'ذلک', 'الذی', 'التی', 'الذین', 'کل', 'ثم', 'قال', 'قد', 'لم', 'لن', 'لک', 'لی', 'له', 'یا', 'اللهم', 'انت', 'انک', 'انی', 'کان', 'الا', 'ولا', 'وما', 'اذا'};

  /// [words] with the Arabic among them written right; the same list when
  /// there is none.
  List<String> write(List<String> words) {
    if (words.length < 3) return words;
    var out = _formulas(_formulas(words, _alwaysKeys, 0.8), _longKeys, 0.88);
    final keys = [for (final w in out) Quran.keyOf(w)];
    // Where nobody speaks Pashto or Dari.
    var changed = !identical(out, words);
    final made = <String>[];
    var at = 0;
    var verse = false;
    while (at < out.length) {
      final w = out[at];
      if (verse || w.contains('﴿') || _isOther(w, keys[at])) {
        verse = (verse || w.contains('﴿')) && !w.contains('﴾');
        made.add(w);
        at++;
        continue;
      }
      var end = at;
      while (end < out.length && !out[end].contains('﴿') && !_isOther(out[end], keys[end])) {
        end++;
      }
      // (It begins and ends with a word that is surely Arabic.)
      var a = at, b = end;
      while (a < b && !_own(keys[a])) {
        a++;
      }
      while (b > a && !_own(keys[b - 1])) {
        b--;
      }
      if (_isArabic(keys.sublist(a, b))) {
        changed = true;
        made
          ..addAll(out.sublist(at, a))
          ..addAll(_formulas(_letters(out.sublist(a, b)), _openingKeys, 0.82))
          ..addAll(out.sublist(b, end));
      } else {
        made.addAll(out.sublist(at, end));
      }
      at = end;
    }
    if (!changed) return words;
    out = made;
    return out;
  }

  bool _isOther(String w, String key) => _afghan.hasMatch(w) || _others.contains(key) || key.isEmpty && RegExp(r'\p{L}|\p{N}', unicode: true).hasMatch(w);

  bool _own(String k) =>
      quran.bare.containsKey(k) || _small.contains(k) || k.length > 4 && (k.startsWith('ال') || k.startsWith('وال') || k.startsWith('بال') || k.startsWith('فال'));

  bool _isArabic(List<String> keys) {
    if (keys.length < 4) return false;
    var known = 0, long = 0, small = 0;
    for (final k in keys) {
      if (k == 'و') known++;
      if (!_own(k)) continue;
      known++;
      if (k.length > 3) long++;
      if (_small.contains(k)) small++;
    }
    return known * 10 >= keys.length * 6 && long >= 2 && small >= 2;
  }

  /// Arabic letters, the hamzas of the Quran, and «و» at its word.
  List<String> _letters(List<String> words) {
    final out = <String>[];
    var and = false;
    for (final w in words) {
      if (w == 'و' || w == 'وَ') {
        if (and) out.add('و');
        and = true;
        continue;
      }
      var t = w;
      if (!_marks.hasMatch(w)) {
        final head = _head.stringMatch(w) ?? '', tail = _tail.stringMatch(w) ?? '';
        final bare = w.substring(head.length, math.max(head.length, w.length - tail.length));
        final known = quran.bare[Quran.keyOf(bare)];
        t = '$head${known ?? bare.replaceAll('ک', 'ك').replaceAll('ی', 'ي').replaceAll('ہ', 'ه')}$tail';
      }
      out.add(and ? 'و$t' : t);
      and = false;
    }
    if (and) out.add('و');
    return out;
  }

  static List<String> _formulas(List<String> words, List<_Formula> formulas, double least) {
    final keys = [for (final w in words) Quran.keyOf(w)];
    List<String>? out;
    var i = 0;
    var verse = false;
    while (i < words.length) {
      // (A verse stands as it is.)
      if (verse || words[i].contains('﴿')) {
        verse = !words[i].contains('﴾');
        out?.add(words[i]);
        i++;
        continue;
      }
      _Formula? found;
      var best = least;
      var used = 0;
      for (final f in formulas) {
        if (!f.begins(keys[i])) continue;
        final n = f.words.length;
        for (var m = math.max(2, n - 1); m <= n + 2 && i + m <= words.length; m++) {
          if (words[i + m - 1].contains('﴿')) break;
          final key = keys.sublist(i, i + m).join();
          if ((key.length - f.key.length).abs() > 4 || !f.ends(keys[i + m - 1])) continue;
          final like = Quran.alike(key, f.key) + f.key.length * 0.001;
          if (like > best) {
            best = like;
            found = f;
            used = m;
          }
        }
      }
      if (found == null) {
        out?.add(words[i]);
        i++;
        continue;
      }
      out ??= words.sublist(0, i);
      final tail = _tail.stringMatch(words[i + used - 1]) ?? '';
      out.addAll([...found.words.take(found.words.length - 1), '${found.words.last}$tail']);
      i += used;
    }
    return out ?? words;
  }
}

class _Formula {
  _Formula(String text)
      : words = text.split(' '),
        key = Quran.keyOf(text.replaceAll(' ', ''));
  final List<String> words;
  final String key;
  late final _first = Quran.keyOf(words.first), _last = Quran.keyOf(words.last);

  /// [k] is its first word, or a part of it.
  bool begins(String k) => k.isNotEmpty && k[0] == key[0] && (_first.startsWith(k) || Quran.alike(k, _first) >= 0.6);
  bool ends(String k) => _last.endsWith(k) || Quran.alike(k, _last) >= 0.6;
}

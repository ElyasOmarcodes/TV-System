/// Script clean-up for Pashto and Dari caption text.
///
/// Gemini's speech models sometimes write Pashto with Urdu letters
/// («پہ ډیر کے», «اللہ») or drop into another script for a word
/// (Devanagari, Hebrew). For an Afghan channel those letters are never
/// right, so they are mapped to the Pashto/Dari ones and foreign-script
/// words are dropped.
library;

const _map = {
  0x06C1: 'ه', // ہ heh goal
  0x06C2: 'هٔ', // ۂ
  0x06BE: 'ه', // ھ heh doachashmee
  0x06D2: 'ې', // ے yeh barree (Pashto ې in «کې», «ډېر»)
  0x06D3: 'ئ', // ۓ
  0x0688: 'ډ', // ڈ
  0x0679: 'ټ', // ٹ
  0x0691: 'ړ', // ڑ
  0x06BA: 'ن', // ں
  0x0643: 'ک', // ك Arabic kaf
  0x0649: 'ی', // ى alef maksura («تعالى» → «تعالی», as Afghan papers write it)
};

bool _foreign(int r) =>
    (r >= 0x0900 && r <= 0x097F) || // Devanagari
    (r >= 0x0590 && r <= 0x05FF) || // Hebrew
    (r >= 0x0E00 && r <= 0x0E7F) || // Thai
    (r >= 0x3040 && r <= 0x30FF) || // kana
    (r >= 0x4E00 && r <= 0x9FFF); // CJK

/// Fixes [text] for a channel in Pashto or Dari.
String fixAfghanScript(String text) {
  if (text.isEmpty) return text;
  var changed = false;
  final words = text.split(' ');
  final out = <String>[];
  var verse = false;
  for (final w in words) {
    if (w.runes.any(_foreign)) {
      changed = true;
      continue;
    }
    if (verse || w.startsWith('﴿') || isArabicWord(w)) {
      // Arabic keeps its own letters.
      verse = (verse || w.contains('﴿')) && !w.contains('﴾');
      out.add(w);
      continue;
    }
    final b = StringBuffer();
    for (final r in w.runes) {
      final m = _map[r];
      if (m != null) {
        b.write(m);
        changed = true;
      } else {
        b.writeCharCode(r);
      }
    }
    out.add(b.toString());
  }
  if (!changed) return text;
  return out.where((w) => w.isNotEmpty).join(' ').trim();
}

/// A word written as Arabic, with its vowel signs (two and more: «مثلاً»
/// is ordinary Pashto and Dari).
bool isArabicWord(String w) {
  var signs = 0;
  for (final r in w.runes) {
    if ((r >= 0x064B && r <= 0x0652) || r == 0x0670) signs++;
    if (_notArabic.contains(r)) return false;
  }
  return signs >= 2;
}

final _notArabic = 'پټچځڅډړږژښګڼېۍئگہھے'.runes.where((r) => r != 0x0626).toSet();

/// True when [text] has letters of a script no Afghan channel uses, or
/// Urdu-only letters (a sign the model guessed the wrong language).
bool looksMisheard(String text) {
  for (final r in text.runes) {
    if (_foreign(r)) return true;
    if (r == 0x06C1 || r == 0x06D2 || r == 0x0688 || r == 0x0679 || r == 0x0691 || r == 0x06BA) return true;
  }
  return false;
}

/// What a line shows for speech whose words came back as junk: the
/// correction pass writes them from the audio, or the mark goes away.
const unheardMark = '…';

final _markup = RegExp(r'[`*={}<>|\\#_~^\[\]]');
final _latinWord = RegExp(r'[A-Za-z]{2,}');

/// True when [text] cannot be the words of a broadcast: code or markup
/// symbols (a streaming model once wrote «*`Step 1: `dp` = min cost…*»
/// over Pashto news), or, when [latinOk] is false (a Pashto or Dari
/// channel without English), mostly Latin words.
bool looksLikeJunk(String text, {bool latinOk = true}) {
  if (_markup.hasMatch(text)) return true;
  if (!latinOk) {
    final latin = _latinWord.allMatches(text).length;
    if (latin >= 3 && latin * 2 >= wordsOf(text).length) return true;
  }
  return false;
}

/// True when a model has lost its way and writes a few words of Pashto or
/// Dari over and over: «د کورنۍ د ژوند د ژوند د ژوند د ژوند…» came for a
/// caller's Dari, line after line. (People say a thing three times;
/// dhikr is Arabic; in a song a refrain may well come four times: do not
/// ask there.)
bool looksLooped(String text) {
  final w = [for (final x in wordsOf(text)) foldWord(x)];
  for (var n = 1; n <= 8; n++) {
    var same = 0;
    for (var i = n; i < w.length; i++) {
      same = w[i] == w[i - n] ? same + 1 : 0;
      if (same > 2 * n && same >= 5) return tongueOf(text) != null;
    }
  }
  return false;
}

/// [text] without the unheard marks (null when nothing else is left).
String? withoutUnheard(String text) {
  if (!text.contains(unheardMark)) return text;
  final t = text.replaceAll(unheardMark, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.isEmpty ? null : t;
}

/// Words of [s] for comparing lengths (punctuation and joiners ignored).
List<String> wordsOf(String s) => s
    .split(RegExp(r'[\s\u200c.,،؛;:!?؟«»"()\[\]…-]+'))
    .where((w) => w.isNotEmpty)
    .toList();

/// How alike two texts are, 0-1: the share of [a]'s words found in [b]
/// in the same order (longest common subsequence over the longer text).
double similarity(String a, String b) {
  final x = wordsOf(_fold(a));
  final y = wordsOf(_fold(b));
  if (x.isEmpty || y.isEmpty) return x.isEmpty && y.isEmpty ? 1 : 0;
  final longer = x.length > y.length ? x.length : y.length;
  return _common(x, y) / longer;
}

/// Longest common subsequence of two word lists.
int _common(List<String> x, List<String> y) {
  final dp = List.generate(x.length + 1, (_) => List<int>.filled(y.length + 1, 0));
  for (var i = 1; i <= x.length; i++) {
    for (var j = 1; j <= y.length; j++) {
      dp[i][j] = x[i - 1] == y[j - 1]
          ? dp[i - 1][j - 1] + 1
          : (dp[i - 1][j] > dp[i][j - 1] ? dp[i - 1][j] : dp[i][j - 1]);
    }
  }
  return dp[x.length][y.length];
}

/// When [text] starts with (nearly) the words of [lead] — another
/// hearing of the same speech, a word or two different — the words that
/// follow them ('' when none). Null when [text] does not start that way.
String? afterRepeatedLead(String lead, String text, {double min = 0.6}) {
  // Compared word by word as written (a joined «تلاش‌ها» is one word).
  List<String> folded(Iterable<String> ws) => [for (final w in ws) wordsOf(_fold(w)).join()];
  final l = folded(lead.split(RegExp(r'\s+'))).where((w) => w.isNotEmpty).toList();
  final raw = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final f = folded(raw);
  if (l.isEmpty || f.isEmpty) return null;
  var best = -1.0;
  var at = 0;
  final from = l.length > 4 ? l.length - 4 : 1;
  final to = f.length < l.length + 4 ? f.length : l.length + 4;
  for (var k = from; k <= to; k++) {
    final head = f.sublist(0, k).where((w) => w.isNotEmpty).toList();
    final s = _common(l, head) / (l.length > head.length ? l.length : head.length);
    if (s >= best) {
      best = s;
      at = k;
    }
  }
  if (best < min) return null;
  return raw.sublist(at).join(' ');
}

String _fold(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    if ((r >= 0x064B && r <= 0x065F) || r == 0x0670 || r == 0x0640) continue; // harakat, tatweel
    var c = r;
    if (c == 0x064A || c == 0x0649 || c == 0x06CC || c == 0x06D0 || c == 0x06CD || c == 0x0626) c = 0x06CC;
    if (c == 0x0643) c = 0x06A9;
    if (c == 0x06C1 || c == 0x06BE || c == 0x0629) c = 0x0647;
    b.writeCharCode(c);
  }
  return b.toString();
}

/// A word by its letters only: without signs and punctuation, one shape for
/// the letters that are mixed up.
String foldWord(String w) => _fold(w).replaceAll(_noLetter, '');
final _noLetter = RegExp(r'[^\p{L}\p{N}]', unicode: true);

final _onlyPashto = RegExp('[ټډړږښځڅګڼېۍ]');
const _pashtoSmall = {
  'د', 'په', 'ته', 'چې', 'چی', 'کې', 'کی', 'دي', 'ده', 'دی', 'سره', 'او', 'یې', 'یی', 'له', 'پر', 'دا', 'هغه', 'موږ', 'تاسو', 'مونږ', 'څه', 'نه', //
  'کړي', 'کړی', 'کړ', 'شي', 'شوی', 'شوي', 'وي', 'وه', 'وو', 'کوي', 'وکړي', 'لپاره', 'څخه', 'باندې', 'باندی', 'به', 'خپل', 'زما', 'ستاسو', 'دغه', 'هم',
};
const _dariSmall = {
  'را', 'از', 'است', 'در', 'این', 'آن', 'برای', 'با', 'شد', 'شده', 'بود', 'بودند', 'هستند', 'هست', 'اند', 'کرد', 'کردند', 'کرده', 'می', 'های', 'ها', //
  'و', 'یک', 'خود', 'تا', 'شما', 'ما', 'که', 'نیز', 'باید', 'شود', 'کند', 'کنند', 'گفت', 'دارد', 'داد', 'بر', 'به', 'هم', 'ای', 'رو', 'روی', 'خوب', 'او', 'نه',
};

/// The language of a line: 'ps', 'fa', or null when it is not clear (too
/// short, mixed, Arabic).
String? tongueOf(String text) {
  final (ps, fa) = tongueWords(text);
  if (ps >= 3 && ps >= fa * 3) return 'ps';
  if (fa >= 3 && fa >= ps * 3) return 'fa';
  return null;
}

/// How many words of [text] only Pashto has, and how many only Dari. («او»
/// is "and" in Pashto and "he" in Dari: such words say nothing.)
(int, int) tongueWords(String text) {
  var ps = 0, fa = 0;
  for (final w in text.split(RegExp(r'[\s.,،؛;:!?؟«»"()]+'))) {
    if (w.isEmpty) continue;
    final pashto = _pashtoSmall.contains(w), dari = _dariSmall.contains(w) || w.startsWith('می\u200c') || w.startsWith('نمی');
    if (_onlyPashto.hasMatch(w) || pashto && !dari) {
      ps++;
    } else if (dari && !pashto) {
      fa++;
    }
  }
  return (ps, fa);
}

/// [next] without the words at its start that repeat the end of [prev]
/// (at least [minWords] of them): a streaming model's text for a new turn
/// can begin with the end of the turn before.
String stripRepeatedStart(String prev, String next, {int minWords = 2}) {
  if (prev.isEmpty || next.isEmpty) return next;
  final a = next.split(RegExp(r'\s+'));
  final p = prev.split(RegExp(r'\s+'));
  final na = [for (final w in a) _fold(w).replaceAll(RegExp(r'[.,،؛;:!?؟«»"]'), '')];
  final np = [for (final w in p) _fold(w).replaceAll(RegExp(r'[.,،؛;:!?؟«»"]'), '')];
  // The longest run at the start of next that also ends prev (all of
  // prev at most).
  for (var k = (na.length < np.length ? na.length : np.length); k >= minWords; k--) {
    var same = true;
    for (var i = 0; i < k; i++) {
      if (na[i] != np[np.length - k + i]) {
        same = false;
        break;
      }
    }
    if (same) return a.sublist(k).join(' ');
  }
  return next;
}

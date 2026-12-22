/// Finds the user's words in captions, however they are spelled.
library;

final _marks = RegExp('[\u064b-\u065f\u0670\u0640\u200d\u200e\u200f]');
final _word = RegExp('[\u0621-\u063a\u0641-\u064a\u066e-\u06d3\u06d5\u06ee\u06efA-Za-z0-9\u06f0-\u06f9\u0660-\u0669\u200c]+');

/// One spelling for letters that are mixed up when typing or listening.
String foldWord(String w) {
  final b = StringBuffer();
  for (final r in w.replaceAll(_marks, '').toLowerCase().runes) {
    b.write(switch (r) {
      0x64a || 0x6d0 || 0x6cd || 0x626 || 0x649 || 0x6d2 => 'ی',
      0x643 => 'ک',
      0x6af => 'ګ',
      0x623 || 0x625 || 0x622 => 'ا',
      0x624 => 'و',
      0x629 || 0x6c0 || 0x6be || 0x6c1 => 'ه',
      0x200c => '',
      >= 0x6f0 && <= 0x6f9 => '${r - 0x6f0}',
      >= 0x660 && <= 0x669 => '${r - 0x660}',
      _ => String.fromCharCode(r),
    });
  }
  return b.toString();
}

/// A place in a text.
class WordHit {
  const WordHit(this.phrase, this.start, this.end);

  /// The word of the rule.
  final String phrase;
  final int start;
  final int end;
}

// Endings of Pashto and Dari nouns and verbs.
const _endings = {
  '', 'ه', 'و', 'ی', 'ا', 'ان', 'انو', 'ونه', 'ونو', 'ګان', 'ګانو', 'انی', 'اني', 'یان', 'یانو', 'ین', 'ینو', 'ها', 'های', 'هایی', 'ات', 'اتو', 'م', 'ش', //
  'وی', 'یی', 'یه', 'یو', 'یګانی', 'ګانی', 'جی', 'شی', 'ول', 'یدل', 'وال', 'والو',
};

/// All places where one of [phrases] is said in [text]. A word also
/// matches with an ending («کابل» in «کابله», «انتخابات» in «انتخاباتو»).
List<WordHit> findWords(String text, Iterable<String> phrases) {
  final tokens = [for (final m in _word.allMatches(text)) (foldWord(m[0]!), m.start, m.end)];
  final hits = <WordHit>[];
  for (final p in phrases) {
    final want = [for (final m in _word.allMatches(p)) foldWord(m[0]!)];
    if (want.isEmpty) continue;
    for (var i = 0; i + want.length <= tokens.length; i++) {
      var ok = true;
      for (var k = 0; k < want.length && ok; k++) {
        ok = _same(tokens[i + k].$1, want[k]);
      }
      if (ok) hits.add(WordHit(p, tokens[i].$2, tokens[i + want.length - 1].$3));
    }
  }
  hits.sort((a, b) => a.start.compareTo(b.start));
  return hits;
}

bool _same(String said, String want) {
  if (said == want) return true;
  if (want.length < 3) return false;
  if (said.startsWith(want)) return _endings.contains(said.substring(want.length));
  // «خونه» → «خونې», «حمله» → «حملې».
  if (want.length >= 4 && (want.endsWith('ه') || want.endsWith('ی')) && said.startsWith(want.substring(0, want.length - 1))) {
    return const {'ه', 'ی', 'و', 'ګانو', 'ګانی', 'یو'}.contains(said.substring(want.length - 1));
  }
  return false;
}

/// A text in which more than one language is spoken: `دا وايي <ar>بسم الله</ar> او بیا`.
/// What stands between no marks is in the language of the piece. The server and
/// the training read the same marks (`runs` in `asr/ghag/text.py`).
library;

final _run = RegExp(r'<(ps|fa|ar|en)>(.*?)</\1>', dotAll: true);
final _mark = RegExp('</?(?:ps|fa|ar|en)>');

String plain(String text) => text.replaceAll(_mark, '');

List<({String lang, String text})> runsOf(String text, String lang) {
  final out = <({String lang, String text})>[];
  void add(String l, String t) => t.isEmpty ? null : out.add((lang: l, text: plain(t)));
  var from = 0;
  for (final m in _run.allMatches(text)) {
    add(lang, text.substring(from, m.start));
    add(m[1]!, m[2]!);
    from = m.end;
  }
  add(lang, text.substring(from));
  return out;
}

/// The languages in [text], the one of the piece first.
List<String> languagesIn(String text, String lang) => {lang, for (final r in runsOf(text, lang)) if (r.text.trim().isNotEmpty) r.lang}.toList();

/// [of] says for every letter its language; null: that of the piece.
String marked(String text, List<String?> of, String lang) {
  final out = StringBuffer();
  var i = 0;
  while (i < text.length) {
    var j = i;
    while (j < text.length && of[j] == of[i]) {
      j++;
    }
    final l = of[i], s = text.substring(i, j);
    out.write(l == null || l == lang || s.trim().isEmpty ? s : '<$l>$s</$l>');
    i = j;
  }
  return out.toString();
}

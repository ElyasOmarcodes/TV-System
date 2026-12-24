import 'types.dart';

final _place = RegExp(r'^(.+) (\d+)(?:–(\d+))?$');

/// A reciter pauses inside verses, so one verse comes in several lines.
/// Joins them again: «﴿… الثَّقَلَانِ﴾» + «﴿فَبِأَيِّ …﴾», and says from where
/// to where it goes.
(String, String?) joinRecited(List<CaptionLine> run) {
  var text = run.first.text.trim();
  final places = <(String, int, int)>[];
  for (final (i, l) in run.indexed) {
    final m = l.place == null ? null : _place.firstMatch(l.place!);
    final p = m == null ? null : (m[1]!, int.parse(m[2]!), int.parse(m[3] ?? m[2]!));
    final last = places.lastOrNull;
    final goesOn = p != null && last != null && p.$1 == last.$1 && p.$2 >= last.$2 && p.$2 <= last.$3 + 1;
    if (i > 0) {
      final next = l.text.trim();
      text = goesOn && text.endsWith('﴾') && next.startsWith('﴿')
          ? '${text.substring(0, text.length - 1)} ${next.substring(1)}'
          : '$text $next';
    }
    if (p == null) continue;
    if (goesOn) {
      places.last = (last.$1, last.$2, p.$3 > last.$3 ? p.$3 : last.$3);
    } else {
      places.add(p);
    }
  }
  return (
    text,
    places.isEmpty ? run.first.place : places.map((p) => p.$2 == p.$3 ? '${p.$1} ${p.$2}' : '${p.$1} ${p.$2}–${p.$3}').join('، ')
  );
}

/// Writes caption lines as Markdown, with who speaks and what is sung or
/// recited kept apart:
///
/// ```
/// **🎙 ویاند ۱ — کوربه** · 06:17:21
///
/// خبرې …
///
/// > **♫ نشید** · 06:18:02
/// >
/// > مصرع  
/// > مصرع
///
/// > **۞ تلاوت** · 06:19:10
/// >
/// > ﴿فَبِأَيِّ آلَاءِ رَبِّكُمَا تُكَذِّبَانِ﴾ — *الرحمن 36*
/// ```
///
/// Text can only be added at the end, so it can go straight to a file.
class MarkdownScript {
  String? _block;
  int _length = 0;
  DateTime? _last;
  String _tail = '';
  CaptionLine? _held;
  final _recited = <CaptionLine>[];

  static String title(String channel, String day) => '# $channel — $day\n';

  /// What to write for the next line.
  String add(CaptionLine line) {
    // A music mark says something only when neither side is sung.
    if (line.kind == LineKind.music) {
      if (_block == 'nasheed' || _block == 'quran') return '';
      final before = _flush();
      _held = line;
      return before;
    }
    if (line.kind == LineKind.speech && line.manner != Manner.talk) _held = null;
    if (line.kind == LineKind.speech && line.manner == Manner.quran) {
      // Held until the reciter goes on to something else (or a while).
      final before = _recited.isNotEmpty && _long(_recited, line) ? _verses() : _flushMusic();
      _recited.add(line);
      return before;
    }
    return _flush() + _write(line);
  }

  /// What still waits at the end.
  String end() {
    final t = _flush();
    _block = null;
    return t.isEmpty ? '' : t;
  }

  static bool _long(List<CaptionLine> run, CaptionLine next) =>
      run.length >= 24 || next.at.difference(run.last.at) > const Duration(seconds: 40);

  String _verses() {
    if (_recited.isEmpty) return '';
    final (text, place) = joinRecited(_recited);
    final l = _recited.first.copyWith(text: text, place: place);
    _recited.clear();
    return _write(l);
  }

  String _flush() => _verses() + _flushMusic();

  String _flushMusic() {
    final h = _held;
    _held = null;
    return h == null ? '' : _write(h);
  }

  String _write(CaptionLine line) {
    final at = _clock(line.at);
    if (line.kind != LineKind.speech) {
      _block = null;
      _last = line.at;
      return '\n*${line.text}* · $at\n';
    }
    final text = line.text.trim();
    final block = switch (line.manner) {
      Manner.nasheed => 'nasheed',
      Manner.quran => 'quran',
      Manner.talk => 'talk ${line.speaker ?? ''}${line.phone ? ' phone' : ''}',
    };
    final gap = _last == null ? Duration.zero : line.at.difference(_last!);
    final ended = _tail.isNotEmpty && '.!?؟۔…'.contains(_tail[_tail.length - 1]);
    final go = block == _block && gap < const Duration(seconds: 40) && !(block.startsWith('talk') && ended && _length > 500);
    final same = block == _block;
    _last = line.at;
    _tail = text;
    if (go) {
      _length += text.length;
      return switch (line.manner) {
        Manner.nasheed => '  \n> $text',
        Manner.quran => '  \n> ${_verse(line)}',
        Manner.talk => ' $text',
      };
    }
    _block = block;
    _length = text.length;
    return '\n\n${switch (line.manner) {
      Manner.nasheed => '> **♫ نشید** · $at\n>\n> $text',
      Manner.quran => '> **۞ تلاوت** · $at\n>\n> ${_verse(line)}',
      // The same person goes on: a new paragraph is enough.
      Manner.talk => same && gap < const Duration(seconds: 40) ? text : '**${speakerName(line)}** · $at\n\n$text',
    }}';
  }

  static String _verse(CaptionLine l) => l.place == null ? l.text : '${l.text} — *${l.place}*';

  /// «🎙 ویاند ۱ — کوربه».
  static String speakerName(CaptionLine l) {
    final n = l.speaker;
    final who = l.who;
    return '${l.phone ? '📞' : '🎙'} ${n == null ? 'خبرې' : 'ویاند ${_digits(n)}'}${who == null || who.isEmpty ? '' : ' — $who'}';
  }

  static String _digits(int n) => [for (final c in '$n'.codeUnits) String.fromCharCode(0x06F0 + c - 48)].join();

  static String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
  static String _two(int v) => v.toString().padLeft(2, '0');

  /// All of [lines] as one document.
  static String document(String channel, List<CaptionLine> lines) {
    final md = MarkdownScript();
    final b = StringBuffer();
    if (lines.isNotEmpty) {
      final t = lines.first.at;
      b.write(title(channel, '${t.year}-${_two(t.month)}-${_two(t.day)}'));
    }
    for (final l in lines) {
      b.write(md.add(l));
    }
    b.write(md.end());
    return '${b.toString().trimRight()}\n';
  }
}

import 'text_fix.dart';
import 'types.dart';

/// Turns engine output into readable caption lines.
///
/// - finals are appended to the open line; a line closes at the end of a
///   sentence, when it gets long, after a pause, or when the scene
///   changes (so music or a phone call starts on its own line);
/// - interim text (what is being said right now) is shown after the open
///   line and replaced on every update;
/// - text models invent on music or noise ("thanks for watching"),
///   exact repeats, word loops and context echoes are dropped;
/// - markers: "♪ music" when music starts, "📞 phone" when a caller is on;
/// - with [refine], a closed speech line is handed to [onClosed] and shows
///   its streaming text until [revise] gives the checked text (or [keep]
///   says there is none); lines are made of whole engine finals so each
///   line's audio is known.
class CaptionAssembler {
  CaptionAssembler({this.maxLines = 300, this.onLine, this.onClosed, this.refine = false, this.shape, DateTime Function()? clock})
      : _now = clock ?? DateTime.now;

  final int maxLines;

  /// Gives a line's text its last form (verses of the Quran written right,
  /// songs told from talk); null: the line is not worth keeping. [last]:
  /// no better text will come.
  final LineShape? Function(CaptionLine line, List<CaptionLine> before, {required bool last})? shape;

  /// Called with every finished line (for the transcript file): at once,
  /// or once its text is checked.
  final void Function(CaptionLine line)? onLine;

  /// Called with every closed speech line when [refine] is on.
  void Function(CaptionLine line)? onClosed;

  /// Closed speech lines wait for [revise] or [keep].
  bool refine;
  final DateTime Function() _now;

  final List<CaptionLine> lines = [];
  String open = '';
  String interim = '';
  int pending = 0;

  /// Bumped on every change; widgets compare it to skip rebuilds.
  int revision = 0;

  DateTime? _openStarted;
  DateTime? _lastFinal;
  bool _openPhone = false;
  String? _openLang;
  Duration? _openLatency;
  AudioScene _scene = AudioScene.unknown;
  int _id = 0;
  final List<(String, int?)> _recent = [];
  final List<int> _latenciesMs = [];
  final List<int> _openSegments = [];
  bool _openNoAudio = false;
  int? _openFrom;
  int? _openTo;
  final Map<int, CaptionLine> _checking = {};

  /// Finished lines wait here until every earlier line is finished, so the
  /// transcript file is written in order.
  final List<CaptionLine> _toWrite = [];

  /// Lines being checked.
  int get checking => _checking.length;

  AudioScene get scene => _scene;

  /// Median delay from the end of speech to its text, last 20 finals.
  Duration? get latency {
    if (_latenciesMs.isEmpty) return null;
    final s = [..._latenciesMs]..sort();
    return Duration(milliseconds: s[s.length ~/ 2]);
  }

  int? _interimFrom;
  int? _interimTo;

  /// Finished pieces and the words being recognised, as one text, and the
  /// speech it covers.
  String get openText => interim.isEmpty ? open : (open.isEmpty ? interim : '$open $interim');
  int? get openFrom => _openFrom ?? _interimFrom;
  int? get openTo => interim.isEmpty ? _openTo : _interimTo;

  void setInterim(String text, {int? from, int? to}) {
    _interimFrom = from;
    _interimTo = to;
    final t = _collapseLoops(text.trim());
    if (t == interim) return;
    interim = _isJunk(t) ? '' : t;
    revision++;
  }

  void setPending(int n) {
    if (n == pending) return;
    pending = n;
    revision++;
  }

  /// Adds finished text ([segment]: the engine piece it came from).
  /// Returns false when it was dropped as junk.
  bool addFinal(String text, {String? lang, Duration? latency, bool phone = false, int? segment, int? from, int? to}) {
    interim = '';
    revision++;
    var t = _collapseLoops(text.trim());
    // Speech whose streaming text was junk: a mark the check fills in from
    // the audio (without audio nothing could, so nothing is shown).
    final unheard = t == unheardMark;
    if (unheard) {
      if (segment == null) return false;
    } else {
      if (t.isEmpty || _isJunk(t)) return false;
      final norm = normalizeForCompare(t);
      if (norm.isEmpty) return false;
      // Said again right away, or with no sound of its own: an echo of the
      // engine. The refrain of a sura or a song comes back after other
      // words, with new sound, and stays.
      final again = _recent.lastIndexWhere((r) => r.$1 == norm);
      if (again >= 0) {
        final heard = _recent[again].$2;
        if (again == _recent.length - 1 || heard == null || from == null || from < heard) return false;
      }
      t = _stripOverlap(open.isNotEmpty ? open : (lines.isEmpty ? '' : lines.last.text), t);
      if (t.isEmpty) return false;
      _recent.add((norm, to));
      if (_recent.length > 4) _recent.removeAt(0);
    }
    if (latency != null && latency.inMilliseconds >= 0 && latency.inSeconds < 60) {
      _latenciesMs.add(latency.inMilliseconds);
      if (_latenciesMs.length > 20) _latenciesMs.removeAt(0);
    }

    final now = _now();
    if (open.isNotEmpty && phone != _openPhone) _close();
    // A cut between turns can fall inside a joined word (a zero-width
    // non-joiner starts the piece: «بنیادی» + «‌ترین») or before a comma.
    final joined = t.startsWith('\u200c');
    final ends = _firstEnd.firstMatch(t);
    if (ends != null) {
      // A full stop at the start belongs to the words before it.
      final mark = ends[1]!;
      if (open.isNotEmpty) {
        if (!_endsSentence(open)) open = '$open$mark';
        if (open.length >= 24) _close();
      } else if (lines.isNotEmpty) {
        final l = lines.last;
        if (l.kind == LineKind.speech && l.state == TextState.live && !_endsSentence(l.text)) {
          lines[lines.length - 1] = l.copyWith(text: '${l.text}$mark');
        }
      }
      t = t.substring(ends.end);
    }
    t = t.replaceFirst(_leadingMarks, '');
    if (t.isEmpty) return false;
    // A line holds whole pieces: one that would make it too long starts a
    // new line (so each line's audio is known for the check).
    if (open.isNotEmpty && open.length + 1 + t.length > maxLineChars && !joined) _close();
    if (open.isEmpty) {
      _openStarted = now;
      _openPhone = phone;
      _openLang = lang;
      _openLatency = latency;
      open = t;
    } else {
      open = joined ? '$open\u200c$t' : '$open $t';
      _openLang ??= lang;
    }
    if (segment != null) {
      _openSegments.add(segment);
    } else {
      _openNoAudio = true; // part of the line has no known audio: not checked
    }
    _openFrom ??= from;
    _openTo = to ?? _openTo;
    _lastFinal = now;
    // A very long piece (with the server's own turns, a fluent speaker can
    // give a minute of text at once) becomes several lines; those are not
    // checked, as the audio of each part is not known.
    if (open.length > maxLineChars * 5 ~/ 2) {
      _openSegments.clear();
      while (open.length > maxLineChars) {
        final cut = splitPoint(open, maxLineChars);
        final rest = open.substring(cut).trim();
        open = open.substring(0, cut).trim();
        _close();
        if (rest.isEmpty) break;
        _openStarted = now;
        _openPhone = phone;
        _openLang = lang;
        open = rest;
      }
    }
    if (_endsSentence(open) && open.length >= 24) _close();
    return true;
  }

  /// A better text for line [id], which is still being checked.
  void improve(int id, String text, {String? model}) {
    final line = _checking[id];
    final i = _indexOf(id);
    final t = _collapseLoops(text.trim());
    if (line == null || i < 0 || t.isEmpty || _isJunk(t) || t == line.text) return;
    final now = _shaped(line.copyWith(text: t, model: model, liveText: line.liveText ?? line.text), i, last: false);
    if (now == null) return;
    lines[i] = now;
    _checking[id] = now;
    final w = _toWrite.indexWhere((l) => l.id == id);
    if (w >= 0) _toWrite[w] = now;
    revision++;
  }

  /// The checked form of line [id]: nothing (it was a repeat or only
  /// instruments), one line, or several when the speaker changed in it.
  void settle(int id, List<({String text, Manner manner, int? speaker, String? who})> parts, {String? model}) {
    final line = _checking.remove(id);
    if (line == null) return;
    var i = _indexOf(id);
    final done = <CaptionLine>[];
    final total = parts.fold<int>(0, (n, p) => n + p.text.length);
    var before = 0;
    for (final p in parts) {
      final t = _collapseLoops(p.text.trim());
      final from = line.from, to = line.to;
      int? place(int chars) =>
          from == null || to == null || total == 0 ? null : from + (to - from) * chars ~/ total;
      final a = place(before), b = place(before + p.text.length);
      before += p.text.length;
      if (t.isEmpty || _isJunk(t)) continue;
      final first = done.isEmpty;
      final at = first || a == null || from == null ? line.at : line.at.add(Duration(milliseconds: (a - from) * 1000 ~/ kSampleRate));
      final live = line.liveText ?? line.text;
      final made = CaptionLine(
        id: first ? id : _id++,
        text: t,
        at: at,
        kind: line.kind,
        lang: line.lang,
        latency: line.latency,
        phone: line.phone,
        segments: line.segments,
        state: TextState.verified,
        model: model,
        liveText: !first || t == live ? null : live,
        from: parts.length == 1 ? from : a,
        to: parts.length == 1 ? to : b,
        manner: p.manner,
        speaker: p.speaker,
        who: p.who,
      );
      final s = _shaped(made, i >= 0 ? i : lines.length, last: true, extra: done);
      if (s != null) done.add(s);
    }
    if (i >= 0) {
      lines.replaceRange(i, i + 1, done);
      // «♪» between two verses or two lines of a song says nothing.
      if (done.isNotEmpty && done.first.manner != Manner.talk) i = _dropMark(i);
    }
    revision++;
    _finishAs(line, done);
  }

  /// Removes a music mark before the sung or recited line at [i].
  int _dropMark(int i) {
    if (i < 1 || lines[i - 1].kind != LineKind.music) return i;
    final mark = lines.removeAt(i - 1);
    _toWrite.removeWhere((l) => l.id == mark.id);
    return i - 1;
  }

  CaptionLine? _shaped(CaptionLine line, int i, {required bool last, List<CaptionLine> extra = const []}) {
    final f = shape;
    if (f == null) return line;
    final from = i > 20 ? i - 20 : 0;
    final s = f(line, [...lines.sublist(from, i.clamp(0, lines.length)), ...extra], last: last);
    return s == null ? null : line.shaped(s);
  }

  /// The checked text of line [id]. An empty text removes the line (the
  /// check heard no speech in it). Returns false if the line is not
  /// waiting for a check.
  bool revise(int id, String text, {String? model}) {
    final line = _checking.remove(id);
    if (line == null) return false;
    var t = _collapseLoops(text.trim());
    final i = _indexOf(id);
    if (t.isEmpty || _isJunk(t)) {
      if (wordsOf(line.text).length <= 2 && i >= 0) {
        lines.removeAt(i);
        revision++;
        _finishAs(line, const []);
        return true;
      }
      _keepLine(line, i);
      return true;
    }
    final next = line.copyWith(
      text: t,
      state: TextState.verified,
      model: model,
      liveText: t == line.text ? null : line.text,
    );
    final done = _shaped(next, i < 0 ? lines.length : i, last: true) ?? next;
    if (i >= 0) lines[i] = done;
    revision++;
    _finish(done);
    return true;
  }

  /// Line [id] keeps its streaming text.
  void keep(int id) {
    final line = _checking.remove(id);
    if (line == null) return;
    _keepLine(line, _indexOf(id));
  }

  void _keepLine(CaptionLine line, int i) {
    // A mark nobody filled in goes away (with its line if nothing is left).
    final text = withoutUnheard(line.text);
    final done = text == null
        ? null
        : _shaped(line.copyWith(state: TextState.kept, text: text), i < 0 ? lines.length : i, last: true);
    if (done == null) {
      if (i >= 0) lines.removeAt(i);
      revision++;
      _finishAs(line, const []);
      return;
    }
    if (i >= 0) {
      lines[i] = done;
      if (done.manner != Manner.talk) _dropMark(i);
    }
    revision++;
    _finish(done);
  }

  void _finish(CaptionLine line) => _finishAs(line, [line]);

  /// Writes what became of [line] once the lines before it are written.
  void _finishAs(CaptionLine line, List<CaptionLine> done) {
    final at = _toWrite.indexWhere((l) => l.id == line.id);
    if (at >= 0) _toWrite.replaceRange(at, at + 1, done);
    while (_toWrite.isNotEmpty && !_checking.containsKey(_toWrite.first.id)) {
      onLine?.call(_toWrite.removeAt(0));
    }
  }

  /// Every line still waiting keeps its text (the session stops).
  void keepAll() {
    for (final id in [..._checking.keys]) {
      keep(id);
    }
  }

  int _indexOf(int id) {
    for (var i = lines.length - 1; i >= 0; i--) {
      if (lines[i].id == id) return i;
    }
    return -1;
  }

  /// The longest caption line.
  static const maxLineChars = 110;

  /// The interim text as shown: a long guess is cut to its last words, so
  /// the live line never covers the screen.
  String get interimShown => tailOf(interim, 140);

  /// Call often (the session does every 100 ms): closes a line after a
  /// pause of 3.5 s.
  void tick() {
    final last = _lastFinal;
    if (open.isNotEmpty && last != null &&
        _now().difference(last) > const Duration(milliseconds: 3500)) {
      _close();
    }
  }

  /// The analyser's scene, to start music and phone markers.
  ///
  /// [at]: where it begins, in samples (engine text comes later than the
  /// scene: lines spoken before it are put in front of the marker).
  void setScene(AudioScene s, {int? at}) {
    if (s == _scene) return;
    final before = _scene;
    _scene = s;
    revision++;
    if (s == AudioScene.music) {
      _close();
      _marker('♪ موسیقي', LineKind.music, at);
    } else if (s == AudioScene.phone) {
      _close();
      _marker('📞 ټلیفوني اړیکه', LineKind.phone, at);
    } else if (before == AudioScene.phone && s.hasSpeech) {
      _close();
    }
  }

  void info(String text) {
    _close();
    _marker(text, LineKind.info);
  }

  /// Closes the open line now.
  void flush() => _close();

  void clear() {
    lines.clear();
    open = '';
    interim = '';
    _recent.clear();
    _openSegments.clear();
    _openNoAudio = false;
    revision++;
  }

  void _marker(String text, LineKind kind, [int? at]) {
    // One marker per episode: do not stack "♪" lines.
    if (lines.isNotEmpty && lines.last.kind == kind && lines.last.text == text) return;
    _push(CaptionLine(id: _id++, text: text, at: _now(), kind: kind, from: at, to: at));
  }

  void _close() {
    if (open.isEmpty) return;
    final check = refine && _openSegments.isNotEmpty && !_openNoAudio;
    // Not checked: an unheard mark could never be filled in.
    final text = check ? open : withoutUnheard(open);
    if (text == null) {
      open = '';
      _openLang = null;
      _openLatency = null;
      _openSegments.clear();
      _openNoAudio = false;
      revision++;
      return;
    }
    var line = CaptionLine(
      id: _id++,
      text: text,
      at: _openStarted ?? _now(),
      lang: _openLang,
      latency: _openLatency,
      phone: _openPhone,
      kind: LineKind.speech,
      state: check ? TextState.checking : TextState.live,
      segments: List.unmodifiable(_openSegments),
      from: _openFrom,
      to: _openTo,
    );
    _openFrom = null;
    _openTo = null;
    open = '';
    _openLang = null;
    _openLatency = null;
    _openSegments.clear();
    _openNoAudio = false;
    final s = _shaped(line, lines.length, last: !check);
    if (s == null) {
      revision++;
      return;
    }
    line = s;
    if (line.manner != Manner.talk) _dropMark(lines.length);
    if (check) {
      _checking[line.id] = line;
      _push(line, finished: false);
      onClosed?.call(line);
    } else {
      _push(line);
    }
  }

  void _push(CaptionLine line, {bool finished = true}) {
    // The words before a song can be written after the song was heard.
    var i = lines.length;
    final from = line.from;
    if (from != null && line.kind == LineKind.speech) {
      while (i > 0 && lines[i - 1].kind != LineKind.speech && (lines[i - 1].from ?? 0) > from) {
        i--;
      }
    }
    // The clock never runs backwards on the page.
    if (i > 0 && lines[i - 1].at.isAfter(line.at)) line = line.copyWith(at: lines[i - 1].at);
    for (var k = i; k < lines.length && lines[k].at.isBefore(line.at); k++) {
      lines[k] = lines[k].copyWith(at: line.at);
    }
    lines.insert(i, line);
    if (lines.length > maxLines) lines.removeRange(0, lines.length - maxLines);
    revision++;
    if (finished && _toWrite.isEmpty) {
      onLine?.call(line);
    } else {
      _toWrite.add(line);
    }
  }

  /// Where to cut [s] to at most [max] characters: after the last
  /// sentence end, else the last comma, else the last space.
  static int splitPoint(String s, int max) {
    if (s.length <= max) return s.length;
    final from = max * 2 ~/ 5;
    for (final marks in const ['.!?؟۔…', '،,;؛:']) {
      for (var i = max - 1; i >= from; i--) {
        if (marks.contains(s[i]) && (i + 1 >= s.length || s[i + 1] == ' ')) return i + 1;
      }
    }
    final space = s.lastIndexOf(' ', max);
    return space > from ? space : max;
  }

  static bool _endsSentence(String s) {
    if (s.isEmpty) return false;
    return '.!?؟۔…'.contains(s[s.length - 1]);
  }

  /// Phrases speech models produce on music, noise or silence.
  static final List<String> _junkWhole = [
    'thank you', 'thanks', 'thank you for watching', 'thanks for watching',
    'thank you very much', 'bye', 'you', 'music', 'applause', 'silence',
    'no speech', 'inaudible', 'مننه', 'تشکر', 'ممنون', 'موسیقی', 'موسیقي',
  ].map(normalizeForCompare).toList();

  static final List<String> _junkParts = [
    'subtitles by', 'subscribe', 'amara.org', 'captions by', 'translated by',
    'زیرنویس', 'سبسکرایب', 'سابسکرایب', 'مشترک شوید', 'ترجمه از', 'لایک کنید',
  ].map(normalizeForCompare).toList();

  static final RegExp _firstEnd = RegExp(r'^[\s\u200c]*([.!?؟۔])(?![.\d])[\s.!?؟۔،,]*');
  static final RegExp _leadingMarks = RegExp('^[\\s\u200c،,;؛]+');

  static final RegExp _twoLetters = RegExp(r'\p{L}{2,}', unicode: true);

  static bool _isJunk(String t) {
    if (looksLikeJunk(t)) return true;
    final n = normalizeForCompare(t);
    if (n.isEmpty) return true;
    if (_junkWhole.contains(n)) return true;
    for (final p in _junkParts) {
      if (n.contains(p)) return true;
    }
    // Only symbols, digits or a single letter.
    return !_twoLetters.hasMatch(t);
  }

  /// "و و و و و" or a phrase repeated many times: keep two.
  static String _collapseLoops(String t) {
    final words = t.split(RegExp(r'\s+'));
    if (words.length < 6) return t;
    for (var n = 1; n <= 4; n++) {
      final out = <String>[];
      var i = 0;
      var changed = false;
      while (i < words.length) {
        if (i + n * 3 <= words.length) {
          final unit = words.sublist(i, i + n).join(' ');
          var reps = 1;
          while (i + n * (reps + 1) <= words.length &&
              words.sublist(i + n * reps, i + n * (reps + 1)).join(' ') == unit) {
            reps++;
          }
          if (reps >= 3) {
            out.addAll(words.sublist(i, i + n));
            out.addAll(words.sublist(i, i + n));
            i += n * reps;
            changed = true;
            continue;
          }
        }
        out.add(words[i]);
        i++;
      }
      if (changed) return out.join(' ');
    }
    return t;
  }

  /// Drops words at the start of [next] that repeat the end of [prev]
  /// (clip engines sometimes repeat the context they were given).
  static String _stripOverlap(String prev, String next) {
    if (prev.isEmpty) return next;
    final a = prev.split(RegExp(r'\s+'));
    final b = next.split(RegExp(r'\s+'));
    final na = a.map(normalizeForCompare).toList();
    final nb = b.map(normalizeForCompare).toList();
    for (var k = (a.length < b.length ? a.length : b.length).clamp(0, 12); k >= 3; k--) {
      var same = true;
      for (var i = 0; i < k; i++) {
        if (na[a.length - k + i] != nb[i]) {
          same = false;
          break;
        }
      }
      if (same) return b.sublist(k).join(' ');
    }
    // The same words heard a little differently: five and more, one in five
    // may differ.
    for (var k = (a.length < b.length ? a.length : b.length).clamp(0, 24); k >= 5; k--) {
      var same = 0, other = false;
      for (var i = 0; i < k && !other; i++) {
        final x = _fold(na[a.length - k + i]), y = _fold(nb[i]);
        if (x == y) {
          same++;
        } else {
          other = !_near(x, y);
        }
      }
      if (!other && same * 5 >= k * 4) return b.sublist(k).join(' ');
    }
    return next;
  }

  /// Two hearings of one word: most letters are the same.
  static bool _near(String a, String b) {
    final n = a.length > b.length ? a.length : b.length;
    if (n < 3 || (a.length - b.length).abs() > 2) return false;
    final rest = [...b.split('')];
    final common = a.split('').where(rest.remove).length;
    return common * 3 >= n * 2;
  }

  static String _fold(String w) => w.replaceAll(RegExp('[ېۍئي]'), 'ی');
}

/// Lower-case, without punctuation, diacritics or zero-width joiners, and
/// with Arabic letter forms mapped to Persian/Pashto ones, for comparing
/// caption text.
String normalizeForCompare(String s) {
  final b = StringBuffer();
  var space = true;
  for (final r in s.toLowerCase().runes) {
    if (r >= 0x064B && r <= 0x065F || r == 0x0670 || r == 0x200C || r == 0x200D || r == 0x0640) {
      continue; // harakat, superscript alef, ZWNJ/ZWJ, tatweel
    }
    var c = r;
    if (c == 0x064A || c == 0x0649) c = 0x06CC; // ي ى → ی
    if (c == 0x0643) c = 0x06A9; // ك → ک
    final ch = String.fromCharCode(c);
    if (_letterOrDigit.hasMatch(ch)) {
      b.write(ch);
      space = false;
    } else if (!space) {
      b.write(' ');
      space = true;
    }
  }
  return b.toString().trim();
}

final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);

/// The end of [text], at most [max] characters, starting at a word.
String tailOf(String text, int max) {
  if (text.length <= max) return text;
  var start = text.length - max;
  final space = text.indexOf(' ', start);
  if (space >= 0 && space < text.length - 1) start = space + 1;
  return '… ${text.substring(start)}';
}

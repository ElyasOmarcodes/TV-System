import 'text_fix.dart';
import 'types.dart';
import 'word_times.dart';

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

  /// Finished pieces of the line that is not closed yet.
  String get open => _openText;
  String _openText = '';
  final _open = <_Piece>[];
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
  final Map<int, CaptionLine> _checking = {};

  /// The ids of the [lines] that are in the transcript file. A line waits
  /// until every earlier one is finished, so the file is written in order.
  final _written = <int>{};

  /// A second ear hears the sound along the clock ([replace], [release]):
  /// everything after [_settled] waits for it.
  bool byTime = false;
  int _settled = 0;
  int _sure = 0;

  /// The time of day at which a sample is heard (null: now).
  DateTime Function(int sample)? clockAt;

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
  int? get openFrom => _open.map((p) => p.from).nonNulls.firstOrNull ?? _interimFrom;
  int? get openTo => interim.isEmpty ? _open.lastOrNull?.to : _interimTo;

  /// Where each word of [openText] begins, when the engine knows.
  List<int>? get openTimes => interim.isEmpty ? _timesOfOpen() : null;

  List<int>? _timesOfOpen() {
    if (_open.isEmpty || _open.any((p) => p.times == null || p.joined)) return null;
    final times = [for (final p in _open) ...p.times!];
    return times.length == open.split(' ').length ? times : null;
  }

  void setInterim(String text, {int? from, int? to}) {
    var t = _collapseLoops(text.trim());
    if (from != null && to != null && from < _settled) {
      // The second ear was faster.
      t = to - _settled < kSampleRate ? '' : _after(t, from, to, _settled);
      from = _settled;
    }
    _interimFrom = from;
    _interimTo = to;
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
  bool addFinal(String text, {String? lang, Duration? latency, bool phone = false, int? segment, int? from, int? to, List<int>? times}) {
    interim = '';
    revision++;
    var t = _collapseLoops(text.trim());
    // Speech whose streaming text was junk: a mark the check fills in from
    // the audio (without audio nothing could, so nothing is shown).
    final unheard = t == unheardMark;
    if (unheard) {
      if (segment == null) return false;
    } else {
      if (from != null && to != null && from < _settled) {
        if ((from + to) ~/ 2 < _settled) return _lateFinal(t, from, to, lang: lang, phone: phone);
        t = _after(t, from, to, _settled);
        from = _settled;
      }
      if (t.isEmpty || _isJunk(t)) return false;
      final norm = normalizeForCompare(t);
      if (norm.isEmpty) return false;
      // Said again right away, or with no sound of its own: an echo of the
      // engine. The refrain of a sura or a song comes back after other
      // words, with new sound, and stays. (An engine that knows the time of
      // every word has heard each of them: no echoes.)
      final again = times != null ? -1 : _recent.lastIndexWhere((r) => r.$1 == norm);
      if (again >= 0) {
        final heard = _recent[again].$2;
        if (again == _recent.length - 1 || heard == null || from == null || from < heard) return false;
      }
      if (times == null) t = _stripOverlap(open.isNotEmpty ? open : (lines.isEmpty ? '' : lines.last.text), t);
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
        if (!_endsSentence(open)) {
          _open.last.text += mark;
          _join();
        }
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
    } else {
      _openLang ??= lang;
    }
    // (A piece without known audio: the line is not checked.)
    _open.add(_Piece(t,
        segment: segment,
        from: from,
        to: to,
        times: times == null || to == null ? null : retime(text.trim().split(' '), times, t.split(' '), end: to),
        joined: joined && _open.isNotEmpty));
    _join();
    _lastFinal = now;
    // A very long piece (with the server's own turns, a fluent speaker can
    // give a minute of text at once) becomes several lines; those are not
    // checked, as the audio of each part is not known.
    if (open.length > maxLineChars * 5 ~/ 2) {
      final all = open, a = openFrom, b = _open.last.to;
      int? place(int chars) => a == null || b == null ? null : a + (b - a) * chars ~/ all.length;
      var rest = all;
      while (rest.isNotEmpty) {
        final cut = rest.length > maxLineChars ? splitPoint(rest, maxLineChars) : rest.length;
        final part = rest.substring(0, cut).trim();
        _open
          ..clear()
          ..add(_Piece(part, from: place(all.length - rest.length), to: place(all.length - rest.length + cut)));
        _join();
        rest = rest.substring(cut).trim();
        if (rest.isEmpty) break;
        _close();
        _openStarted = now;
        _openPhone = phone;
        _openLang = lang;
      }
    }
    if (_endsSentence(open) && open.length >= 24) _close();
    return true;
  }

  void _join() {
    final b = StringBuffer();
    for (final p in _open) {
      if (b.isNotEmpty) b.write(p.joined ? '\u200c' : ' ');
      b.write(p.text);
    }
    _openText = b.toString();
  }

  /// A piece the first ear gives after the second one has written that
  /// part: taken only where nothing stands.
  bool _lateFinal(String text, int from, int to, {String? lang, bool phone = false}) {
    if (_isJunk(text)) return false;
    var covered = 0;
    var i = 0;
    for (final (k, l) in lines.indexed) {
      final a = l.from, b = l.to;
      if (a == null || b == null) continue;
      if (a <= from) i = k + 1;
      if (l.kind == LineKind.speech && b > from && a < to) covered += (b < to ? b : to) - (a > from ? a : from);
    }
    if (covered * 3 > to - from || wordsOf(text).length < 3) return false;
    final line = _shaped(
        CaptionLine(id: _id++, text: text, at: _timeOf(from), lang: lang, phone: phone, state: TextState.kept, from: from, to: to), i,
        last: true);
    if (line == null) return false;
    _insert(i, line);
    return true;
  }

  DateTime _timeOf(int? sample, [DateTime? or]) => sample == null ? or ?? _now() : clockAt?.call(sample) ?? or ?? _now();

  /// The words of [text], spoken between [from] and [to], that come after
  /// [cut]: what stands on the lines there already is recognised, else the
  /// time decides.
  String _after(String text, int from, int to, int cut) {
    final there = <String>[];
    for (final l in lines.reversed.take(12).toList().reversed) {
      if (l.kind != LineKind.speech || (l.to ?? 0) <= from) continue;
      final words = l.text.split(' ');
      final times = l.times;
      there.addAll(times == null || times.length != words.length
          ? words
          : [for (var i = 0; i < words.length; i++) if (times[i] >= from - kSampleRate * 3 ~/ 10) words[i]]);
    }
    final rest = there.isEmpty ? null : afterRepeatedLead(there.join(' '), text, min: 0.5);
    if (rest != null) return rest;
    final words = text.split(' ');
    return words.skip((words.length * (cut - from) / (to - from)).round().clamp(0, words.length)).join(' ');
  }

  /// What the second ear heard between [from] and [to] takes the place of
  /// all that stands there.
  ///
  /// Lines that cross [to] keep the words after it. The new lines take the
  /// ids of the old ones, one after the other, so a page that shows them
  /// changes the words and does not jump.
  ///
  /// The words after [sure] will be heard once more: their lines are not
  /// given out yet.
  void replace(int from, int to, List<CaptionLine> made, {int? sure}) {
    if (to <= _settled) return;
    _sure = sure ?? to;
    // The file goes this far: what is in it is not written twice, and all
    // that is said after it goes in.
    var end = 0;
    int? cut;
    // A line that began before keeps the words it had until then.
    for (final (i, l) in lines.indexed) {
      final a = l.from, b = l.to, times = l.times;
      if (a == null || b == null || times == null || a >= from || b <= from) continue;
      final words = l.text.split(' ');
      final n = times.where((t) => t < from).length;
      if (n == 0 || times.length != words.length) continue;
      lines[i] = l.copyWith(text: words.take(n).join(' '), to: from, times: times.sublist(0, n));
      if (_written.contains(l.id)) end = b;
      cut = i;
    }
    bool inside(CaptionLine l) {
      final a = l.from;
      if (a == null) return false;
      return a < to && ((a + (l.to ?? a)) ~/ 2 >= from || a >= from);
    }

    var first = lines.length, last = 0;
    for (final (i, l) in lines.indexed) {
      if (!inside(l)) continue;
      if (i < first) first = i;
      last = i + 1;
    }
    if (first >= last) {
      // Nothing there: after the last line that began before.
      first = 0;
      for (final (i, l) in lines.indexed) {
        if ((l.from ?? 0) <= from) first = i + 1;
      }
      last = first;
    }
    final old = lines.sublist(first, last);
    final crossing = [for (final l in old) if (l.kind == LineKind.speech && l.to != null && l.to! - to > kSampleRate * 3 ~/ 10) l];
    final ids = [for (final l in old) if (!crossing.contains(l) && inside(l)) l.id];
    final now = <CaptionLine>[];
    for (final l in made) {
      now.add(l.copyWith(id: ids.isEmpty ? _id++ : ids.removeAt(0), at: _timeOf(l.from, l.at.year < 2000 ? null : l.at)));
    }
    // …and the last word or two of its sentence, heard anew.
    if (cut != null && now.isNotEmpty) {
      final a = lines[cut], b = now.first;
      if (b.kind == LineKind.speech &&
          (b.speaker, b.manner, b.phone) == (a.speaker, a.manner, a.phone) &&
          b.times != null &&
          b.from! - a.to! < kSampleRate &&
          (b.to! < end + kSampleRate ~/ 2 || !_written.contains(a.id)) &&
          a.text.length + b.text.length < 110 &&
          !_endsSentence(a.text)) {
        final line = a.copyWith(text: '${a.text} ${b.text}', to: b.to, times: [...a.times!, ...b.times!]);
        final at = old.indexOf(a);
        if (at >= 0) old[at] = line;
        lines[cut] = line;
        now.removeAt(0);
      }
    }
    final others = [for (final l in old) if (!inside(l)) l];
    lines.replaceRange(first, last, [...others, ...now]);
    for (final l in old) {
      if (!inside(l)) continue;
      _checking.remove(l.id);
      if (_written.contains(l.id) && (l.to ?? l.from!) > end) end = l.to ?? l.from!;
      if (!crossing.contains(l)) _written.remove(l.id);
    }
    for (final l in now) {
      final a = l.from ?? from;
      if ((a + (l.to ?? a)) ~/ 2 < end) _written.add(l.id);
    }
    // (Their words are compared with the new lines, which stand there now.)
    _settled = to;
    for (final l in crossing) {
      final rest = _after(l.text, l.from!, l.to!, to);
      if (rest.isEmpty || _isJunk(rest)) continue;
      final tail = l.copyWith(text: rest, from: to, at: _timeOf(to, l.at));
      lines.insert(first + others.length + now.length, tail);
      if (l.state == TextState.checking) _checking[l.id] = tail;
    }
    // The line that is not closed yet.
    for (var i = 0; i < _open.length;) {
      final p = _open[i];
      if (p.from == null || p.to == null || p.from! >= to) break;
      final rest = p.to! - to > kSampleRate * 3 ~/ 10 ? _after(p.text, p.from!, p.to!, to) : '';
      if (rest.isEmpty) {
        _open.removeAt(i);
      } else {
        _open[i] = _Piece(rest, segment: p.segment, from: to, to: p.to, joined: false);
        i++;
      }
    }
    _join();
    if (_interimFrom != null && _interimFrom! < to) setInterim(interim, from: _interimFrom, to: _interimTo);
    revision++;
    _write();
  }

  /// The speaker [from] was [to] all the time.
  void sameSpeaker(int from, int to) {
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].speaker != from) continue;
      lines[i] = lines[i].copyWith(speaker: to);
      if (_checking.containsKey(lines[i].id)) _checking[lines[i].id] = lines[i];
      revision++;
    }
  }

  /// [speaker] turns out to be on the telephone: so were the words this
  /// voice said (since [from]) before anybody could tell. The mark goes
  /// where the call begins.
  void overPhone(int speaker, int from) {
    var first = -1;
    for (var i = lines.length - 1; i >= 0 && (lines[i].from ?? from) >= from; i--) {
      final l = lines[i];
      if (l.speaker != speaker || l.phone || l.kind != LineKind.speech) continue;
      lines[i] = l.copyWith(phone: true);
      if (_checking.containsKey(l.id)) _checking[l.id] = lines[i];
      first = i;
    }
    if (first < 0) return;
    revision++;
    const near = kSampleRate * 60;
    bool goesOn(int i) {
      final at = lines[i].from ?? 0;
      for (var k = i - 1; k >= 0 && at - (lines[k].to ?? at) < near; k--) {
        if (lines[k].phone) return true;
      }
      return false;
    }

    // (What is in the file stays there.)
    var written = true;
    for (var i = first + 1; i < lines.length; i++) {
      if (lines[i].kind != LineKind.phone || !goesOn(i)) continue;
      written = _written.remove(lines[i].id);
      lines.removeAt(i--);
    }
    if (goesOn(first) || first > 0 && lines[first - 1].kind == LineKind.phone) return;
    final l = lines[first];
    final mark = CaptionLine(id: _id++, text: phoneMark, at: l.at, kind: LineKind.phone, state: TextState.verified, from: l.from, to: l.from);
    lines.insert(first, mark);
    if (written) _written.add(mark.id);
    _write();
  }

  /// Nothing better comes for the part before [to]: the text stands.
  void release(int to) {
    if (to > _settled) _settled = to;
    if (to > _sure) _sure = to;
    for (final l in [..._checking.values]) {
      if ((l.from ?? 0) < to) keep(l.id);
    }
    _write();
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
    // Word times, when the second ear gave them.
    final heard = line.times;
    final all = [for (final p in parts) ..._collapseLoops(p.text.trim()).split(' ')];
    final times = heard == null || heard.isEmpty ? null : retime(line.text.split(' '), heard, all, end: line.to ?? heard.last);
    var words = 0;
    var before = 0;
    for (final p in parts) {
      final t = _collapseLoops(p.text.trim());
      final from = line.from, to = line.to;
      int? place(int chars) =>
          from == null || to == null || total == 0 ? null : from + (to - from) * chars ~/ total;
      final a = place(before), b = place(before + p.text.length);
      before += p.text.length;
      final own = times?.sublist(words, words += t.split(' ').length);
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
        from: parts.length == 1 ? from : own?.first ?? a,
        to: parts.length == 1 ? to : (times != null && words < times.length ? times[words] : b),
        times: own,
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
    _write();
  }

  /// Removes a music mark before the sung or recited line at [i].
  int _dropMark(int i) {
    if (i < 1 || lines[i - 1].kind != LineKind.music) return i;
    _written.remove(lines.removeAt(i - 1).id);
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
        _remove(i);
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
    _write();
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
      _remove(i);
      return;
    }
    if (i >= 0) {
      lines[i] = done;
      if (done.manner != Manner.talk) _dropMark(i);
    }
    revision++;
    _write();
  }

  void _remove(int i) {
    if (i >= 0) _written.remove(lines.removeAt(i).id);
    revision++;
    _write();
  }

  /// Gives out the lines that are finished, in order.
  void _write() {
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (_written.contains(l.id)) continue;
      if (_checking.containsKey(l.id)) return;
      // It may still change while the second ear listens.
      if (byTime && (l.from ?? 0) >= _sure) return;
      _written.add(l.id);
      onLine?.call(l);
    }
  }

  /// Every line still waiting keeps its text (the session stops).
  void keepAll() {
    byTime = false;
    for (final id in [..._checking.keys]) {
      keep(id);
    }
    _write();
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
      _marker(phoneMark, LineKind.phone, at);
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
    _written.clear();
    _checking.clear();
    _open.clear();
    _join();
    interim = '';
    _recent.clear();
    revision++;
  }

  void _marker(String text, LineKind kind, [int? at]) {
    // One marker per episode: do not stack "♪" lines.
    if (lines.isNotEmpty && lines.last.kind == kind && lines.last.text == text) return;
    if (at != null && at < _settled) return; // the second ear has said what is there
    _push(CaptionLine(id: _id++, text: text, at: _timeOf(at), kind: kind, from: at, to: at));
  }

  void _close() {
    if (open.isEmpty) return;
    final from = _open.map((p) => p.from).nonNulls.firstOrNull;
    final check = refine && (byTime && from != null || _open.every((p) => p.segment != null));
    // Not checked: an unheard mark could never be filled in.
    final text = check ? open : withoutUnheard(open);
    final segments = [for (final p in _open) ?p.segment];
    final to = _open.last.to;
    final times = text == open ? _timesOfOpen() : null;
    _open.clear();
    _join();
    final lang = _openLang, latency = _openLatency;
    _openLang = null;
    _openLatency = null;
    if (text == null) {
      revision++;
      return;
    }
    final line = _shaped(
        CaptionLine(
          id: _id++,
          text: text,
          at: _timeOf(from, _openStarted),
          lang: lang,
          latency: latency,
          phone: _openPhone,
          kind: LineKind.speech,
          state: check ? TextState.checking : TextState.live,
          segments: List.unmodifiable(segments),
          from: from,
          to: to,
          times: times,
        ),
        lines.length,
        last: !check);
    if (line == null) {
      revision++;
      return;
    }
    if (line.manner != Manner.talk) _dropMark(lines.length);
    if (check) _checking[line.id] = line;
    _push(line);
    if (check) onClosed?.call(line);
  }

  void _push(CaptionLine line) {
    // The words before a song can be written after the song was heard.
    var i = lines.length;
    final from = line.from;
    if (from != null && line.kind == LineKind.speech) {
      while (i > 0 && lines[i - 1].kind != LineKind.speech && (lines[i - 1].from ?? 0) > from) {
        i--;
      }
    }
    _insert(i, line);
  }

  void _insert(int i, CaptionLine line) {
    // The clock never runs backwards on the page.
    if (i > 0 && lines[i - 1].at.isAfter(line.at)) line = line.copyWith(at: lines[i - 1].at);
    for (var k = i; k < lines.length && lines[k].at.isBefore(line.at); k++) {
      lines[k] = lines[k].copyWith(at: line.at);
    }
    lines.insert(i, line);
    _write(); // (a late one goes where the file ends)
    var spare = 0;
    while (lines.length - spare > maxLines && _written.remove(lines[spare].id)) {
      spare++;
    }
    lines.removeRange(0, spare);
    revision++;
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

/// A finished piece of the first ear.
class _Piece {
  _Piece(this.text, {this.segment, this.from, this.to, this.times, this.joined = false});
  String text;
  final int? segment;
  final int? from;
  final int? to;
  final List<int>? times;

  /// Its first letters belong to the last word of the piece before.
  final bool joined;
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

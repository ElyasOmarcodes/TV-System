import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../dsp/flac.dart';
import '../offload.dart';
import '../recent_audio.dart';
import '../text_fix.dart';
import '../types.dart';
import 'model_router.dart';

/// A word with its place on the session's audio clock.
class HeardWord {
  const HeardWord(this.text, this.from, this.to);

  final String text;
  final int from;
  final int to;

  int get mid => (from + to) ~/ 2;
}

/// What one voice says in one go.
class HeardPart {
  const HeardPart(this.voice, this.words);

  /// The recognizer's name for the voice, good for one answer only.
  final String voice;
  final List<HeardWord> words;

  String get text => words.map((w) => w.text).join(' ');
}

/// The answer to one request.
class EarAnswer {
  const EarAnswer(this.parts);

  final List<HeardPart> parts;

  Iterable<HeardWord> get words => parts.expand((p) => p.words);

  /// Reads a response to sound that begins at sample [at]. Null when it is
  /// not one; without parts when nothing was understood.
  static EarAnswer? parse(String body, {required int at}) {
    try {
      final c = ((jsonDecode(body) as Map)['candidates'] as List).first as Map;
      final parts = ((c['content'] as Map?)?['parts'] as List?) ?? const [];
      int place(Object? s, int or) {
        final v = s is String ? double.tryParse(s.replaceAll('s', '')) : null;
        return v == null ? or : at + (v * kSampleRate).round();
      }

      return EarAnswer([
        for (final p in parts.whereType<Map<dynamic, dynamic>>())
          if (p['audioTranscription'] case final Map<dynamic, dynamic> t)
            if (t['words'] case final List<dynamic> words when words.isNotEmpty)
              HeardPart('${t['speakerLabel'] ?? 'spk:0'}', [
                for (final w in words.whereType<Map<dynamic, dynamic>>())
                  if ('${w['word'] ?? ''}'.trim() case final word when word.isNotEmpty)
                    // (A start of nought is left out of the answer.)
                    () {
                      // Some run on into the pause after them.
                      final from = place(w['startOffset'], at);
                      return HeardWord(word, from, place(w['endOffset'], from).clamp(from, from + word.length * kSampleRate ~/ 4 + kSampleRate ~/ 2));
                    }(),
              ]),
      ]);
    } catch (_) {
      return null;
    }
  }
}

/// What the second ear heard between two places.
class Hearing {
  const Hearing({required this.from, required this.to, required this.parts, int? sure, this.doubt, this.before = const [], this.start = 0, this.model})
      : sure = sure ?? to;

  final int from;
  final int to;
  final List<HeardPart> parts;

  /// The end of the last whole sentence. What comes after it is heard once
  /// more, with the rest of its sentence.
  final int sure;

  /// Where, shortly before [sure], somebody goes on talking and next to
  /// nothing was understood. The next passage may have the words.
  final int? doubt;

  /// The words of the sound sent along before [from], which another passage
  /// has written already: they tell which voice is which.
  final List<HeardPart> before;

  /// Where the sound sent began.
  final int start;
  final String? model;
}

/// Hears the programme a second time, in passages of half a minute.
///
/// The first ear (Gemini Live) writes at once, but knows nothing of what
/// comes after a word, loses its thread when the line breaks, and cannot
/// tell voices apart. This one gets continuous sound with 15 s before and
/// 2 s after it. Measured on Afghan radio in December 2026, as the
/// difference from a hearing of the whole programme: national radio 4 %
/// (15 s alone: 11 %), a Quran school 12 % (15 s alone: 35 %). It gives
/// each word its place in the sound and tells the voices apart.
///
/// It works along the sound and not along the first ear's lines: whatever
/// the first ear missed is written all the same.
class SecondEar {
  SecondEar({
    required this.router,
    required this.recent,
    required this.onHeard,
    required this.onMissed,
    this.first,
    this.languageCodes = const [],
    this.afghan = true,
    this.latinOk = true,
    this.watched = true,
    this.transcribeMusic = true,
    http.Client? client,
    DateTime Function()? clock,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _now = clock ?? DateTime.now;

  final ModelRouter router;
  final RecentAudio recent;
  final void Function(Hearing) onHeard;

  /// Nothing will come for this part: the first ear's text stands.
  final void Function(int from, int to) onMissed;

  /// The first ear's text between two places, line by line.
  final List<({String text, int from, int to})> Function(int from, int to)? first;

  final List<String> languageCodes;
  final bool afghan;
  final bool latinOk;
  final bool transcribeMusic;

  /// Somebody listens: the text should be there before the sound.
  bool watched;

  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _now;

  /// Everything before is written, or being heard.
  int? _next;
  DateTime? _began;
  bool _busy = false;
  bool _stopped = false;
  int _tries = 0;
  DateTime? _retryAt;
  final _took = <int>[]; // milliseconds from question to answer

  int requests = 0;
  int answers = 0;
  int empty = 0;

  /// The model that writes, for the settings page and the log.
  String? model;
  void Function(String)? log;

  static const _s = kSampleRate;

  /// Sound sent along before a passage, and after it.
  static const before = 15 * _s;
  static const after = 2 * _s;

  /// How far behind the newest sound a player should be, in seconds, so
  /// that every word is heard twice before the listener hears it: the
  /// passage, what comes after it, and the time of the answer.
  static const lead = 34.0;

  int? get reached => _next;
  bool get busy => _busy;

  /// A free key gives 300 requests a day.
  static const freeADay = 300;

  /// True while it can answer: not when the day's requests are used up, or
  /// the key has no such model.
  bool get able =>
      !_stopped &&
      router.models(ModelUse.ear).isNotEmpty &&
      router.untilReady(ModelUse.ear) < const Duration(minutes: 3) &&
      (watched || !_scarce(freeADay ~/ 2));

  /// More than [n] of the requests of a free key are gone. (More than a
  /// free key can give: this one is not a free one.)
  bool _scarce(int n) {
    final used = router.usedToday(ModelUse.ear);
    return used >= n && used <= freeADay + 5;
  }

  /// How much one passage carries, in seconds. It grows as the day's
  /// requests run down; the last half is kept for the channel that is heard
  /// ([able]).
  int get span => !watched ? 110 : (_scarce(220) ? 100 : (_scarce(130) ? 50 : 26));

  /// The time an answer takes, in samples.
  int get _answer {
    if (_took.isEmpty) return 5 * _s ~/ 2;
    final s = [..._took]..sort();
    return (s[(s.length - 1) * 3 ~/ 4] + 400) * _s ~/ 1000;
  }

  /// Call a few times a second. [heard]: the sample the listener hears now.
  /// [more]: sound that is there already is still being read.
  void tick({int? heard, bool more = false}) {
    if (_stopped || _busy || recent.last == null) return;
    final now = _now();
    _began ??= now;
    final end = recent.end;
    var from = _next ??= recent.start;
    if (from < recent.start) {
      // Older than what is kept (no network for minutes).
      onMissed(from, recent.start);
      from = _next = recent.start;
    }
    if (!able) {
      if (end - from > _s) {
        onMissed(from, end);
        _next = end;
      }
      return;
    }
    if (_retryAt != null && now.isBefore(_retryAt!)) return;
    if (end - from < 3 * _s) return;
    final blocks = recent.between(from, end);
    // Nobody speaks or sings: nothing to ask.
    final voice = blocks.indexWhere(_hasWords);
    if (voice < 0) {
      if (end - from > 8 * _s) _next = end - 2 * _s;
      return;
    }
    if (voice > 25) {
      _next = from = blocks[voice - 5].startSample;
      blocks.removeRange(0, voice - 5);
    }
    final length = end - from;
    final most = span * _s;
    var least = most;
    if (watched && heard != null && !more) {
      // The words are about to be heard: what is there must do, if it is
      // enough to be worth a request.
      final enough = answers == 0 ? 10 * _s : most * 65 ~/ 100;
      if (heard + _answer >= from && length >= enough + after) least = length - after;
    }
    // The talk is over, a song or silence goes on.
    final quiet = blocks.length - 1 - blocks.lastIndexWhere(_hasWords);
    final over = quiet >= 30 && length >= 12 * _s;
    if (length < least + after && !over) return;
    // A long wait (no network) is caught up in one go.
    final cut = over
        ? blocks[blocks.length - quiet + 9].startSample
        : cutPlace(blocks, math.min(least, length - after), math.min(length - after, math.max(most, 100 * _s)), lines: _ends(from, end));
    unawaited(_hear(from, cut));
  }

  bool _hasWords(AudioBlock b) => b.info.isVoiced && (transcribeMusic || b.scene.hasSpeech);

  Set<int> _ends(int from, int end) => {for (final l in first?.call(from, end) ?? const <({String text, int from, int to})>[]) l.to};

  /// Where a passage of [least] to [most] samples ends best: in a pause, a
  /// long one before a short one, late before early, and where the first
  /// ear ended a line. (The last third of the way is searched.)
  static int cutPlace(List<AudioBlock> blocks, int least, int most, {Set<int> lines = const {}}) {
    final begin = blocks.first.startSample;
    final int lo = begin + least * 2 ~/ 3, hi = begin + math.min(most, blocks.last.endSample - begin);
    var best = -1.0;
    int? at;
    var i = 0;
    while (i < blocks.length) {
      if (blocks[i].info.isVoiced) {
        i++;
        continue;
      }
      var j = i;
      while (j < blocks.length && !blocks[j].info.isVoiced) {
        j++;
      }
      final a = blocks[i].startSample, b = blocks[j - 1].endSample;
      final mid = blocks[i + math.min((j - i) ~/ 2, 5)].startSample;
      if (j - i >= 2 && mid >= lo && mid <= hi) {
        final int? line = lines.where((l) => l > a && l <= b).firstOrNull;
        final score = math.min(j - i, 10) / 10 + (mid - lo) / math.max(1, hi - lo) * 0.6 + (line == null ? 0 : 0.35);
        if (score > best) {
          best = score;
          at = line ?? mid;
        }
      }
      i = j;
    }
    if (at != null) return at;
    // Nobody takes a breath: the softest moment of the last four seconds.
    AudioBlock? soft;
    for (final b in blocks) {
      if (b.startSample > hi - 4 * _s && b.startSample <= hi && (soft == null || b.info.db < soft.info.db)) soft = b;
    }
    return soft?.startSample ?? hi;
  }

  Future<void> _hear(int from, int to) async {
    _busy = true;
    try {
      final (answer, start) = await _ask(math.max(recent.start, from - before), math.min(recent.end, to + after));
      if (_stopped || answer == null) return; // (tries again, or gave up)
      final all = await _mended(answer.parts, math.max(start, math.min(_doubtful ?? from, from)), to);
      if (_stopped) return;
      _tries = 0;
      answers++;
      var (known, fresh) = split(all, from, _tail);
      var begin = from;
      if (missedFrom(_tail, known, from) case final at?) {
        // The passage before understood little of what this one has words
        // for: they are written now.
        log?.call('second ear: ${((from - at) / _s).toStringAsFixed(0)} s before are understood now');
        begin = math.max(at, start);
        _tail = [for (final w in _tail) if (w.mid < at) w];
        (known, fresh) = split(all, begin, _tail);
      }
      final parts = await _sameTongue(clip(fresh, begin, to), begin, to);
      if (_stopped) return;
      final sure = sentenceEnd(parts, from, to);
      _next = sure;
      _tail = [
        for (final w in [..._tail, for (final p in parts) ...p.words])
          if (w.from < sure && w.to > sure - before) w,
      ];
      _doubtful = _doubt(parts, begin, sure);
      onHeard(Hearing(from: begin, to: to, sure: sure, doubt: _doubtful, start: start, before: known, parts: parts, model: model));
    } finally {
      _busy = false;
    }
  }

  /// The last words written before the place where the next passage begins.
  var _tail = const <HeardWord>[];

  /// The [Hearing.doubt] of the passage before.
  int? _doubtful;

  /// Second questions in a row that brought nothing new.
  int _vain = 0;

  /// [parts] with the words of the longest stretch between [from] and [to]
  /// that they miss, if another question has them.
  ///
  /// With a caller on a bad line this model now and then stops early, or
  /// writes only the «بله، بله» of the studio. It does so with one cut of
  /// the sound and not with the next: 3 words for half a minute, and 50 when
  /// the question began ten seconds later. (The same cut always gives the
  /// same answer.) So the hole is asked for with other edges: with a little
  /// around it, and then from inside it, after the worst part, in the
  /// language spoken there. The fuller answer counts.
  Future<List<HeardPart>> _mended(List<HeardPart> parts, int from, int to) async {
    final gap = _hole(parts, from, to);
    // (A station where it never helps does not get its requests twice.)
    if (gap == null || _scarce(220) || _vain >= 3 && answers % 8 != 0) return parts;
    final (a, b) = gap;
    // The next passage hears it again, and has more of what follows.
    if (b - a <= before && recent.end - b < 8 * _s) return parts;
    empty++;
    final words = [for (final p in parts) ...p.words];
    final later = words.where((w) => w.mid >= b).toList();
    final earlier = [
      for (final w in _tail) if (words.isEmpty || w.to <= words.first.from) w,
      for (final w in words) if (w.mid < a) w,
    ];
    final tongue = tongueOf([...earlier.reversed.take(60), ...later.take(60)].map((w) => w.text).join(' '));
    final alone = [for (final c in languageCodes) if (tongue != null && c.startsWith(tongue)) c];
    final inside = recent.between(a, b);
    int missing(List<HeardPart> x) {
      final heard = _heardIn(inside, x);
      return Iterable<int>.generate(inside.length).where((i) => _isTalk(inside[i]) && !heard[i]).length;
    }

    var best = parts;
    final talk = missing(const []);
    var least = missing(parts) - 15;
    for (final (start, end, codes) in [
      (math.max(recent.start, a - 5 * _s), math.min(recent.end, b + 3 * _s), languageCodes),
      (cutPlace(inside, (b - a) * 9 ~/ 20, (b - a) ~/ 2), math.min(recent.end, b + 16 * _s), alone.isEmpty ? languageCodes : alone),
    ]) {
      log?.call('second ear: ${(talk / 10).toStringAsFixed(0)} s of talk not understood, asked again');
      final (again, at) = await _ask(start, end, codes: codes);
      if (again == null || _stopped) break;
      final lo = math.max(a, at);
      final fresh = at < a ? split(again.parts, a, earlier).$2 : again.parts;
      final now = [
        ...clip(parts, 0, lo),
        // (The voices of another answer have their own names.)
        for (final p in _first(fresh, meets([for (final p in fresh) ...p.words], later, b))) HeardPart('$at ${p.voice}', p.words),
        ...clip(parts, b, 1 << 52),
      ];
      final left = missing(now);
      if (left >= least) continue;
      best = now;
      least = left;
      if (left * 10 < talk * 4) break;
    }
    _vain = identical(best, parts) ? _vain + 1 : 0;
    return best;
  }

  /// The first [n] words of [parts].
  static List<HeardPart> _first(List<HeardPart> parts, int n) {
    final out = <HeardPart>[];
    for (final p in parts) {
      if (n <= 0) break;
      out.add(HeardPart(p.voice, p.words.take(n).toList()));
      n -= p.words.length;
    }
    return out;
  }

  /// The longest stretch in which somebody goes on talking and [parts] have
  /// next to no words (a stray one here and there does not count). Null
  /// when there is none of six seconds.
  (int, int)? _hole(List<HeardPart> parts, int from, int to) {
    final blocks = recent.between(from, to);
    final heard = _heardIn(blocks, parts);
    var most = 59, sum = 0, first = 0;
    (int, int)? hole;
    for (final (i, b) in blocks.indexed) {
      sum += heard[i] ? -2 : (_isTalk(b) ? 1 : 0);
      if (sum <= 0) {
        sum = 0;
        first = i + 1;
      } else if (sum > most) {
        most = sum;
        hole = (blocks[first].startSample, b.endSample);
      }
    }
    return hole;
  }

  /// Where the passage before (its last words are [tail]) began to miss what
  /// this one has words for ([known], before [from]). Null when it did not.
  ///
  /// The model now and then stops writing in the middle of a hard voice: of
  /// one caller it gave three words for half a minute, and all of them when
  /// the same half minute came at the beginning of the next question.
  static int? missedFrom(List<HeardWord> tail, List<HeardPart> known, int from) {
    final words = [for (final p in known) ...p.words];
    if (words.length < 6) return null;
    final begin = words.first.from - _s;
    for (final at in [begin, for (final w in tail) if (w.to > begin) w.to]) {
      final now = words.where((w) => w.mid >= at).length, then = tail.where((w) => w.mid >= at).length;
      if (now < 6) return null;
      if (then * 3 <= now) return at;
    }
    return null;
  }

  /// The words of an answer that stand already ([tail] is their end), and
  /// the new ones, which begin at [from].
  ///
  /// Two answers place a word up to a second or two apart. So the last
  /// words written are looked for in the new answer, and it goes on after
  /// them: nothing is written twice, and nothing is lost between.
  static (List<HeardPart>, List<HeardPart>) split(List<HeardPart> parts, int from, List<HeardWord> tail) {
    final words = [for (final p in parts) ...p.words];
    final cut = joint(words, tail, from);
    final known = <HeardPart>[], fresh = <HeardPart>[];
    var i = 0;
    for (final p in parts) {
      final n = (cut - i).clamp(0, p.words.length);
      if (n > 0) known.add(HeardPart(p.voice, p.words.sublist(0, n)));
      if (n < p.words.length) {
        fresh.add(HeardPart(p.voice, [
          for (final w in p.words.skip(n)) w.from >= from ? w : HeardWord(w.text, from, math.max(w.to, from + _s ~/ 20)),
        ]));
      }
      i += p.words.length;
    }
    return (known, fresh);
  }

  /// Which of [words] is the first after those of [tail].
  static int joint(List<HeardWord> words, List<HeardWord> tail, int from) {
    var byTime = words.indexWhere((w) => w.mid >= from);
    if (byTime < 0) byTime = words.length;
    final last = _ending([for (final w in tail) w.text]);
    if (last.length < 6 || tail.last.to < from - 3 * _s) return byTime;
    var best = 0.62;
    var at = byTime;
    for (var i = 1; i <= words.length; i++) {
      final off = (words[i - 1].to - tail.last.to).abs() / _s;
      if (off > 4) continue;
      final here = _ending([for (final w in words.sublist(math.max(0, i - 14), i)) w.text]);
      final n = math.min(last.length, here.length);
      if (n < 6) continue;
      final like = 1 - _distance(last.substring(last.length - n), here.substring(here.length - n)) / n;
      if (like - 0.05 * off > best) {
        best = like - 0.05 * off;
        at = i;
      }
    }
    return at;
  }

  /// Which of [words] is the first of [next], the words that stand already
  /// from [to] on. (The counterpart of [joint].)
  static int meets(List<HeardWord> words, List<HeardWord> next, int to) {
    var byTime = words.indexWhere((w) => w.mid >= to);
    if (byTime < 0) byTime = words.length;
    final first = _beginning([for (final w in next.take(14)) w.text]);
    if (first.length < 6) return byTime;
    var best = 0.62;
    var at = byTime;
    for (var i = 0; i < words.length; i++) {
      final off = (words[i].from - next.first.from).abs() / _s;
      if (off > 4) continue;
      final here = _beginning([for (final w in words.skip(i).take(14)) w.text]);
      final n = math.min(first.length, here.length);
      if (n < 6) continue;
      final like = 1 - _distance(first.substring(0, n), here.substring(0, n)) / n;
      if (like - 0.05 * off > best) {
        best = like - 0.05 * off;
        at = i;
      }
    }
    return at;
  }

  /// The last letters of [words], without spaces: two answers may join
  /// words differently.
  static String _ending(List<String> words) {
    final all = words.map(foldWord).join();
    return all.length <= 26 ? all : all.substring(all.length - 26);
  }

  static String _beginning(List<String> words) {
    final all = words.map(foldWord).join();
    return all.length <= 26 ? all : all.substring(0, 26);
  }

  static int _distance(String a, String b) {
    var row = [for (var j = 0; j <= b.length; j++) j];
    for (var i = 1; i <= a.length; i++) {
      final next = List.filled(b.length + 1, i);
      for (var j = 1; j <= b.length; j++) {
        next[j] = math.min(math.min(next[j - 1], row[j]) + 1, row[j - 1] + (a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1));
      }
      row = next;
    }
    return row.last;
  }

  /// Where the last whole sentence of a passage ends: the next passage
  /// begins there, so that no sentence is cut in two and the last words,
  /// which had little sound after them, are heard again with all of it.
  static int sentenceEnd(List<HeardPart> parts, int from, int to) {
    final words = [for (final p in parts) for (final w in p.words) (w, p.voice)];
    if (words.isEmpty) return to;
    final least = from + (to - from) * 6 ~/ 10;
    int? comma, breath;
    var longest = _s ~/ 4;
    for (var i = words.length - 1; i >= 0; i--) {
      final (w, voice) = words[i];
      final next = i + 1 < words.length ? words[i + 1] : null;
      final end = w.to;
      // The words are over long before the passage is.
      if (next == null && to - end > _s) return to;
      final at = next == null ? to : math.max(end, next.$1.from - _s ~/ 5);
      if (at < least) break;
      final last = w.text[w.text.length - 1];
      if ('.!?؟۔'.contains(last) || next != null && (next.$2 != voice || next.$1.from - end > _s * 8 ~/ 10)) return at;
      if (next == null) continue;
      if (comma == null && '،,؛;:'.contains(last)) comma = at;
      if (next.$1.from - end > longest) {
        longest = next.$1.from - end;
        breath = at;
      }
    }
    return comma ?? (to - words.last.$1.to < _s ~/ 2 ? breath : null) ?? to;
  }

  static bool _isTalk(AudioBlock b) => b.info.isVoiced && b.scene != AudioScene.music;

  /// Which [blocks] with a voice in them [parts] have words for.
  static List<bool> _heardIn(List<AudioBlock> blocks, List<HeardPart> parts) {
    final words = [for (final p in parts) ...p.words]..sort((a, b) => a.from.compareTo(b.from));
    var i = 0;
    return [
      for (final b in blocks)
        () {
          while (i < words.length - 1 && words[i].to + _s ~/ 3 < b.startSample) {
            i++;
          }
          return words.isNotEmpty && b.info.isVoiced && b.endSample > words[i].from - _s ~/ 3 && b.startSample < words[i].to + _s ~/ 3;
        }(),
    ];
  }

  /// See [Hearing.doubt].
  int? _doubt(List<HeardPart> parts, int from, int sure) {
    final blocks = recent.between(math.max(from, sure - before + _s), sure);
    final heard = _heardIn(blocks, parts);
    // (From the end back, as far as the voice has too few words.)
    int? at;
    var talk = 0, known = 0;
    for (var i = blocks.length - 1; i >= 0; i--) {
      if (_isTalk(blocks[i])) talk++;
      if (heard[i]) known++;
      if (talk >= 40 && !heard[i] && known * 100 < talk * 35) at = blocks[i].startSample;
    }
    return at;
  }

  /// The words whose middle lies between [from] and [to].
  static List<HeardPart> clip(List<HeardPart> parts, int from, int to) => [
        for (final p in parts)
          if ([for (final w in p.words) if (w.mid >= from && w.mid < to) w] case final words when words.isNotEmpty) HeardPart(p.voice, words),
      ];

  /// One question. Null when there is no answer (yet).
  Future<(EarAnswer?, int)> _ask(int from, int to, {List<String>? codes}) async {
    final m = router.pick(ModelUse.ear);
    if (m == null) {
      final wait = router.untilReady(ModelUse.ear);
      _retryAt = _now().add(wait < const Duration(seconds: 1) ? const Duration(seconds: 1) : wait);
      return (null, from);
    }
    final blocks = recent.between(from, to);
    final start = blocks.isEmpty ? from : blocks.first.startSample;
    final pcm = recent.slice(from, to);
    requests++;
    final began = _now();
    try {
      final body = await _pack(pcm, codes ?? languageCodes);
      final res = await _client
          .post(
            Uri.https('generativelanguage.googleapis.com', '/v1beta/models/${m.name}:generateContent'),
            headers: {'content-type': 'application/json', 'x-goog-api-key': router.apiKey},
            body: body,
          )
          .timeout(Duration(seconds: 20 + pcm.length ~/ _s ~/ 2));
      if (_stopped) return (null, start);
      if (res.statusCode != 200) {
        log?.call('second ear: ${res.statusCode} ${res.body.length > 160 ? res.body.substring(0, 160) : res.body}');
        final f = ModelFailure.fromHttp(res.statusCode, res.body) ?? const ModelFailure(RestReason.failing);
        router.failed(m.name, f);
        _again(f.reason == RestReason.perMinute ? 0 : 2);
        return (null, start);
      }
      final a = EarAnswer.parse(res.body, at: start);
      if (a == null) {
        router.failed(m.name, const ModelFailure(RestReason.failing));
        _again(1);
        return (null, start);
      }
      final took = _now().difference(began);
      router.succeeded(m.name, took);
      model = m.name;
      _took.add(took.inMilliseconds);
      if (_took.length > 9) _took.removeAt(0);
      log?.call('second ear: ${(pcm.length / _s).toStringAsFixed(0)} s in ${took.inMilliseconds} ms, ${a.words.length} words');
      return (_tidy(a), start);
    } on TimeoutException {
      router.failed(m.name, const ModelFailure(RestReason.overloaded));
      _again(2);
    } catch (e) {
      log?.call('second ear: $e');
      _again(3); // no network
    }
    return (null, start);
  }

  static Future<String> _pack(Int16List pcm, List<String> codes) => Offload.run(() => jsonEncode({
        'contents': [
          {
            'parts': [
              {
                'inlineData': {'mimeType': 'audio/flac', 'data': base64Encode(flacBytes(pcm, keep: 48))},
              },
            ],
          },
        ],
        'generationConfig': {
          'audioTranscriptionConfig': {
            if (codes.isNotEmpty) 'languageCodes': codes,
            'diarization': true,
            'wordTimestamp': true,
          },
        },
      }));

  void _again(int seconds) {
    _tries++;
    _retryAt = _now().add(Duration(seconds: math.max(1, seconds * math.min(_tries, 5))));
  }

  EarAnswer _tidy(EarAnswer a) => EarAnswer([
        for (final p in a.parts)
          if ([
            for (final w in p.words)
              if (afghan ? fixAfghanScript(w.text) : w.text case final t when t.isNotEmpty) HeardWord(t, w.from, w.to),
          ] case final words when words.isNotEmpty && !looksLikeJunk(words.map((w) => w.text).join(' '), latinOk: latinOk))
            HeardPart(p.voice, words),
      ]);

  /// In a passage that goes from one language to the other, this model now
  /// and then writes the second one translated into the first. The first
  /// ear, who hears a sentence at a time, does not: where the two differ in
  /// language, that part is asked for alone (alone it is always right).
  ///
  /// The first ear may be the one who is wrong: with a voice that is hard
  /// to understand it goes on in the language it had before, and invents.
  /// So its language counts only when the answer to the second question is
  /// in it, too.
  Future<List<HeardPart>> _sameTongue(List<HeardPart> parts, int from, int to) async {
    if (!afghan) return parts;
    final said = first?.call(from, to) ?? const [];
    int? a, b;
    String? tongue;
    var words = 0;
    for (final l in said) {
      final one = tongueOf(l.text);
      final other = tongueOf(clip(parts, l.from, l.to).map((p) => p.text).join(' '));
      if (one == null || other == null || one == other) {
        if (a != null && b != null && l.from - b > 6 * _s) break;
        continue;
      }
      a ??= l.from;
      b = l.to;
      tongue ??= one;
      words += wordsOf(l.text).length;
    }
    if (a == null || b == null || words < 6) return parts;
    a = math.max(a, from);
    b = math.min(b, to);
    if (b - a < 2 * _s) return parts;
    log?.call('second ear: another language than the first ear, asked alone');
    final (alone, _) = await _ask(a, b);
    final here = clip(parts, a, b).fold(0, (n, p) => n + p.words.length);
    if (alone == null || alone.words.length * 10 < here * 6 || tongueOf(alone.words.map((w) => w.text).join(' ')) != tongue) {
      log?.call('second ear: the first ear was wrong');
      return parts;
    }
    // The voices of the second question have their own names.
    final asked = [for (final p in clip(alone.parts, a, b)) HeardPart('alone ${p.voice}', p.words)];
    return [...clip(parts, from, a), ...asked, ...clip(parts, b, to)];
  }

  void stop() {
    _stopped = true;
    if (_ownsClient) _client.close();
  }
}

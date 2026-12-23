import 'dart:math' as math;
import 'dart:typed_data';

import 'arabic.dart';
import 'dsp/voices.dart';
import 'engines/second_ear.dart';
import 'quran.dart';
import 'recent_audio.dart';
import 'text_fix.dart';
import 'types.dart';
import 'word_times.dart';

/// Writes what the second ear heard as caption lines.
///
/// Everything is decided over whole turns of speech, with their sound: who
/// speaks ([VoiceBook]), whether the voice comes over a telephone
/// ([ToneEdge]), what is sung and what is recited. One moment of music or a
/// dull syllable changes nothing.
class Scribe {
  Scribe(this.recent, {this.spell, this.quran});

  final RecentAudio recent;

  /// Pashto written right; `tongue` is the language of the turn, where it
  /// is clear.
  final String Function(String text, {String? tongue})? spell;
  final Quran? Function()? quran;

  final book = VoiceBook();

  /// Who spoke when, in the last passages.
  final _said = <(int, int, int)>[];

  /// The numbers the reader sees, in the order the voices came.
  final _numbers = <int, int>{};

  // How the passage before ended: where somebody sang, called, recited
  // last, …
  int _sungTo = -1 << 30;
  int _phoneTo = -1 << 30;
  int _verseEnd = -1;
  int _verseTo = -1 << 30;
  bool _marked = false;
  final _refrains = <(int, List<String>)>[];

  /// The last words of the second ear.
  var _lately = const <HeardWord>[];

  /// Voices known to call in: when they spoke last.
  final _callers = <int, int>{};
  final _found = <int>{};
  int _studioTo = -1 << 30;

  /// What each voice talked last: 'ps' or 'fa'.
  final _talks = <int, String>{};

  /// Speakers that the last passage found to be another one (first).
  final joined = <(int, int)>[];

  /// The speakers that the last passage found to be on the telephone. What
  /// they said before that came over the line as well.
  Iterable<int> get callers => _found.map((n) => _numbers[n]).nonNulls;

  static const _s = kSampleRate;

  /// The lines for [h]. [first]: what stands there now, from the first ear
  /// (or, after the last sentence, from the hearing before); it fills what
  /// was not understood this time.
  List<CaptionLine> write(Hearing h, List<CaptionLine> first) {
    // What was heard after the last whole sentence is heard again now.
    _said.removeWhere((s) => s.$1 >= h.from);
    _refrains.removeWhere((r) => r.$1 >= h.from);
    _lately = [for (final w in _lately) if (w.from < h.from) w];
    final runs = _runsOf(h.parts);
    for (final r in runs) {
      _measure(r);
    }
    _findSung(runs, h.sure);
    _quran(runs, h.sure);
    _voices(h, runs);
    _phones(runs, h.sure);
    _tongues(runs, h.sure);
    final made = <CaptionLine>[
      for (final r in runs) ..._linesOf(r, h),
      ..._holes(h, runs, first),
    ]..sort((a, b) => a.from!.compareTo(b.from!));
    _lately = [
      for (final w in [..._lately, for (final r in runs) ...r.words]) if (w.from < h.sure) w,
    ];
    if (_lately.length > 60) _lately = _lately.sublist(_lately.length - 60);
    return _marks(h, made);
  }

  // ---- turns ----

  static List<_Run> _runsOf(List<HeardPart> parts) {
    final out = <_Run>[];
    for (final p in parts) {
      final words = _unloop(p.words);
      var at = 0;
      for (var i = 1; i <= words.length; i++) {
        if (i < words.length && words[i].from - words[i - 1].to < 2 * _s) continue;
        // (A lone word of a tenth of a second is no word anybody said.)
        if (i - at > 1 || words[at].to - words[at].from > _s * 15 ~/ 100) out.add(_Run(p.voice, words.sublist(at, i)));
        at = i;
      }
    }
    return out..sort((a, b) => a.from.compareTo(b.from));
  }

  /// The same few words eight times in a second or two: the recognizer has
  /// lost its way. (A refrain takes its time.)
  static List<HeardWord> _unloop(List<HeardWord> words) {
    if (words.length < 6) return words;
    final keys = [for (final w in words) foldWord(w.text)];
    final out = <HeardWord>[];
    var i = 0;
    while (i < words.length) {
      var jump = 0;
      for (var n = 1; n <= 5 && jump == 0; n++) {
        var reps = 1;
        while (i + n * (reps + 1) <= words.length &&
            Iterable<int>.generate(n).every((k) => keys[i + k] == keys[i + n * reps + k])) {
          reps++;
        }
        if (reps < 4) continue;
        final letters = Iterable<int>.generate(n).fold(0, (s, k) => s + keys[i + k].length);
        final time = (words[i + n * reps - 1].to - words[i].from) / _s;
        if (time < reps * letters * 0.055 || reps >= 7) {
          out.addAll(words.getRange(i, i + n));
          jump = n * reps;
        }
      }
      if (jump == 0) {
        out.add(words[i]);
        jump = 1;
      }
      i += jump;
    }
    return out;
  }

  void _measure(_Run r) {
    var letters = 0, time = 0;
    for (final w in r.words) {
      letters += w.text.length;
      time += math.min(w.to - w.from, 2 * _s);
    }
    r.pace = letters == 0 ? 0 : time / _s / letters;
    // (After a comma comes a pause: a list that is read out is no song.)
    final inside = [for (final w in r.words) if (!_marksAtEnd.hasMatch(w.text)) w];
    final slow = [for (final w in inside.length < 4 ? r.words : inside) (math.min(w.to - w.from, 2 * _s) / _s / math.max(w.text.length, 1), w.text.length)]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    var half = slow.fold(0, (n, w) => n + w.$2);
    for (final (pace, n) in slow) {
      r.drawn = pace;
      if ((half -= 2 * n) <= 0) break;
    }
    // The net looks back over three seconds.
    const late = _s * 6 ~/ 5;
    var n = 0, music = 0.0;
    for (final b in recent.between(r.from + late, math.max(r.to, r.from + _s) + late)) {
      n++;
      // (It takes a caller without a ground tone for music.)
      if (b.scene != AudioScene.phone) music += b.info.musicScore;
    }
    r.music = n == 0 ? 0 : music / n;
  }

  // ---- sung ----

  /// Sung words are drawn out, and there is a melody; a speaker over music
  /// speaks at the usual pace, but makes pauses. A word lasts until the next
  /// one here, so what counts is how long the word in the middle takes, not
  /// the mean. (Measured on nasheeds of three stations: 0.14–0.29 s for a
  /// letter; a quiz with music, slow questions and long pauses: 0.05–0.11,
  /// while its mean goes up to 0.19.)
  void _findSung(List<_Run> runs, int sure) {
    final short = runs.every((r) => r.few);
    final all = short && runs.isNotEmpty ? _Run('', [for (final r in runs) ...r.words]) : null;
    if (all != null) _measure(all);
    for (final r in runs) {
      // Few words say little: «ښه…» lasts as long as a sung one.
      r.sung = all != null ? !all.few && all.music >= 0.8 && all.drawn >= 0.14 : !r.few && r.music >= 0.6 && r.drawn >= 0.125;
      if (r.sung && r.drawn < 0.2 && _talker(r)) r.sung = false;
      final keys = [for (final w in r.words) foldWord(w.text)];
      if (!r.sung && r.music >= 0.3 && keys.length >= 3) {
        r.sung = r.refrain = _refrains.any((k) => _same(k.$2, keys));
      }
      if (r.sung && keys.length >= 3) _refrains.add((r.from, keys));
    }
    if (_refrains.length > 24) _refrains.removeRange(0, _refrains.length - 24);
    // The voice that sings the rest.
    for (final r in runs) {
      if (r.sung || r.music < 0.3 || r.to - r.from > 8 * _s) continue;
      var sung = 0, all = 0;
      for (final o in runs) {
        if (o.voice != r.voice) continue;
        all += o.to - o.from;
        if (o.sung) sung += o.to - o.from;
      }
      r.sung = sung * 10 > all * 6;
    }
    bool near(int i, int j) => (runs[j].from - runs[i].to).abs() < 7 * _s;
    for (var i = 0; i < runs.length; i++) {
      final r = runs[i];
      final before = i > 0 ? runs[i - 1].sung && near(i - 1, i) : r.from - _sungTo < 7 * _s;
      final next = i + 1 < runs.length ? (near(i, i + 1) ? runs[i + 1].sung : null) : null;
      if (!r.sung && before && (next ?? r.music >= 0.6) && r.music >= 0.45 && r.drawn >= 0.112 && !_talker(r)) {
        r.sung = true;
      } else if (r.sung && !r.refrain && !before && next != true && (r.to - r.from < 5 * _s || r.words.length < 5) && (i > 0 || runs.length > 1)) {
        r.sung = false; // a jingle's few words, or one drawn-out sentence
      }
    }
    for (final r in runs) {
      if (r.sung && r.from < sure) _sungTo = r.to;
    }
  }

  /// Whoever talks here does not sing: a presenter who reads out a list,
  /// slowly and over music, is known by the voice. (Nasheeds were 3 and more
  /// from every presenter of their station, presenters below 1.2 from
  /// themselves.)
  bool _talker(_Run r) {
    final sound = BytesBuilder(copy: false);
    _soundOf(r.words, sound);
    final print = VoicePrint.of(sound.takeBytes());
    return print.seconds >= 1.5 && book.fromTalkers(print) < 1.5;
  }

  static bool _same(List<String> a, List<String> b) {
    if ((a.length - b.length).abs() > math.max(a.length, b.length) ~/ 3) return false;
    final have = {...a};
    return b.where(have.contains).length * 4 >= b.length * 3;
  }

  // ---- the Quran ----

  void _quran(List<_Run> runs, int sure) {
    final q = quran?.call();
    if (q == null) return;
    var (end, to) = (_verseEnd, _verseTo);
    for (final r in runs) {
      final after = end >= 0 && r.from - to < 25 * _s ? end : null;
      final t = q.write(r.words.map((w) => w.text).join(' '), after: after, around: end < 0 ? null : end);
      final was = [for (final w in r.words) w.text];
      final now = Arabic.of(q).write(t?.text.split(' ') ?? was);
      if (!identical(now, was)) {
        final times = retime(was, [for (final w in r.words) w.from], now, end: r.to);
        r.words = [
          for (var i = 0; i < now.length; i++) HeardWord(now[i], times[i], i + 1 < now.length ? math.max(times[i], times[i + 1]) : math.max(times[i], r.to)),
        ];
      }
      if (t == null) continue;
      r.verses = t;
      if (t.hits.isEmpty) continue;
      (end, to) = (t.end, r.to);
      if (r.from < sure) {
        _verseEnd = end;
        _verseTo = to;
      }
      // Recited: drawn out, with nothing else said. A verse quoted in a
      // talk stays with its speaker.
      r.recited = t.share >= 0.7 && (r.pace >= 0.14 || r.sung);
      if (r.recited) r.sung = false;
    }
  }

  // ---- voices ----

  void _voices(Hearing h, List<_Run> runs) {
    joined.clear();
    // The voices of another question have names of their own («alone spk:0»).
    String question(_Run r) => r.voice.contains(' ') ? r.voice.split(' ').first : '';
    for (final group in {for (final r in runs) question(r)}) {
      final heard = <String, HeardVoice>{};
      for (final label in {for (final r in runs) if (r.talk && question(r) == group) r.voice}) {
        final sound = BytesBuilder(copy: false);
        final shared = <int, double>{};
        for (final p in h.before) {
          if (p.voice != label) continue;
          for (final w in p.words) {
            for (final s in _said) {
              if (w.mid >= s.$1 && w.mid < s.$2) {
                shared[s.$3] = (shared[s.$3] ?? 0) + (w.to - w.from) / _s;
                break;
              }
            }
          }
          _soundOf(p.words, sound);
        }
        final edge = BytesBuilder(copy: false);
        for (final r in runs) {
          if (r.voice != label || !r.talk) continue;
          _soundOf(r.words, sound);
          _soundOf(r.words, edge);
        }
        heard[label] = HeardVoice(VoicePrint.of(sound.takeBytes()), ToneEdge()..add(edge.takeBytes()), shared: shared);
      }
      if (heard.isEmpty) continue;
      final had = {for (final v in book.voices) v.number};
      final who = book.meet(heard, h.to, known: {for (final r in runs) if (r.from < h.sure) r.voice});
      for (final label in [...who.keys]) {
        final n = who[label];
        if (n == null || had.contains(n) || book.voice(n)!.phone == PhoneSign.none) continue;
        final caller = _sameCall(runs, label, n, {...who.values});
        if (caller == null) continue;
        book.join(n, caller);
        who[label] = caller;
      }
      for (final (n, to) in book.joined) {
        for (var i = 0; i < _said.length; i++) {
          if (_said[i].$3 == n) _said[i] = (_said[i].$1, _said[i].$2, to);
        }
        if (_callers.remove(n) case final t?) _callers[to] = math.max(t, _callers[to] ?? t);
        if ((_numbers[n], _numbers[to]) case (final a?, final b?)) joined.add((a, b));
      }
      for (final r in runs) {
        if (r.talk && who.containsKey(r.voice)) r.speaker = who[r.voice];
      }
    }
    _said.removeWhere((s) => s.$2 < h.to - 60 * _s);
    for (final r in runs) {
      if (!r.talk || r.speaker == null) continue;
      _said.add((r.from, r.to, r.speaker!));
      if (r.from >= h.sure) continue;
      _numbers.putIfAbsent(r.speaker!, () => _numbers.length + 1);
      if (!r.few && r.drawn < 0.11) book.voice(r.speaker!)?.talked += (r.to - r.from) / _s;
    }
  }

  /// The caller that the new voice [n] on the telephone belongs to: one
  /// who spoke a moment ago, when nobody said hello or goodbye since. (A bad
  /// line, or music under it, changes how somebody sounds.)
  int? _sameCall(List<_Run> runs, String label, int n, Set<int?> here) {
    final first = runs.firstWhere((r) => r.talk && r.voice == label);
    int? last;
    for (final e in _callers.entries) {
      if (here.contains(e.key) || first.from - e.value > 60 * _s || book.voice(e.key) == null) continue;
      if (last == null || e.value > _callers[last]!) last = e.key;
    }
    if (last == null || book.voice(n)!.print.to(book.voice(last)!.print) > 3) return null;
    final since = [
      for (final w in [..._lately, for (final r in runs) ...r.words])
        if (w.from >= _callers[last]! && w.from < first.from + 8 * _s) w.text,
    ].join(' ');
    return _hello.hasMatch(since) ? null : last;
  }

  static final _hello = RegExp(r'(^|\s)(سلام|سلامونه|السلام|علیکم|وعلیکم|الو|هلو|هېلو|پامان|پاماني|حافظ|خداحافظ|نگهدار|خدانگهدار|بعدي|بعدی|بل اور\S*|بل دوست|بله اړیکه)(?=[\s،.!؟]|$)');

  void _soundOf(List<HeardWord> words, BytesBuilder out) {
    if (words.isEmpty) return;
    final from = words.first.from, to = words.last.to;
    for (final b in recent.between(from, to)) {
      final s = b.info.sketch;
      if (s != null) out.add(s);
    }
  }

  // ---- telephone ----

  static final _greeting = RegExp(
      r'(^|\s)(سلام|سلامونه|السلام|علیکم|وعلیکم|الو|هلو|هېلو|ټلیفون|ټیلیفون|ټېلېفون|تلیفون|تلفون|تلفن|ټلیفوني|تلیفونی|تلفنی|لیکه|کرښه|کرښې|لاین|لین|زنګ|زنگ|تماس|اړیکه|اړیکې|ارتباط|بفرمایید|بفرمایین|وروره)(?=[\s،.!؟]|$)');

  bool _calling(int? speaker, int at) => at - (_callers[speaker] ?? -1 << 40) < 300 * _s;

  /// A voice without high (or without low) tones is a caller when somebody
  /// in the studio talks with it, or it is greeted. (An old tape or a poor
  /// recording of an advertisement has the same sound, but nobody answers
  /// it.) Without both it needs no answer: whoever turns on the radio in the
  /// middle of a long question sees at once that it is one.
  void _phones(List<_Run> runs, int sure) {
    _found.clear();
    // (A station that sends everything like this has no callers. But when
    // the first voice of all is one, a call was going on.)
    if (!book.wide && _callers.isEmpty && (book.voices.length > 1 || !book.voices.any((v) => v.certain))) return;
    final talk = [for (final r in runs) if (r.talk && r.speaker != null) r];
    bool studio(_Run r) => book.voice(r.speaker!)!.phone == PhoneSign.none;
    bool narrow(_Run r) {
      final v = book.voice(r.speaker!)!;
      if (v.phone == PhoneSign.none) return false;
      // Old songs sound like this, too: over music it has to be a voice that
      // speaks, or greets. A caller stays one.
      return r.music < (v.phone == PhoneSign.dull ? 0.45 : 0.7) ||
          _calling(v.number, r.from) ||
          (r.few ? _greeting.hasMatch(r.words.map((w) => w.text).join(' ')) : r.drawn < 0.12);
    }

    // It speaks, the studio does, it speaks again.
    bool converses(int n) {
      var step = 0;
      for (final o in talk) {
        if (step.isEven ? o.speaker == n : studio(o)) step++;
        if (step > 2) return true;
      }
      return false;
    }

    var heard = _studioTo;
    for (var i = 0; i < talk.length; i++) {
      final r = talk[i];
      if (studio(r)) {
        heard = r.to;
        if (r.from < sure) _studioTo = r.to;
      }
      if (!narrow(r)) continue;
      final n = r.speaker!;
      final voice = book.voice(n)!;
      final known = _calling(n, r.from);
      var call = known || voice.certain;
      if (!call) {
        final before = i > 0 ? talk[i - 1] : null;
        final asked = before == null || !studio(before) || r.from - before.to > 8 * _s
            ? ''
            : before.words.skip(math.max(0, before.words.length - 24)).map((w) => w.text).join(' ');
        call = _greeting.hasMatch(r.words.take(16).map((w) => w.text).join(' ')) ||
            // (An advertisement with music follows the studio, too, and the
            // studio goes on after it.)
            (r.music >= 0.7
                ? converses(n)
                : r.from - heard < 4 * _s ||
                    talk.skip(i + 1).any((o) => studio(o) && o.from - r.to < 4 * _s) ||
                    r.from - heard < 45 * _s && _greeting.hasMatch(asked));
      }
      if (!call) continue;
      if (r.from < sure) {
        if (!known && voice.clear < 5) _found.add(n);
        _callers[n] = r.to;
      }
      r.phone = true;
      // What this caller said before the greeting, in the same passage.
      for (final o in talk.take(i)) {
        if (o.speaker == n) o.phone = true;
      }
    }
    if (_callers.length > 20) _callers.remove(_callers.keys.first);
  }

  // ---- languages ----

  /// What each speaker talks. A short sentence does not tell («سلامت باشین
  /// ناصری صاحب»), what the speaker says before and after does.
  void _tongues(List<_Run> runs, int sure) {
    final around = tongueOf([..._lately, for (final r in runs) ...r.words].map((w) => w.text).join(' '));
    for (final r in runs) {
      r.tongue = tongueOf(r.words.map((w) => w.text).join(' '));
      if (r.tongue != null && r.speaker != null && r.from < sure) _talks[r.speaker!] = r.tongue!;
    }
    for (final r in runs) {
      r.tongue ??= _talks[r.speaker] ?? around;
    }
    if (_talks.length > 40) _talks.remove(_talks.keys.first);
  }

  // ---- lines ----

  List<CaptionLine> _linesOf(_Run r, Hearing h) {
    final manner = r.recited ? Manner.quran : (r.sung ? Manner.nasheed : Manner.talk);
    final out = <CaptionLine>[];
    var verse = false;
    // A line ends where the next passage begins.
    final i = r.words.indexWhere((w) => w.from >= h.sure);
    final cut = i < 0 ? r.words.length : i;
    for (final line in [...linesOf(r.words.sublist(0, cut), sung: r.sung), ...linesOf(r.words.sublist(cut), sung: r.sung)]) {
      final words = [for (final w in line) w.text];
      // A verse that goes over two lines has its marks on both.
      if (verse && !words.first.startsWith('﴿')) words.first = '﴿${words.first}';
      for (final w in words) {
        verse = (verse || w.contains('﴿')) && !w.contains('﴾');
      }
      if (verse) words.last = '${words.last}﴾';
      var text = words.join(' ');
      final spelled = r.verses == null ? spell?.call(text, tongue: r.tongue) ?? text : text;
      var times = [for (final w in line) w.from];
      if (spelled != text) {
        times = retime(words, times, spelled.split(' '), end: line.last.to);
        text = spelled;
      }
      final (place, end) = r.verses == null ? (null, null) : _placeOf(r.verses!, text);
      out.add(CaptionLine(
        id: -1,
        text: text,
        at: _never,
        state: TextState.verified,
        model: h.model,
        lang: tongueOf(text),
        from: line.first.from,
        to: math.max(line.last.to, line.first.from + _s ~/ 10),
        times: times,
        manner: manner,
        speaker: r.talk ? _numbers[r.speaker] : null,
        phone: r.phone,
        place: place,
        verse: end,
      ));
    }
    return out;
  }

  static final _never = DateTime.fromMillisecondsSinceEpoch(0);

  /// The verses in one line of a turn.
  (String?, int?) _placeOf(QuranText t, String line) {
    if (!line.contains('﴿')) return (null, null);
    final q = quran?.call();
    final own = q?.write(line, after: t.hits.first.first, around: t.hits.first.first);
    if (own == null) return (t.place, t.end);
    return (own.place ?? t.place, own.end);
  }

  /// The longest line.
  static const maxChars = 110;

  /// Where a line may not end: after a word that belongs to the next.
  static const _leans = {
    'د', 'په', 'له', 'پر', 'به', 'تر', 'و', 'او', 'چې', 'که', 'از', 'در', 'با', 'این', 'دا', 'هر', 'یو', 'نه', 'من', 'في', 'على', 'یا', 'یک', 'آن', 'هغه', 'دې', 'برای', //
    'می', 'نمی', 'بی', 'ډیر', 'ډېر', 'بسیار', 'خپل', 'خپله', 'خپلو', 'ملا', 'مولوي', 'مولوی', 'ښاغلی', 'ښاغلي', 'آقای', 'شیخ', 'امام', 'حضرت',
  };

  /// Or before one that belongs to the last.
  static const _trails = {
    'کې', 'کی', 'کښې', 'ته', 'سره', 'باندې', 'باندی', 'څخه', 'پورې', 'لاندې', 'دي', 'ده', 'دی', 'شو', 'شي', 'شوی', 'شوي', 'شوې', 'کړي', 'کړ', 'کړه', 'کړی', 'کړې', //
    'وو', 'وه', 'وي', 'کوي', 'کېږي', 'کیږي', 'را', 'است', 'شد', 'شده', 'شود', 'ها', 'های', 'اند', 'بود', 'کند', 'کنند', 'کرد', 'کردند', 'کرده', 'هستند', 'هست', 'می‌کند', 'نه', 'هم', 'خود',
  };

  /// Cuts a turn into lines: at the end of a sentence, else where the
  /// speaker takes a breath, into parts of about the same length.
  static List<List<HeardWord>> linesOf(List<HeardWord> words, {bool sung = false}) {
    final most = sung ? 64 : maxChars;
    final out = <List<HeardWord>>[];
    var at = 0;
    while (at < words.length) {
      // To the end of the sentence, or a long silence.
      var end = at, chars = 0;
      while (end < words.length) {
        chars += words[end].text.length + 1;
        end++;
        if (end == words.length) break;
        final pause = words[end].from - words[end - 1].to;
        if (chars >= (sung ? 12 : 24) && (_ends(words[end - 1].text) || pause > (sung ? _s * 45 ~/ 100 : _s * 13 ~/ 10))) break;
      }
      // A few words at the end stay with the sentence before.
      if (end < words.length && end >= words.length - 2 && _count(words, end, words.length) <= 14 && chars + 14 <= most) end = words.length;
      out.addAll(_even(words.sublist(at, end), most));
      at = end;
    }
    return out;
  }

  static int _count(List<HeardWord> w, int a, int b) => w.sublist(a, b).fold(0, (n, x) => n + x.text.length + 1);

  static List<List<HeardWord>> _even(List<HeardWord> words, int most) {
    final all = _count(words, 0, words.length) - 1;
    if (all <= most || words.length < 4) return [words];
    final parts = (all / (most * 0.86)).ceil();
    final ideal = all / parts;
    var best = -1e9;
    var cut = words.length ~/ 2;
    var chars = 0;
    for (var i = 1; i < words.length; i++) {
      chars += words[i - 1].text.length + 1;
      if (chars > most + 1) break;
      final w = words[i - 1].text;
      final pause = (words[i].from - words[i - 1].to) / _s;
      final score = -2.2 * (chars - ideal).abs() / ideal +
          math.min(math.max(pause, 0), 0.6) * 1.6 +
          ('،,;؛:'.contains(w[w.length - 1]) ? 0.7 : 0) -
          (_leans.contains(w) ? 0.8 : 0) -
          (_trails.contains(words[i].text.replaceAll(_marksAtEnd, '')) ? 0.8 : 0) +
          _verseBreak(w, words[i].text);
      if (score > best) {
        best = score;
        cut = i;
      }
    }
    return [words.sublist(0, cut), ..._even(words.sublist(cut), most)];
  }

  /// A verse and «بِسْمِ اللَّهِ» stay in one piece where they can.
  static double _verseBreak(String a, String b) {
    if (a.endsWith('﴾') || b.startsWith('﴿')) return 1.2;
    if (_pauses.hasMatch(a)) return 0.6;
    if (!isArabicWord(a) || !isArabicWord(b)) return 0;
    return b == 'بِسْمِ' ? 1 : -0.9;
  }

  static final _pauses = RegExp('[\u06d6-\u06db]');
  static final _marksAtEnd = RegExp(r'[.!?؟۔…،,;؛:]+$');

  static bool _ends(String w) => w.isNotEmpty && '.!?؟۔…'.contains(w[w.length - 1]);

  // ---- what the second ear did not understand ----

  /// The first ear's words where the second has none, with a voice there.
  List<CaptionLine> _holes(Hearing h, List<_Run> runs, List<CaptionLine> first) {
    if (first.isEmpty) return const [];
    // The stretches without words.
    final gaps = <(int, int)>[];
    var at = h.from;
    for (final w in [for (final r in runs) ...r.words]..sort((a, b) => a.from.compareTo(b.from))) {
      if (w.from - at > 2 * _s) gaps.add((at, w.from));
      at = math.max(at, w.to);
    }
    if (h.to - at > 2 * _s) gaps.add((at, h.to));
    final out = <CaptionLine>[];
    for (final (a, b) in gaps) {
      for (final l in first) {
        final from = l.from, to = l.to;
        if (from == null || to == null || l.kind != LineKind.speech) continue;
        final lo = math.max(a, from), hi = math.min(b, to);
        if (hi - lo < _s) continue;
        final words = l.text.split(' ');
        final blocks = recent.between(from, to);
        final voiced = blocks.where((x) => x.info.isVoiced).length;
        if (voiced < 8) continue;
        // Its words that fall into the hole, by the voice.
        double share(int sample) => blocks.where((x) => x.info.isVoiced && x.startSample < sample).length / voiced;
        final i = (words.length * share(lo)).round(), j = (words.length * share(hi)).round();
        final whole = hi - lo >= (to - from) * 0.8;
        final part = whole ? words : words.sublist(i, j);
        final music = blocks.where((x) => x.scene == AudioScene.music).length * 2 > blocks.length;
        if (part.length < (whole ? (music ? 4 : 2) : 4)) continue;
        final text = part.join(' ');
        if (withoutUnheard(text) == null || looksLooped(text) && !music) continue;
        // The first ear can be late, and give words under the wrong time:
        // those stand beside the hole already.
        final beside = {
          for (final r in runs)
            for (final w in r.words)
              if (w.from > from - 14 * _s && w.from < to + 14 * _s) foldWord(w.text),
        };
        final keys = [for (final w in part) foldWord(w)];
        if (keys.where(beside.contains).length * 10 >= keys.length * 6) continue;
        // (Or the second ear's own, from the time before.)
        final own = l.state == TextState.verified;
        if (own && !whole) continue;
        // One language all around, and the first ear has another: with a
        // voice that is hard to understand, it makes that up.
        final tongue = own ? null : tongueOf(text);
        final around = tongue == null ? null : tongueOf([..._lately, for (final r in runs) ...r.words].map((w) => w.text).join(' '));
        if (around != null && around != tongue) continue;
        final sung = !own && (music || (from - _sungTo).abs() < 3 * _s && runs.any((r) => r.sung));
        final who = own || sung ? null : _whose(blocks);
        out.add(CaptionLine(
          id: -1,
          text: text,
          at: _never,
          state: own ? TextState.verified : TextState.kept,
          model: l.model,
          lang: l.lang,
          from: whole ? from : lo,
          to: whole ? to : hi,
          times: own ? l.times : null,
          manner: sung ? Manner.nasheed : l.manner,
          speaker: own ? l.speaker : _numbers[who],
          phone: own ? l.phone : who != null && _calling(who, from),
          place: whole ? l.place : null,
          verse: whole ? l.verse : null,
        ));
      }
    }
    return out;
  }

  /// The known voice that speaks in [blocks].
  int? _whose(List<AudioBlock> blocks) {
    final sound = BytesBuilder(copy: false);
    for (final b in blocks) {
      if (b.info.sketch case final s? when b.info.isVoiced) sound.add(s);
    }
    return book.whose(VoicePrint.of(sound.takeBytes()));
  }

  // ---- marks ----

  /// «📞» where a call begins, «♪» where music plays and nobody sings.
  List<CaptionLine> _marks(Hearing h, List<CaptionLine> lines) {
    final out = <CaptionLine>[];
    var phone = _phoneTo;
    var marked = _marked;
    CaptionLine mark(LineKind kind, String text, int at) =>
        CaptionLine(id: -1, text: text, at: _never, kind: kind, state: TextState.verified, from: at, to: at);
    void music(int a, int b, CaptionLine? next) {
      if (marked || b - a < 8 * _s) return;
      if (a - _sungTo < 3 * _s && a >= _sungTo || next?.manner == Manner.nasheed) return;
      final blocks = recent.between(a, b);
      if (blocks.where((x) => x.scene == AudioScene.music).length * 10 < blocks.length * 7) return;
      out.add(mark(LineKind.music, '♪ موسیقي', blocks.firstWhere((x) => x.scene == AudioScene.music).startSample));
      marked = true;
      if (a < h.sure) _marked = true;
    }

    var at = h.from;
    for (final l in lines) {
      music(at, l.from!, l);
      if (l.phone) {
        if (l.from! - phone > 60 * _s) out.add(mark(LineKind.phone, phoneMark, l.from!));
        phone = l.to!;
        if (l.from! < h.sure) _phoneTo = phone;
      }
      if (l.manner == Manner.talk) {
        marked = false;
        if (l.from! < h.sure) _marked = false;
      }
      out.add(l);
      at = l.to!;
    }
    music(at, h.to, null);
    return out;
  }
}

/// A turn of speech, or a line or two of a song.
class _Run {
  _Run(this.voice, this.words);

  final String voice;
  List<HeardWord> words;

  /// Seconds for a letter: the mean, and in the middle of the words.
  double pace = 0;
  double drawn = 0;

  /// How much music there is (0–1).
  double music = 0;

  bool sung = false;

  /// Words that were sung a little while ago.
  bool refrain = false;
  bool recited = false;
  bool phone = false;
  int? speaker;
  String? tongue;
  QuranText? verses;

  bool get talk => !sung && !recited;
  bool get few => words.length < 6;
  int get from => words.first.from;
  int get to => words.last.to;
}

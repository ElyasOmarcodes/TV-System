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

  /// Pashto written right.
  final String Function(String text)? spell;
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

  /// Voices known to call in: when they spoke last.
  final _callers = <int, int>{};
  int _studioTo = -1 << 30;

  static const _s = kSampleRate;

  /// The lines for [h]. [first]: what stands there now, from the first ear
  /// (or, after the last sentence, from the hearing before); it fills what
  /// was not understood this time.
  List<CaptionLine> write(Hearing h, List<CaptionLine> first) {
    // What was heard after the last whole sentence is heard again now.
    _said.removeWhere((s) => s.$1 >= h.from);
    _refrains.removeWhere((r) => r.$1 >= h.from);
    final runs = _runsOf(h.parts);
    for (final r in runs) {
      _measure(r);
    }
    _findSung(runs, h.sure);
    _quran(runs, h.sure);
    _voices(h, runs);
    _phones(runs, h.sure);
    final made = <CaptionLine>[
      for (final r in runs) ..._linesOf(r, h),
      ..._holes(h, runs, first),
    ]..sort((a, b) => a.from!.compareTo(b.from!));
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
  /// speaks at the usual pace. (Measured: sung 0.13–0.32 s for a letter,
  /// spoken 0.08–0.13, over music or not.)
  void _findSung(List<_Run> runs, int sure) {
    for (final r in runs) {
      r.sung = r.music >= 0.6 && r.pace >= 0.13 || r.music >= 0.85 && r.pace >= 0.115;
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
      if (!r.sung && before && (next ?? r.music >= 0.6) && r.music >= 0.45 && r.pace >= 0.112) {
        r.sung = true;
      } else if (r.sung && !r.refrain && !before && next != true && (r.to - r.from < 5 * _s || r.words.length < 5) && (i > 0 || runs.length > 1)) {
        r.sung = false; // a jingle's few words, or one drawn-out sentence
      }
    }
    for (final r in runs) {
      if (r.sung && r.from < sure) _sungTo = r.to;
    }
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
    // Another question's voices have names of their own.
    for (final group in {for (final r in runs) r.voice.split(' ').length > 1}) {
      final heard = <String, HeardVoice>{};
      for (final label in {for (final r in runs) if (r.talk && (r.voice.split(' ').length > 1) == group) r.voice}) {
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
      final who = book.meet(heard, h.to, known: {for (final r in runs) if (r.from < h.sure) r.voice});
      for (final r in runs) {
        if (r.talk && who.containsKey(r.voice)) r.speaker = who[r.voice];
      }
    }
    _said.removeWhere((s) => s.$2 < h.to - 60 * _s);
    for (final r in runs) {
      if (!r.talk || r.speaker == null) continue;
      _said.add((r.from, r.to, r.speaker!));
      if (r.from < h.sure) _numbers.putIfAbsent(r.speaker!, () => _numbers.length + 1);
    }
  }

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

  /// A voice without high (or without low) tones is a caller when somebody
  /// in the studio talks with it, or it is greeted. (An old tape or a poor recording of
  /// an advertisement has the same sound, but nobody answers it.)
  void _phones(List<_Run> runs, int sure) {
    if (!book.wide) return;
    final talk = [for (final r in runs) if (r.talk) r];
    bool dull(_Run r) => switch (r.speaker == null ? null : book.voice(r.speaker!)?.phone) {
          PhoneSign.dull => r.music < 0.45,
          PhoneSign.thin => r.music < 0.7,
          _ => false,
        };
    var studio = _studioTo;
    for (var i = 0; i < talk.length; i++) {
      final r = talk[i];
      if (!dull(r)) {
        if (r.speaker != null) {
          studio = r.to;
          if (r.from < sure) _studioTo = r.to;
        }
        continue;
      }
      final n = r.speaker!;
      final known = _callers[n];
      var call = known != null && r.from - known < 300 * _s;
      if (!call) {
        final before = i > 0 ? talk[i - 1] : null;
        final head = r.words.take(16).map((w) => w.text).join(' ');
        final asked = before == null || dull(before) || r.from - before.to > 8 * _s
            ? ''
            : before.words.skip(math.max(0, before.words.length - 24)).map((w) => w.text).join(' ');
        // Right after the studio, or before it: an answer.
        final answers = r.from - studio < 4 * _s;
        final answered = talk.skip(i + 1).any((o) => !dull(o) && o.speaker != null && o.from - r.to < 4 * _s);
        call = answers || answered || _greeting.hasMatch(head) || r.from - studio < 45 * _s && _greeting.hasMatch(asked);
      }
      if (!call) continue;
      if (r.from < sure) _callers[n] = r.to;
      r.phone = true;
      // What this caller said before the greeting, in the same passage.
      for (final o in talk.take(i)) {
        if (o.speaker == n) o.phone = true;
      }
    }
    if (_callers.length > 20) _callers.remove(_callers.keys.first);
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
      final spelled = r.verses == null ? spell?.call(text) ?? text : text;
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
          manner: !own && (music || (from - _sungTo).abs() < 3 * _s && runs.any((r) => r.sung)) ? Manner.nasheed : l.manner,
          speaker: own ? l.speaker : null,
          phone: own && l.phone,
          place: whole ? l.place : null,
          verse: whole ? l.verse : null,
        ));
      }
    }
    return out;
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
        if (l.from! - phone > 60 * _s) out.add(mark(LineKind.phone, '📞 ټلیفوني اړیکه', l.from!));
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

  /// Seconds for a letter, and how much music there is (0–1).
  double pace = 0;
  double music = 0;

  bool sung = false;

  /// Words that were sung a little while ago.
  bool refrain = false;
  bool recited = false;
  bool phone = false;
  int? speaker;
  QuranText? verses;

  bool get talk => !sung && !recited;
  int get from => words.first.from;
  int get to => words.last.to;
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../dsp/flac.dart';
import '../offload.dart';
import '../text_fix.dart';
import '../types.dart';
import 'gemini_request.dart';
import 'model_router.dart';

/// Gives the sound between two samples.
typedef PassageAudio = Int16List Function(int from, int to);

/// The checked lines; null: they keep their text.
typedef PassageResult = void Function(List<PassageLine> lines, List<CheckedLine>? checked, String? model);

/// A line of a passage, as it stands on screen.
class PassageLine {
  const PassageLine({required this.id, required this.text, required this.from, required this.to, this.manner = Manner.talk, this.phone = false});

  final int id;
  final String text;

  /// On the session's audio clock.
  final int from;
  final int to;
  final Manner manner;
  final bool phone;
}

/// What the check says about a line: its text, how it is said, and who
/// says it. One line can become two when the speaker changes in it.
class CheckedLine {
  const CheckedLine(this.id, this.text, {this.manner = Manner.talk, this.speaker, this.who});

  final int id;

  /// Empty: nothing was said there (a repeat, or only instruments).
  final String text;
  final Manner manner;
  final int? speaker;

  /// What is known of the speaker: «کوربه», «د ټلیفون اورېدونکی».
  final String? who;
}

/// Checks whole passages (half a minute and more) at once.
///
/// A line alone is 3–8 seconds of sound: too little to know what the talk
/// is about, so a model writes words that sound alike («هرات» for «برائت»,
/// «ژمنه» for «حمنه»). Here one request carries the continuous sound of
/// many lines, the text before it, the subject and the names met so far,
/// and a few seconds of each known voice, so the same person keeps the same
/// number. It also costs a tenth of the requests: the free tier counts
/// requests, not seconds.
class PassageChecker {
  PassageChecker({
    required this.router,
    required this.audio,
    required this.onResult,
    this.channel = '',
    this.languages = const [],
    this.afghan = true,
    this.latinOk = true,
    this.watched = true,
    http.Client? client,
    DateTime Function()? clock,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _now = clock ?? DateTime.now;

  final ModelRouter router;

  final PassageAudio audio;
  final PassageResult onResult;
  final String channel;
  final List<String> languages;
  final bool afghan;
  final bool latinOk;
  bool watched;

  /// Words of the Quran that come next, while a recitation goes on.
  String? Function()? nextVerse;

  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _now;

  final _waiting = <PassageLine>[];
  DateTime? _since;
  DateTime? _retryAt;
  bool _busy = false;
  bool _stopped = false;
  final _tried = <String>{};

  // What is known of the programme.
  String _before = '';
  String _subject = '';
  final _names = <String>[];
  final _voices = <int, _Voice>{};
  int _nextSpeaker = 1;

  int requests = 0;
  int passages = 0;

  /// Lines waiting or being checked.
  int get pending => _waiting.length;

  Map<int, String> get speakers => {for (final e in _voices.entries) e.key: e.value.who};

  /// The sound one request carries. It grows as the day's requests run
  /// down, so a free key lasts the whole day.
  Duration get span {
    final used = router.usedToday(ModelUse.clip);
    if (used > 380) return const Duration(seconds: 90);
    if (used > 200) return const Duration(seconds: 60);
    return Duration(seconds: watched ? 28 : 45);
  }

  void add(PassageLine line) {
    if (_stopped) return;
    _since ??= _now();
    _waiting.add(line);
    tick();
  }

  /// Call a few times a second. [pause]: nobody speaks now.
  void tick({bool pause = false}) {
    if (_stopped || _busy || _waiting.isEmpty) return;
    final now = _now();
    if (_retryAt != null && now.isBefore(_retryAt!)) return;
    if (_noHope) return _done([..._waiting], null, null);
    final waited = now.difference(_since!);
    final length = _seconds(_waiting.first.from, _waiting.last.to);
    final full = length >= span.inSeconds;
    // A speaker who stops: do not keep the last words waiting.
    if (!full && !(pause && waited > const Duration(seconds: 12)) && waited < span * 1.6) return;
    _send();
  }

  static bool _follows(ModelInfo m) => !m.asrOnly && m.systemPrompt && m.batch;

  /// The free requests of the day are used up: nothing will come for a
  /// long time, so the text is finished as it is.
  bool get _noHope => router.untilReady(ModelUse.clip, where: _follows) > const Duration(minutes: 6);

  static double _seconds(int a, int b) => (b - a) / kSampleRate;

  Future<void> _send() async {
    // At most [span] and a bit; the rest goes with the next request.
    final lines = <PassageLine>[];
    for (final l in _waiting) {
      if (lines.isNotEmpty && _seconds(lines.first.from, l.to) > span.inSeconds * 1.5) break;
      lines.add(l);
    }
    final model = router.pick(ModelUse.clip, exclude: _tried, where: _follows, spare: watched ? 0 : 1);
    if (model == null) {
      // Every model rests. Text does not wait for ever.
      if (_tried.isNotEmpty || _now().difference(_since!) > const Duration(seconds: 100)) {
        _done(lines, null, null);
      } else {
        _retryAt = _now().add(const Duration(seconds: 3));
      }
      return;
    }
    _busy = true;
    requests++;
    final started = _now();
    const lead = kSampleRate ~/ 2;
    final from = lines.first.from - lead;
    final pcm = audio(from, lines.last.to + lead);
    if (pcm.length < kSampleRate) {
      _busy = false;
      _done(lines, null, null);
      return;
    }
    final voices = (_voices.values.toList()..sort((a, b) => b.last.compareTo(a.last))).take(4).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final request = PassageRequest(
      lines: [for (final l in lines) (text: l.text, at: (l.from - from) / kSampleRate)],
      channel: channel,
      languages: languages,
      before: _before,
      subject: _subject,
      names: _names,
      voices: [for (final v in voices) (number: v.number, who: v.who, pcm: v.sample)],
      next: nextVerse?.call(),
      phone: lines.any((l) => l.phone),
    );
    try {
      final body = await Offload.run(() => jsonEncode(request.body(model, pcm)));
      final res = await _client
          .post(
            Uri.https('generativelanguage.googleapis.com', '/v1beta/models/${model.name}:generateContent'),
            headers: {'content-type': 'application/json', 'x-goog-api-key': router.apiKey},
            body: body,
          )
          .timeout(Duration(seconds: 25 + pcm.length ~/ kSampleRate ~/ 2));
      if (_stopped) return;
      if (res.statusCode != 200) {
        final f = ModelFailure.fromHttp(res.statusCode, res.body);
        if (f != null) router.failed(model.name, f);
        if (f == null || f.reason != RestReason.perMinute) _tried.add(model.name);
        _again(lines);
        return;
      }
      final answer = PassageAnswer.parse(res.body, lines.length);
      final checked = answer == null ? null : accept(answer, lines);
      if (checked == null) {
        router.failed(model.name, const ModelFailure(RestReason.failing));
        _tried.add(model.name);
        _again(lines);
        return;
      }
      router.succeeded(model.name, _now().difference(started));
      passages++;
      _learn(answer!, checked, lines);
      _done(lines, checked, model.name);
    } on TimeoutException {
      router.failed(model.name, const ModelFailure(RestReason.overloaded));
      _tried.add(model.name);
      _again(lines);
    } catch (_) {
      _retryAt = _now().add(const Duration(seconds: 3)); // no network
      _again(lines);
    } finally {
      _busy = false;
    }
  }

  void _again(List<PassageLine> lines) {
    if (_tried.length >= 3 || _now().difference(_since!) > const Duration(seconds: 140)) _done(lines, null, null);
  }

  void _done(List<PassageLine> lines, List<CheckedLine>? checked, String? model) {
    _waiting.removeRange(0, lines.length);
    _tried.clear();
    _retryAt = null;
    _since = _waiting.isEmpty ? null : _now();
    if (checked == null) _before = _tail('$_before ${lines.map((l) => l.text).join(' ')}');
    onResult(lines, checked, model);
  }

  /// The answer, if it can be the same speech; null when it cannot.
  List<CheckedLine>? accept(PassageAnswer a, List<PassageLine> lines) {
    final byLine = <int, List<AnswerLine>>{};
    for (final l in a.lines) {
      byLine.putIfAbsent(l.n, () => []).add(l);
    }
    var live = 0, got = 0;
    for (var i = 0; i < lines.length; i++) {
      live += wordsOf(lines[i].text).length;
    }
    final out = <CheckedLine>[];
    final numbers = <int, int>{};
    int? speaker(int n) {
      if (n <= 0) return null;
      if (_voices.containsKey(n)) return n;
      // A voice not met before gets the next free number.
      return numbers.putIfAbsent(n, () => _nextSpeaker + numbers.length);
    }

    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final parts = byLine[i + 1] ?? const <AnswerLine>[];
      final texts = <CheckedLine>[];
      for (final p in parts) {
        var t = p.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (afghan) t = fixAfghanScript(t);
        if (p.manner == null || t.isEmpty || looksLikeJunk(t, latinOk: latinOk)) continue;
        got += wordsOf(t).length;
        final who = p.manner == Manner.talk ? speaker(p.speaker) : null;
        final prev = texts.lastOrNull;
        if (prev != null && prev.manner == p.manner && prev.speaker == who) {
          texts.last = CheckedLine(l.id, '${prev.text} $t', manner: prev.manner, speaker: who);
        } else {
          texts.add(CheckedLine(l.id, t, manner: p.manner!, speaker: who));
        }
      }
      if (texts.isEmpty) {
        // Said to be empty: believed for scraps, for repeats, and for
        // instruments; else the line keeps its words.
        final words = wordsOf(l.text);
        final around = [for (final a in a.lines) if ((a.n - i - 1).abs() <= 2) a.text].join(' ');
        final repeat = words.length >= 3 && _share(words, around) > 0.7;
        final only = parts.any((p) => p.manner == null);
        texts.add(CheckedLine(l.id, words.length <= 3 || repeat || only || l.manner == Manner.nasheed ? '' : l.text, manner: l.manner));
      }
      out.addAll(texts);
    }
    final seconds = _seconds(lines.first.from, lines.last.to);
    if (got > seconds * 4.5 + 6) return null; // nobody speaks that fast
    if (live >= 8 && (got < live * 0.5 || got > live * 1.8 + 8)) return null;
    // A very different text is another speech, not this one set right.
    if (live >= 12 && similarity([for (final l in lines) l.text].join(' '), [for (final l in out) l.text].join(' ')) < 0.22) return null;
    return [
      for (final l in out)
        CheckedLine(l.id, l.text, manner: l.manner, speaker: l.speaker, who: l.speaker == null ? null : _about(a, l.speaker!, numbers)),
    ];
  }

  String? _about(PassageAnswer a, int speaker, Map<int, int> numbers) {
    final n = numbers.entries.where((e) => e.value == speaker).map((e) => e.key).firstOrNull ?? speaker;
    final said = a.speakers[n]?.trim() ?? '';
    final known = _voices[speaker]?.who ?? '';
    final t = said.isNotEmpty ? said : known;
    return t.isEmpty ? null : t;
  }

  static double _share(List<String> words, String text) {
    final have = {for (final w in wordsOf(text)) w};
    return words.where(have.contains).length / words.length;
  }

  void _learn(PassageAnswer a, List<CheckedLine> checked, List<PassageLine> lines) {
    _before = _tail('$_before ${checked.map((l) => l.text).join(' ')}');
    if (a.subject.isNotEmpty) _subject = a.subject;
    for (final n in a.names) {
      _names.remove(n);
      _names.add(n);
    }
    if (_names.length > 40) _names.removeRange(0, _names.length - 40);
    final byId = {for (final l in lines) l.id: l};
    // Of each voice, its longest line that is only its own.
    for (final c in checked) {
      final n = c.speaker;
      final l = byId[c.id];
      if (n == null || l == null) continue;
      if (n >= _nextSpeaker) _nextSpeaker = n + 1;
      final alone = checked.where((x) => x.id == c.id).length == 1;
      final v = _voices[n];
      final length = l.to - l.from;
      if (alone && length >= kSampleRate * 2 && (v == null || length > v.length)) {
        final mid = l.from + length ~/ 2;
        const half = kSampleRate * 2;
        final s = audio(length > half * 2 ? mid - half : l.from, length > half * 2 ? mid + half : l.to);
        if (s.length >= kSampleRate) {
          _voices[n] = _Voice(n, s, length)
            ..who = v?.who ?? ''
            ..last = l.to;
        }
      }
      final known = _voices[n] ??= _Voice(n, Int16List(0), 0);
      known.last = l.to;
      if (c.who != null) known.who = c.who!;
    }
    if (_voices.length > 8) {
      final old = _voices.values.reduce((a, b) => a.last < b.last ? a : b);
      _voices.remove(old.number);
    }
  }

  static String _tail(String s) => s.length <= 700 ? s.trim() : s.substring(s.indexOf(' ', s.length - 700) + 1);

  void stop() {
    _stopped = true;
    if (_waiting.isNotEmpty) onResult([..._waiting], null, null);
    _waiting.clear();
    if (_ownsClient) _client.close();
  }
}

class _Voice {
  _Voice(this.number, this.sample, this.length);
  final int number;
  final Int16List sample;
  final int length;
  String who = '';
  int last = 0;
}

/// The question to the model.
class PassageRequest {
  const PassageRequest({
    required this.lines,
    this.channel = '',
    this.languages = const [],
    this.before = '',
    this.subject = '',
    this.names = const [],
    this.voices = const [],
    this.next,
    this.phone = false,
  });

  final List<({String text, double at})> lines;
  final String channel;
  final List<String> languages;
  final String before;
  final String subject;
  final List<String> names;
  final List<({int number, String who, Int16List pcm})> voices;
  final String? next;
  final bool phone;

  static const rules =
      'You check the live captions of Afghan radio and television against the sound.\n'
      'You get one continuous recording and the numbered caption lines a fast speech recognizer wrote for it, with the second at '
      'which each begins. The recognizer heard only a few seconds at a time, so many words are wrong: words that sound alike '
      '(«هرات» for «برائت», «فایل» for «پیل», «تحقیق» for «تخفیف»), names («ژمنه بنت جحش» for «حمنه بنت جحش»), Arabic written as '
      'Pashto sounds, sentences written twice, scraps of songs.\n'
      'Work like this: listen to the whole recording; understand what it is about; then go line by line and write what is really said.\n'
      '- A word that makes no sense in the subject was misheard: listen again and write the word that is said and fits. Names of '
      'people, places and books in their usual spelling.\n'
      "- Otherwise keep the speaker's own words, dialect and order. Do not translate, summarise, polish, complete or invent. Leave out "
      'what cannot be understood. Only what is audible.\n'
      '- Pashto in standard Afghan spelling (ټ ډ ړ ږ ښ ځ څ ګ ڼ and ي ې ۍ ئ ی where they belong), Dari in Afghan Persian spelling, '
      'Arabic (Quran, hadith, prayers, terms quoted as Arabic) in correct Arabic with its vowel signs, English words in Latin letters. '
      'Numbers as digits.\n'
      '- Punctuate. A sentence may run over several lines: do not end a line with a full stop unless the sentence ends there, and '
      'never begin a line with one.\n'
      '- Keep the line numbers: the words of a line stay in that line. If two people speak in one line, give that number twice. If a '
      'line only repeats the one before, or has only instruments, give it with an empty text.\n'
      'For each line also give:\n'
      'kind: "speech" (talking, reading, also poems that are spoken); "quran" (the Quran recited with a melody); "nasheed" (anything '
      'sung or chanted: nasheed, tarana, naat, song, with or without instruments); "music" (only instruments; text empty).\n'
      'speaker: a number for the voice. Voices heard before are given with their numbers: use the same number for the same voice, and '
      'a new number for a new voice. 0 for singing, reciting and music.\n'
      'Then: speakers: for each speaker heard, who it is, in 1–4 Pashto words (role or name if it is said: «کوربه», «خبریال», '
      '«د ټلیفون اورېدونکی», «شیخ …»), empty if not clear. subject: what the talk is about, one short Pashto sentence. '
      'names: names and terms said in it, correctly spelled.';

  /// Names a recognizer of Pashto often misses in talks about religion.
  static const _religious =
      'رضي الله عنه، صلی الله علیه وسلم، علیه السلام، رحمه الله، جل جلاله، سبحانه وتعالی، حسان بن ثابت، مسطح بن اثاثه، حمنه بنت جحش، '
      'زینب بنت جحش، صفوان بن معطل، ام مسطح، عایشه، حفصه، ام سلمه، ابوبکر صدیق، عمر فاروق، عثمان ذي النورین، علي کرم الله وجهه، ابو هریره، ابن عباس، '
      'ابن مسعود، انس بن مالک، معاذ بن جبل، عبدالله بن ابي، امام ابو حنیفه، امام بخاري، صحیح مسلم، ترمذي، ابن ماجه، ابن کثیر، جلالین، قذف، افک، برائت، ذمیمه، مکذبین';

  Map<String, Object?> body(ModelInfo model, Int16List pcm) {
    Map<String, Object?> sound(Int16List p) => {
          'inlineData': {'mimeType': 'audio/flac', 'data': base64Encode(flacBytes(p))},
        };
    final langs = languages.isEmpty ? 'Pashto or Dari' : languages.join(' or ');
    return {
      'systemInstruction': {
        'parts': [
          {'text': rules},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            for (final v in voices.where((v) => v.pcm.isNotEmpty)) ...[
              {'text': 'The voice of speaker ${v.number}${v.who.isEmpty ? '' : ' (${v.who})'}:'},
              sound(v.pcm),
            ],
            {'text': 'The recording to check:'},
            sound(pcm),
            {
              'text': [
                if (channel.isNotEmpty) 'Channel: $channel.',
                'It usually speaks $langs; write the language really spoken.',
                if (phone) 'Part of it comes over a telephone.',
                if (subject.isNotEmpty) 'The talk so far was about: $subject',
                if (voices.any((v) => v.pcm.isEmpty))
                  'Also heard before: ${[for (final v in voices) if (v.pcm.isEmpty) 'speaker ${v.number}${v.who.isEmpty ? '' : ' (${v.who})'}'].join(', ')}.',
                if (names.isNotEmpty) 'Names and terms met so far: ${names.join('، ')}.',
                'Names and terms of religious talks (only if they are really said): $_religious.',
                if (before.isNotEmpty) 'The text just before this recording (do not repeat it): «$before»',
                if (next != null)
                  'A recitation of the Quran was going on before; the verses that follow are «$next». Write only what is recited here.',
                'The caption lines:',
                for (final (i, l) in lines.indexed) '${i + 1} [${l.at.toStringAsFixed(1)} s] ${l.text}',
              ].join('\n'),
            },
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0,
        'maxOutputTokens': 8192,
        if (thinksByDefault(model.name)) 'thinkingConfig': {'thinkingLevel': model.name.contains('lite') ? 'minimal' : 'low'},
        'responseMimeType': 'application/json',
        'responseSchema': _schema,
      },
    };
  }

  static const _schema = {
    'type': 'OBJECT',
    'properties': {
      'subject': {'type': 'STRING'},
      'names': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'lines': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'n': {'type': 'INTEGER'},
            'kind': {
              'type': 'STRING',
              'enum': ['speech', 'quran', 'nasheed', 'music'],
            },
            'speaker': {'type': 'INTEGER'},
            'text': {'type': 'STRING'},
          },
          'required': ['n', 'kind', 'speaker', 'text'],
          'propertyOrdering': ['n', 'kind', 'speaker', 'text'],
        },
      },
      'speakers': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'n': {'type': 'INTEGER'},
            'who': {'type': 'STRING'},
          },
          'required': ['n', 'who'],
        },
      },
    },
    'required': ['subject', 'names', 'lines', 'speakers'],
    // The subject and the names first: the lines are then written with them
    // in mind.
    'propertyOrdering': ['subject', 'names', 'lines', 'speakers'],
  };
}

class AnswerLine {
  const AnswerLine(this.n, this.text, this.manner, this.speaker);
  final int n;
  final String text;

  /// Null: only instruments.
  final Manner? manner;
  final int speaker;
}

class PassageAnswer {
  const PassageAnswer(this.lines, {this.speakers = const {}, this.subject = '', this.names = const []});

  final List<AnswerLine> lines;
  final Map<int, String> speakers;
  final String subject;
  final List<String> names;

  /// Reads a response; null when it is not one.
  static PassageAnswer? parse(String body, int count) {
    try {
      final parts = ((((jsonDecode(body) as Map)['candidates'] as List).first as Map)['content'] as Map)['parts'] as List;
      final text = parts.whereType<Map<dynamic, dynamic>>().where((p) => p['thought'] != true).map((p) => p['text'] ?? '').join();
      final j = jsonDecode(text.replaceAll(RegExp(r'^\s*```[a-z]*\s*|```\s*$'), '')) as Map<String, dynamic>;
      final lines = [
        for (final l in (j['lines'] as List).cast<Map<String, dynamic>>())
          if ((l['n'] as num).toInt() case final n when n >= 1 && n <= count)
            AnswerLine(
              n,
              cleanModelText('${l['text'] ?? ''}'),
              switch (l['kind']) { 'quran' => Manner.quran, 'nasheed' => Manner.nasheed, 'music' => null, _ => Manner.talk },
              (l['speaker'] as num?)?.toInt() ?? 0,
            ),
      ];
      if (lines.isEmpty) return null;
      return PassageAnswer(
        lines,
        speakers: {
          for (final s in (j['speakers'] as List? ?? const []).whereType<Map<String, dynamic>>())
            if (s['n'] is num) (s['n'] as num).toInt(): '${s['who'] ?? ''}',
        },
        subject: '${j['subject'] ?? ''}'.trim(),
        names: [for (final n in (j['names'] as List? ?? const [])) if ('$n'.trim().length > 2 && '$n'.length < 50) '$n'.trim()],
      );
    } catch (_) {
      return null;
    }
  }
}

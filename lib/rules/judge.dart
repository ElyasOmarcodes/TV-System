import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../captions/dsp/flac.dart';
import '../captions/engines/model_router.dart';
import '../captions/offload.dart';
import 'rule.dart';

/// Some consecutive lines of one channel, to be judged.
class Passage {
  Passage({required this.channelId, required this.channelName, required this.lines, required this.rules, this.sound, this.phone = const []});

  final String channelId;
  final String channelName;
  final List<String> lines;

  /// Rules with a topic or a mood that watch this channel now.
  final List<Rule> rules;

  /// How it sounded (16 kHz), when a rule asks for a mood.
  final Int16List? sound;

  /// Lines spoken on the telephone.
  final List<int> phone;
}

/// A rule that fits some lines of a passage.
class Verdict {
  const Verdict({required this.passage, required this.rule, required this.first, required this.last, this.mood, this.why = '', this.sure = 0});
  final Passage passage;
  final Rule rule;
  final int first;
  final int last;
  final Mood? mood;
  final String why;

  /// 0–100.
  final int sure;
}

/// Asks Gemini which rules about topics and moods fit what was said.
///
/// Several channels go in one request: the free tier counts requests, so
/// watching four channels costs as much as watching one.
class Judge {
  Judge({required this.router, http.Client? client}) : _client = client ?? http.Client();

  final ModelRouter Function() router;
  final http.Client _client;

  /// Less sure than this is not a warning.
  static const needed = 70;

  int requests = 0;

  /// Null when no model could answer.
  Future<List<Verdict>?> judge(List<Passage> passages) async {
    if (passages.isEmpty) return const [];
    final r = router();
    if (r.apiKey.isEmpty) return null;
    final body = await _pack(passages);
    final tried = <String>{};
    for (var i = 0; i < 3; i++) {
      // A light model does; the strong ones are left for the captions.
      final m = r.pick(ModelUse.clip, exclude: tried, spare: 1, where: (m) => !m.asrOnly && m.name.contains('lite')) ??
          r.pick(ModelUse.clip, exclude: tried, spare: 2, where: (m) => !m.asrOnly);
      if (m == null) return null;
      tried.add(m.name);
      final from = DateTime.now();
      try {
        requests++;
        final res = await _client
            .post(Uri.https('generativelanguage.googleapis.com', '/v1beta/models/${m.name}:generateContent'),
                headers: {'content-type': 'application/json', 'x-goog-api-key': r.apiKey}, body: body)
            .timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) {
          final f = ModelFailure.fromHttp(res.statusCode, res.body);
          if (f != null) r.failed(m.name, f);
          continue;
        }
        r.succeeded(m.name, DateTime.now().difference(from));
        final v = parse(utf8.decode(res.bodyBytes, allowMalformed: true), passages);
        if (v != null) return v;
      } on TimeoutException {
        r.failed(m.name, const ModelFailure(RestReason.overloaded));
      } catch (_) {
        return null; // no network
      }
    }
    return null;
  }

  static Future<String> _pack(List<Passage> passages) => Offload.run(() => jsonEncode(request(passages)));

  static const _task = '''
You monitor Afghan radio and television for an editor. Each passage below is a numbered list of caption lines (Pashto or Dari, written by a speech recognizer, so some words are misspelled) from one channel, in order; some come with their sound. Each passage has a list of rules. Decide for every rule whether it really fits what is said.

- A topic rule fits only when the lines are clearly about that topic, not when a word of it is merely mentioned.
- A mood rule is about how the PEOPLE SPEAKING sound and what they express at that moment, not about the news they read: a newsreader calmly reading about deaths is not sad or angry. Use the sound when it is given: voice, loudness, laughter, crying.
- When a rule has both a topic and moods, obey its "needs" field (any of them, or all of them).
- Report only what you would show the editor yourself. Most passages fit no rule: then return an empty list.

Return a JSON list; one object for each fit: {"p": passage number, "rule": rule id, "first": first line number, "last": last line number, "mood": mood name or "", "sure": 0-100, "why": one short sentence in Pashto that says what was said}.''';

  static Map<String, Object?> request(List<Passage> passages) {
    final parts = <Map<String, Object?>>[];
    for (var i = 0; i < passages.length; i++) {
      final p = passages[i];
      parts.add({
        'text': 'PASSAGE ${i + 1} — channel «${p.channelName}»\nRules:\n${[
          for (final r in p.rules)
            jsonEncode({
              'id': r.id,
              if (r.topic.trim().isNotEmpty) 'topic': r.topic.trim(),
              if (r.moods.isNotEmpty) 'moods': [for (final m in r.moods) m.name],
              if (r.topic.trim().isNotEmpty && r.moods.isNotEmpty) 'needs': r.join.name,
            }),
        ].join('\n')}\nLines:\n${[
          for (var l = 0; l < p.lines.length; l++) '${l + 1}. ${p.phone.contains(l) ? '(telephone) ' : ''}${p.lines[l]}',
        ].join('\n')}',
      });
      final s = p.sound;
      if (s != null && s.isNotEmpty) {
        parts.add({
          'inlineData': {'mimeType': 'audio/flac', 'data': base64Encode(flacBytes(s))},
        });
      }
    }
    return {
      'systemInstruction': {
        'parts': [
          {'text': _task},
        ],
      },
      'contents': [
        {'role': 'user', 'parts': parts},
      ],
      'generationConfig': {
        'temperature': 0,
        'maxOutputTokens': 2048,
        'responseMimeType': 'application/json',
      },
    };
  }

  static List<Verdict>? parse(String body, List<Passage> passages) {
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      final parts = (((j['candidates'] as List).first as Map)['content'] as Map)['parts'] as List;
      final text = parts.cast<Map<String, dynamic>>().where((p) => p['thought'] != true).map((p) => p['text'] ?? '').join();
      final list = jsonDecode(text.replaceAll(RegExp(r'^\s*```[a-z]*\s*|```\s*$'), '')) as List;
      final out = <Verdict>[];
      for (final o in list.whereType<Map<String, dynamic>>()) {
        final n = (o['p'] as num?)?.toInt() ?? 0;
        if (n < 1 || n > passages.length) continue;
        final p = passages[n - 1];
        final rule = p.rules.where((r) => r.id == o['rule']).firstOrNull;
        final sure = (o['sure'] as num?)?.toInt() ?? 0;
        if (rule == null || sure < needed) continue;
        final first = ((o['first'] as num?)?.toInt() ?? 1).clamp(1, p.lines.length) - 1;
        final last = ((o['last'] as num?)?.toInt() ?? first + 1).clamp(first + 1, p.lines.length) - 1;
        out.add(Verdict(
            passage: p, rule: rule, first: first, last: last, mood: Mood.values.asNameMap()[o['mood']], why: '${o['why'] ?? ''}'.trim(), sure: sure));
      }
      return out;
    } catch (_) {
      return null;
    }
  }
}

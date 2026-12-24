import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_chunk.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/types.dart';

import 'signals.dart';

String answer(String text) => jsonEncode({
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {'text': text},
            ],
          },
        },
      ],
    });

void main() {
  late List<EngineEvent> events;
  late DateTime now;

  setUp(() {
    events = [];
    now = DateTime(2026, 12, 22, 9);
  });

  /// Feeds [pcm] in real-time-sized blocks; returns the engine.
  void feed(GeminiChunkEngine e, FakeAsync async, List<int> pcm) {
    final a = AudioAnalyzer();
    var at = 0;
    for (final b in blocks(pcm as dynamic)) {
      e.add(AudioBlock(pcm: b, startSample: at, info: a.analyze(b))..releasedAt = now);
      at += b.length;
      now = now.add(kBlockDuration);
      async.elapse(kBlockDuration);
    }
  }

  test('sends FLAC clips with the prompt and shows the text', () {
    fakeAsync((async) {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        expect(req.url.path, '/v1beta/models/gemini-3-flash-preview:generateContent');
        expect(req.headers['x-goog-api-key'], 'KEY');
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(answer(' «د کابل خبرونه» '), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final e = GeminiChunkEngine(
        const GeminiChunkConfig(apiKey: 'KEY', channelName: 'RTA', languages: ['Pashto']),
        client: client,
        clock: () => now,
      );
      e.events.listen(events.add);
      e.start();
      feed(e, async, speechLike(12));
      async.elapse(const Duration(seconds: 1));
      expect(bodies, isNotEmpty);
      final parts = (bodies.first['contents'] as List).first['parts'] as List;
      final inline = (parts.first as Map)['inlineData'] as Map;
      expect(inline['mimeType'], 'audio/flac');
      expect(utf8.decode(base64Decode(inline['data'] as String).sublist(0, 4)), 'fLaC');
      expect((parts.last as Map)['text'], contains('usually speaks Pashto; write the language actually spoken'));
      expect(jsonEncode(bodies.first['systemInstruction']), contains('Never complete'));
      // Gemini 3 thinks for seconds unless told not to.
      expect((bodies.first['generationConfig'] as Map)['thinkingConfig'], {'thinkingLevel': 'minimal'});
      final finals = events.whereType<FinalText>().toList();
      expect(finals, isNotEmpty);
      expect(finals.first.text, 'د کابل خبرونه');
      expect(finals.first.latency, isNotNull);
      // Clips after the first carry the previous caption as context.
      if (bodies.length > 1) {
        expect((((bodies[1]['contents'] as List).first['parts'] as List).last as Map)['text'],
            contains('د کابل خبرونه'));
      }
    });
  });

  test('answers come out in the order the clips were spoken', () {
    fakeAsync((async) {
      var n = 0;
      final client = MockClient((req) async {
        final i = n++;
        // The first answer is slow, the second fast.
        await Future<void>.delayed(Duration(milliseconds: i == 0 ? 3000 : 200));
        return http.Response(answer('clip $i text'), 200);
      });
      final e = GeminiChunkEngine(const GeminiChunkConfig(apiKey: 'KEY'), client: client, clock: () => now);
      e.events.listen(events.add);
      e.start();
      feed(e, async, speechLike(9));
      async.elapse(const Duration(seconds: 5));
      final texts = events.whereType<FinalText>().map((f) => f.text).toList();
      expect(texts.length, greaterThanOrEqualTo(2));
      expect(texts, [for (var i = 0; i < texts.length; i++) 'clip $i text']);
    });
  });

  test('a resting model hands the clip to the next one', () {
    fakeAsync((async) {
      final asked = <String>[];
      final client = MockClient((req) async {
        final model = req.url.pathSegments.last.split(':').first;
        asked.add(model);
        if (model == 'best') {
          return http.Response(
              '{"error":{"code":429,"message":"You exceeded your current quota. Quota exceeded for metric: '
              'generate_content_free_tier_requests, limit: 20","status":"RESOURCE_EXHAUSTED","details":['
              '{"@type":"type.googleapis.com/google.rpc.QuotaFailure","violations":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel-FreeTier"}]}]}}',
              429);
        }
        return http.Response(answer('د $model متن'), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final router = ModelRouter(apiKey: 'KEY', clock: () => now, models: const [
        ModelInfo('best', ModelUse.clip, 1),
        ModelInfo('second', ModelUse.clip, 2),
      ]);
      final e = GeminiChunkEngine(GeminiChunkConfig(apiKey: 'KEY', router: router), client: client, clock: () => now);
      e.events.listen(events.add);
      e.start();
      feed(e, async, speechLike(8));
      async.elapse(const Duration(seconds: 1));
      expect(asked.first, 'best');
      expect(asked.skip(1), everyElement('second')); // the day's quota is used up: not asked again
      expect(events.whereType<FinalText>().map((f) => f.text), everyElement('د second متن'));
      expect(router.status(ModelUse.clip).first.reason, RestReason.perDay);
    });
  });

  test('waiting clips go together in one request', () {
    fakeAsync((async) {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        bodies.add(body);
        final clips = ((body['contents'] as List).first['parts'] as List).where((p) => (p as Map).containsKey('inlineData')).length;
        // Slow answers, so clips queue up.
        await Future<void>.delayed(const Duration(seconds: 12));
        return http.Response(
            clips == 1 ? answer('یو') : answer(jsonEncode([for (var i = 0; i < clips; i++) 'برخه $i'])), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final e = GeminiChunkEngine(const GeminiChunkConfig(apiKey: 'KEY'), client: client, clock: () => now);
      e.events.listen(events.add);
      e.start();
      feed(e, async, speechLike(30));
      async.elapse(const Duration(seconds: 40));
      final batched = bodies.where((b) => (b['generationConfig'] as Map)['responseMimeType'] == 'application/json');
      expect(batched, isNotEmpty);
      expect(bodies.length, lessThan(8)); // ~8 clips of speech in fewer requests
      expect(events.whereType<FinalText>().map((f) => f.text), contains('برخه 1'));
    });
  });

  test('a bad key stops it with a clear message', () {
    fakeAsync((async) {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(
            '{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}',
            400);
      });
      final e = GeminiChunkEngine(const GeminiChunkConfig(apiKey: 'KEY'), client: client, clock: () => now);
      e.events.listen(events.add);
      e.start();
      feed(e, async, speechLike(20));
      expect(calls, 1);
      final failed = events.whereType<EngineStatus>().last;
      expect(failed.state, EngineState.failed);
      expect(failed.message, contains('API کیلي'));
    });
  });

  test('with "skip songs", music is not sent', () {
    fakeAsync((async) {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(answer('la la'), 200);
      });
      final e = GeminiChunkEngine(const GeminiChunkConfig(apiKey: 'KEY', transcribeMusic: false),
          client: client, clock: () => now);
      e.start();
      feed(e, async, musicLike(20));
      expect(calls, 0);
    });
  });

  test('cleanModelText', () {
    expect(cleanModelText('"سلام"'), 'سلام');
    expect(cleanModelText('«سلام ملګرو»'), 'سلام ملګرو');
    expect(cleanModelText('```\nسلام\n```'), 'سلام');
    expect(cleanModelText('[music]'), '');
    expect(cleanModelText('No speech'), '');
  });
}

import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_chunk.dart';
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

  test('sends WAV clips with the prompt and shows the text', () {
    fakeAsync((async) {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        expect(req.url.path, '/v1beta/models/gemini-3.5-flash-lite:generateContent');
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
      expect(inline['mimeType'], 'audio/wav');
      expect(utf8.decode(base64Decode(inline['data'] as String).sublist(0, 4)), 'RIFF');
      expect((parts[1] as Map)['text'], contains('mostly speaks Pashto, but write the language actually spoken'));
      expect(jsonEncode(bodies.first['systemInstruction']), contains('Never'));
      // Gemini 3 thinks for seconds unless told not to.
      expect((bodies.first['generationConfig'] as Map)['thinkingConfig'], {'thinkingLevel': 'minimal'});
      final finals = events.whereType<FinalText>().toList();
      expect(finals, isNotEmpty);
      expect(finals.first.text, 'د کابل خبرونه');
      expect(finals.first.latency, isNotNull);
      // Clips after the first carry the previous caption as context.
      if (bodies.length > 1) {
        expect((((bodies[1]['contents'] as List).first['parts'] as List)[1] as Map)['text'],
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

  test('quota errors slow it down and make clips longer', () {
    fakeAsync((async) {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(
            '{"error":{"code":429,"message":"Resource has been exhausted (e.g. check quota).","status":"RESOURCE_EXHAUSTED"}}',
            429);
      });
      final e = GeminiChunkEngine(const GeminiChunkConfig(apiKey: 'KEY'), client: client, clock: () => now);
      e.events.listen(events.add);
      e.start();
      feed(e, async, speechLike(20));
      final status = events.whereType<EngineStatus>().where((s) => s.state == EngineState.reconnecting);
      expect(status, isNotEmpty);
      expect(status.first.message, contains('quota'));
      // Without the back-off there would be one request per ~3.5 s clip.
      expect(calls, lessThan(5));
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

  test('music is not sent', () {
    fakeAsync((async) {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(answer('la la'), 200);
      });
      final e = GeminiChunkEngine(const GeminiChunkConfig(apiKey: 'KEY'), client: client, clock: () => now);
      e.start();
      feed(e, async, musicLike(20));
      expect(calls, 0);
    });
  });

  test('older models get no thinking setting', () {
    expect(const GeminiChunkConfig(apiKey: 'K', model: 'gemini-2.5-flash-lite').thinksByDefault, isFalse);
    expect(const GeminiChunkConfig(apiKey: 'K').thinksByDefault, isTrue);
  });

  test('a quota error waits as long as Google asks, for every channel on the model', () {
    fakeAsync((async) {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(
            jsonEncode({
              'error': {
                'code': 429,
                'message': 'You exceeded your current quota.',
                'status': 'RESOURCE_EXHAUSTED',
                'details': [
                  {'@type': 'type.googleapis.com/google.rpc.QuotaFailure'},
                  {'@type': 'type.googleapis.com/google.rpc.RetryInfo', 'retryDelay': '36s'},
                ],
              },
            }),
            429);
      });
      final pacer = RequestPacer(15, clock: () => now);
      final e = GeminiChunkEngine(const GeminiChunkConfig(apiKey: 'KEY'), client: client, clock: () => now, pacer: pacer);
      e.events.listen(events.add);
      e.start();
      feed(e, async, speechLike(8));
      expect(calls, 1);
      expect(pacer.wait(), greaterThan(const Duration(seconds: 25))); // shared: other channels wait too
      feed(e, async, speechLike(20));
      expect(calls, 1); // nothing for 36 s
      feed(e, async, speechLike(15));
      expect(calls, greaterThan(1));
    });
  });

  test('retryDelayOf reads RetryInfo', () {
    expect(
        retryDelayOf('{"error":{"details":[{"@type":"type.googleapis.com/google.rpc.RetryInfo","retryDelay":"36.5s"}]}}'),
        const Duration(milliseconds: 36500));
    expect(retryDelayOf('{"error":{"message":"x"}}'), isNull);
    expect(retryDelayOf('not json'), isNull);
  });

  test('the pacer keeps to the requests a minute, shared by channels', () {
    var t = DateTime(2026, 12, 22, 9);
    final p = RequestPacer(3, clock: () => t);
    expect([p.tryTake(), p.tryTake(), p.tryTake(), p.tryTake()], [true, true, true, false]);
    expect(p.wait(), const Duration(minutes: 1));
    t = t.add(const Duration(seconds: 61));
    expect(p.tryTake(), isTrue);
    expect(identical(RequestPacer.of('m', 15), RequestPacer.of('m', 15)), isTrue);
  });

  test('cleanModelText', () {
    expect(cleanModelText('"سلام"'), 'سلام');
    expect(cleanModelText('«سلام ملګرو»'), 'سلام ملګرو');
    expect(cleanModelText('```\nسلام\n```'), 'سلام');
    expect(cleanModelText('[music]'), '');
    expect(cleanModelText('No speech'), '');
  });
}

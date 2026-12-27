import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/engines/refiner.dart';

http.Response ok(String text) =>
    http.Response(answer(text), 200, headers: {'content-type': 'application/json; charset=utf-8'});

String answer(String text) => jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text},
            ],
          },
        },
      ],
    });

void main() {
  late DateTime now;
  late Map<int, String?> results;
  late Map<int, String?> models;

  setUp(() {
    now = DateTime(2026, 12, 22, 9);
    results = {};
    models = {};
  });

  RefineJob job(int id, String live, {double seconds = 4}) => RefineJob(
        lineId: id,
        pcm: Int16List((seconds * 16000).round()),
        liveText: live,
        queuedAt: now,
      );

  Refiner refiner(http.Client client, {List<ModelInfo>? list, bool textOnly = false}) => Refiner(
        textOnly: textOnly,
        router: ModelRouter(
          apiKey: 'KEY',
          clock: () => now,
          models: list ??
              const [
                ModelInfo('strong', ModelUse.clip, 1),
                ModelInfo('gemini-transcribe-1', ModelUse.clip, 2, systemPrompt: false, batch: false),
                ModelInfo('light', ModelUse.clip, 3),
              ],
        ),
        onResult: (id, text, model) {
          results[id] = text;
          models[id] = model;
        },
        client: client,
        clock: () => now,
      );

  void elapse(FakeAsync async, Duration d) {
    final end = now.add(d);
    while (now.isBefore(end)) {
      now = now.add(const Duration(milliseconds: 100));
      async.elapse(const Duration(milliseconds: 100));
    }
  }

  test('the text of our own model is corrected without its sound', () {
    fakeAsync((async) {
      final bodies = <String>[];
      final r = refiner(MockClient((req) async {
        bodies.add(utf8.decode(req.bodyBytes));
        return ok(jsonEncode(['نن په کابل کې غونډه وشوه او ډېر خلک راغلل', 'دا یو بل متن دی چې هېچا نه دی ویلی دلته']));
      }), textOnly: true);
      r.add(job(1, 'نن په کابل کی غونډه وشوه او ډیر خلک راغلل', seconds: 0));
      r.add(job(2, 'وزیر وویل چې کار به ژر پیل شي په ټولو ولایتونو کې', seconds: 0));
      elapse(async, const Duration(seconds: 3));
      expect(bodies.first, isNot(contains('inlineData')));
      expect(bodies.first, contains('غونډه'));
      expect(results[1], 'نن په کابل کې غونډه وشوه او ډېر خلک راغلل');
      expect(results[2], isNull, reason: 'another text is not a correction');
      // One line alone is answered as a list too.
      final one = refiner(MockClient((req) async => ok(jsonEncode(['سلام درنو اورېدونکو']))), textOnly: true);
      one.add(job(3, 'سلام درنو اوریدونکو', seconds: 0));
      elapse(async, const Duration(seconds: 3));
      expect(results[3], 'سلام درنو اورېدونکو');
      r.stop();
      one.stop();
    });
  });

  test('lines go together in one request, with the streaming text as each draft', () {
    fakeAsync((async) {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        expect(req.url.path, '/v1beta/models/strong:generateContent');
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return ok(jsonEncode(['د افغانستان ملي راډیو', 'سلام ورورو او خویندو', 'خبرونه اورئ']));
      });
      final r = refiner(client);
      r.add(job(1, 'د افغانستان ملي راډيو'));
      r.add(job(2, 'سلام ورورو او خوېندو'));
      r.add(job(3, 'خبرونه اورئ'));
      elapse(async, const Duration(seconds: 3));
      expect(bodies, hasLength(1));
      final parts = jsonEncode(bodies.single['contents']);
      expect(parts, contains('Draft of clip 2: «سلام ورورو او خوېندو»'));
      expect(jsonEncode(bodies.single['systemInstruction']), contains('check the draft word by word'));
      expect((bodies.single['generationConfig'] as Map)['responseMimeType'], 'application/json');
      expect(results, {1: 'د افغانستان ملي راډیو', 2: 'سلام ورورو او خویندو', 3: 'خبرونه اورئ'});
      expect(models[2], 'strong');
    });
  });

  test('a cut-short or invented answer goes to the next model; speech-only models are not used', () {
    fakeAsync((async) {
      final asked = <String>[];
      final client = MockClient((req) async {
        final model = req.url.pathSegments.last.split(':').first;
        asked.add(model);
        if (model == 'strong') return ok('الله'); // 1 word for 13
        return ok('رب ذوالجلال وايي که خبره پټوئ که ښکاره کوئ الله ته دواړه یو شان دي');
      });
      final r = refiner(client);
      r.add(job(7, 'رب ذوالجلال وای که خبره پټوئی که ښکاره کوی الله تعالی ته دواړه یو شان دی', seconds: 6));
      elapse(async, const Duration(seconds: 5));
      expect(asked, ['strong', 'light']);
      expect(results[7], 'رب ذوالجلال وايي که خبره پټوئ که ښکاره کوئ الله ته دواړه یو شان دي');
      expect(models[7], 'light');
    });
  });

  test('a text in a wrong script is not used', () {
    final r = refiner(MockClient((_) async => http.Response('', 500)));
    final j = job(1, 'زه نن ښار ته ځم او بېرته راځم', seconds: 3);
    expect(r.accept('मैं आज शहर जा रहा हूँ और वापस आऊंगा', j), isNull);
    expect(r.accept('زه نن ښار ته ځم او بیرته راځم', j), 'زه نن ښار ته ځم او بیرته راځم');
    // Urdu letters are fixed, not refused.
    expect(r.accept('زه نن ښار تہ ځم او بیرته راځم', j), 'زه نن ښار ته ځم او بیرته راځم');
    // Another transcript altogether is not a correction.
    expect(r.accept('د هېواد په شمال کې باران وشو او سړکونه بند شول', j), isNull);
  });

  test('invented text is not used; an unheard line takes the words heard in its audio', () {
    final r = refiner(MockClient((_) async => http.Response('', 500)));
    final j = job(1, 'زه نن ښار ته ځم او بېرته راځم', seconds: 3);
    expect(r.accept('*`Step 1: `dp` = min cost to reach `(i, j)`*', j), isNull);
    final pashtoOnly = Refiner(
      router: ModelRouter(apiKey: 'KEY', clock: () => now, models: const [ModelInfo('strong', ModelUse.clip, 1)]),
      onResult: (_, _, _) {},
      latinOk: false,
    );
    expect(pashtoOnly.accept('Thank you for watching our channel', j), isNull);
    // A draft that is only an unheard mark has no words to keep.
    expect(r.accept('زه نن ښار ته ځم', job(2, '…', seconds: 3)), 'زه نن ښار ته ځم');
  });

  test('every model resting: the line keeps its streaming text after a while', () {
    fakeAsync((async) {
      final client = MockClient((req) async => http.Response(
          '{"error":{"code":429,"message":"You exceeded your current quota, limit: 20","status":"RESOURCE_EXHAUSTED",'
          '"details":[{"@type":"type.googleapis.com/google.rpc.QuotaFailure","violations":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel-FreeTier"}]}]}}',
          429));
      final r = refiner(client);
      r.add(job(4, 'دا یوه ازمېښتي کرښه ده چې باید وساتل شي'));
      elapse(async, const Duration(seconds: 70));
      expect(results.containsKey(4), isTrue);
      expect(results[4], isNull); // kept
      expect(r.requests, 2); // strong and light once each, then both rest
    });
  });

  test('stop keeps the streaming text of waiting lines', () {
    fakeAsync((async) {
      final r = refiner(MockClient((_) async => ok('x')));
      r.add(job(9, 'یوه کرښه'));
      r.stop();
      expect(results, {9: null});
    });
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/engines/model_router.dart';

String quotaError({required String quotaId, int limit = 20, String? retry}) => jsonEncode({
      'error': {
        'code': 429,
        'message': 'You exceeded your current quota. Quota exceeded for metric: '
            'generativelanguage.googleapis.com/generate_content_free_tier_requests, limit: $limit, model: m',
        'status': 'RESOURCE_EXHAUSTED',
        'details': [
          {
            '@type': 'type.googleapis.com/google.rpc.QuotaFailure',
            'violations': [
              {'quotaId': quotaId},
            ],
          },
          if (retry != null) {'@type': 'type.googleapis.com/google.rpc.RetryInfo', 'retryDelay': retry},
        ],
      },
    });

void main() {
  late DateTime now;
  const models = [
    ModelInfo('best', ModelUse.clip, 1),
    ModelInfo('good', ModelUse.clip, 2),
    ModelInfo('light', ModelUse.clip, 3),
    ModelInfo('live-a', ModelUse.live, 1),
    ModelInfo('live-b', ModelUse.live, 2),
  ];

  setUp(() => now = DateTime.utc(2026, 12, 22, 15)); // 07:00 in California

  ModelRouter router({RouterStore? store, http.Client? client}) =>
      ModelRouter(apiKey: 'KEY', clock: () => now, models: models, store: store, client: client);

  test('the best model first; the next one while it rests; the best again when it is back', () {
    final r = router();
    expect(r.pick(ModelUse.clip)?.name, 'best');
    r.failed('best', ModelFailure.fromHttp(429, quotaError(quotaId: 'GenerateRequestsPerMinutePerProjectPerModel-FreeTier', retry: '30s'))!);
    expect(r.pick(ModelUse.clip)?.name, 'good');
    expect(r.status(ModelUse.clip).first.reason, RestReason.perMinute);
    now = now.add(const Duration(seconds: 31));
    expect(r.pick(ModelUse.clip)?.name, 'best');
  });

  test('a used-up day rests the model until midnight in California', () {
    final r = router();
    final f = ModelFailure.fromHttp(429, quotaError(quotaId: 'GenerateRequestsPerDayPerProjectPerModel-FreeTier'))!;
    expect(f.reason, RestReason.perDay);
    r.failed('best', f);
    final until = r.status(ModelUse.clip).first.restingUntil!;
    expect(until.toUtc(), DateTime.utc(2026, 12, 23, 8)); // midnight PST
    now = DateTime.utc(2026, 12, 23, 7, 59);
    expect(r.pick(ModelUse.clip)?.name, 'good');
    now = DateTime.utc(2026, 12, 23, 8, 0, 1);
    expect(r.pick(ModelUse.clip)?.name, 'best');
  });

  test('reads every kind of failure', () {
    expect(ModelFailure.fromHttp(429, quotaError(quotaId: 'GenerateRequestsPerDayPerProjectPerModel-FreeTier', limit: 0))!.reason,
        RestReason.notInPlan);
    expect(ModelFailure.fromHttp(404, '{"error":{"message":"This model models/x is no longer available to new users."}}')!.reason,
        RestReason.removed);
    expect(ModelFailure.fromHttp(503, '{"error":{"message":"This model is currently experiencing high demand."}}')!.reason,
        RestReason.overloaded);
    final dev = ModelFailure.fromHttp(400, '{"error":{"message":"Developer instruction is not enabled for this model."}}')!;
    expect(dev.noSystemPrompt, isTrue);
    expect(ModelFailure.fromHttp(400, '{"error":{"message":"API key not valid."}}'), isNull);
    expect(retryDelayIn('{"error":{"details":[{"@type":"type.googleapis.com/google.rpc.RetryInfo","retryDelay":"36.5s"}]}}'),
        const Duration(milliseconds: 36500));
    expect(retryDelayIn('not json'), isNull);
  });

  test('a model that refuses the system prompt gets the rules as text, without resting', () {
    final r = router();
    r.failed('best', ModelFailure.fromHttp(400, '{"error":{"message":"Developer instruction is not enabled for this model."}}')!);
    expect(r.info('best')!.systemPrompt, isFalse);
    expect(r.status(ModelUse.clip).first.ready, isTrue);
  });

  test('learns the requests a minute from a quota error', () {
    final r = router();
    for (var i = 0; i < 6; i++) {
      expect(r.pick(ModelUse.clip, where: (m) => m.name == 'best')?.name, 'best');
    }
    r.failed('best', ModelFailure.fromHttp(429, quotaError(quotaId: 'GenerateRequestsPerMinutePerProjectPerModel-FreeTier', retry: '20s'))!);
    now = now.add(const Duration(minutes: 2));
    var n = 0;
    while (r.pick(ModelUse.clip, where: (m) => m.name == 'best') != null) {
      n++;
    }
    expect(n, 5); // six went out, the sixth was refused
  });

  test('channels nobody watches leave requests for the one being watched', () {
    final r = router();
    var spare = 0;
    while (r.pick(ModelUse.clip, where: (m) => m.name == 'best', spare: 2) != null) {
      spare++;
    }
    expect(r.pick(ModelUse.clip, where: (m) => m.name == 'best'), isNotNull);
    expect(spare, 8); // of the 10 a minute it starts with
  });

  test('overload backs off, and three bad answers in a row rest a model', () {
    final r = router();
    r.failed('best', const ModelFailure(RestReason.overloaded));
    expect(r.status(ModelUse.clip).first.restingUntil, now.add(const Duration(seconds: 20)));
    r.wakeAll();
    r.failed('good', const ModelFailure(RestReason.failing));
    r.failed('good', const ModelFailure(RestReason.failing));
    expect(r.status(ModelUse.clip)[1].ready, isTrue);
    r.failed('good', const ModelFailure(RestReason.failing));
    expect(r.status(ModelUse.clip)[1].ready, isFalse);
  });

  test('every model resting: none picked, and the wait until the first is back', () {
    final r = router();
    for (final m in ['best', 'good', 'light']) {
      r.failed(m, const ModelFailure(RestReason.perMinute, retryAfter: Duration(seconds: 40)));
    }
    expect(r.pick(ModelUse.clip), isNull);
    expect(r.untilReady(ModelUse.clip), const Duration(seconds: 40));
    expect(r.pick(ModelUse.live)?.name, 'live-a');
  });

  test('rests and learned limits are kept between runs', () {
    final store = MemoryRouterStore();
    final a = router(store: store);
    a.failed('best', ModelFailure.fromHttp(429, quotaError(quotaId: 'GenerateRequestsPerDayPerProjectPerModel-FreeTier'))!);
    a.saveNow();
    final b = router(store: store);
    expect(b.pick(ModelUse.clip)?.name, 'good');
    expect(b.status(ModelUse.clip).first.reason, RestReason.perDay);
  });

  test('finds new models and drops the ones the key cannot see', () async {
    final client = MockClient((req) async {
      expect(req.url.path, '/v1beta/models');
      return http.Response(
          jsonEncode({
            'models': [
              {'name': 'models/best', 'supportedGenerationMethods': ['generateContent']},
              {'name': 'models/light', 'supportedGenerationMethods': ['generateContent']},
              {'name': 'models/gemini-9-flash', 'supportedGenerationMethods': ['generateContent', 'countTokens']},
              {'name': 'models/gemini-9-flash-image', 'supportedGenerationMethods': ['generateContent']},
              {'name': 'models/gemini-9-pro-tts', 'supportedGenerationMethods': ['generateContent']},
              {'name': 'models/gemini-transcribe-live-9', 'supportedGenerationMethods': ['bidiGenerateContent']},
              {'name': 'models/live-a', 'supportedGenerationMethods': ['bidiGenerateContent']},
              {'name': 'models/text-embedding-9', 'supportedGenerationMethods': ['embedContent']},
            ],
          }),
          200);
    });
    final r = router(client: client);
    await r.discover();
    expect(r.models(ModelUse.clip).map((m) => m.name), ['best', 'light', 'gemini-9-flash']);
    expect(r.models(ModelUse.live).map((m) => m.name), ['live-a', 'gemini-transcribe-live-9']);
  });

  test('quota day and reset follow California time, summer and winter', () {
    expect(quotaDay(DateTime.utc(2026, 12, 22, 7, 59)), '2026-12-21');
    expect(quotaDay(DateTime.utc(2026, 12, 22, 8, 1)), '2026-12-22');
    expect(untilQuotaReset(DateTime.utc(2026, 12, 22, 15)), const Duration(hours: 17));
    // Summer (PDT, UTC-7).
    expect(untilQuotaReset(DateTime.utc(2026, 7, 1, 6)), const Duration(hours: 1));
    expect(quotaDay(DateTime.utc(2026, 7, 1, 6, 59)), '2026-06-30');
  });

  test('one router per key', () {
    expect(identical(ModelRouter.forKey('a'), ModelRouter.forKey('a')), isTrue);
    expect(identical(ModelRouter.forKey('a'), ModelRouter.forKey('b')), isFalse);
    expect(keyHash('secret'), isNot(contains('secret')));
  });
}

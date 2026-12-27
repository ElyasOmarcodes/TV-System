import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/capture/capture_api.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_live.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/engines/refiner.dart';
import 'package:tv_system/captions/engines/second_ear.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/session.dart';
import 'package:tv_system/captions/types.dart';

import 'fakes.dart';
import 'second_ear_test.dart' show answer;
import 'signals.dart';

void main() {
  late DateTime now;
  late List<String> opened;
  late List<StreamController<CaptureEvent>> captures;
  late FakeEngine engine;

  setUp(() {
    now = DateTime(2026, 12, 22, 9);
    opened = [];
    captures = [];
    engine = FakeEngine();
  });

  CaptionSession session({bool audible = false, Duration lead = Duration.zero, List<String>? urls}) =>
      CaptionSession(
        target: CaptionTarget(id: 'r1', name: 'Radio', urls: urls ?? ['http://a/1']),
        engine: () => engine,
        audible: audible,
        lead: lead,
        capture: (url, {userAgent}) {
          opened.add(url);
          final c = StreamController<CaptureEvent>();
          captures.add(c);
          return c.stream;
        },
        clock: () => now,
      );

  void elapse(FakeAsync async, Duration d) {
    final end = now.add(d);
    while (now.isBefore(end)) {
      now = now.add(const Duration(milliseconds: 50));
      async.elapse(const Duration(milliseconds: 50));
    }
  }

  void push(int n) {
    final pcm = blocks(speechLike(n / 10));
    for (final b in pcm) {
      captures.last.add(CapturePcm(Int16List.fromList(b)));
    }
  }

  test('the heard channel is paced at real-time speed', () {
    fakeAsync((async) {
      final s = session(audible: true, lead: const Duration(milliseconds: 300));
      s.start();
      async.flushMicrotasks();
      push(100); // a 10 s burst, like the first HLS segments
      async.flushMicrotasks();
      elapse(async, const Duration(seconds: 2));
      // 2 s of real time + 0.3 s lead ≈ 23 blocks, not 100.
      expect(engine.blocks.length, inInclusiveRange(21, 25));
      expect(s.state, SessionState.listening);
      elapse(async, const Duration(seconds: 3));
      expect(engine.blocks.length, inInclusiveRange(51, 55));
    });
  });

  test('the places of the words reach the line, also when a word is spelled anew', () {
    fakeAsync((async) {
      final s = session();
      s.start();
      async.flushMicrotasks();
      push(100);
      async.flushMicrotasks();
      elapse(async, const Duration(milliseconds: 100));
      expect(engine.blocks.last.ahead, isNull);
      const t = kSampleRate;
      engine.emit(const FinalText('سلام درنو اورېدونکو ښه راغلاست.', from: t, to: 6 * t, times: [t, 2 * t, 3 * t, 4 * t, 5 * t]));
      async.flushMicrotasks();
      final line = s.captions.lines.single;
      expect(line.times, hasLength(line.text.split(' ').length));
      expect(line.times!.first, t);
      expect(line.times!.last, 5 * t);
      s.stop();
      async.flushMicrotasks();
    });
  });

  test('a line of our own model, which comes without sound, goes to the text model', () {
    fakeAsync((async) {
      final asked = <String>[];
      final s = CaptionSession(
        target: const CaptionTarget(id: 'r1', name: 'Radio', urls: ['http://a/1']),
        engine: () => engine,
        audible: true,
        refiner: (onResult) => Refiner(
          router: ModelRouter(apiKey: 'k', clock: () => now, models: const [ModelInfo('m', ModelUse.clip, 1)]),
          textOnly: true,
          onResult: onResult,
          clock: () => now,
          client: MockClient((r) async {
            asked.add(r.body);
            final said = jsonEncode(['نن په کابل کې لویه غونډه وشوه.']);
            return http.Response.bytes(utf8.encode(jsonEncode({'candidates': [{'content': {'parts': [{'text': said}]}}]})), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }),
        ),
        capture: (url, {userAgent}) {
          final c = StreamController<CaptureEvent>();
          captures.add(c);
          return c.stream;
        },
        clock: () => now,
      );
      s.start();
      async.flushMicrotasks();
      push(100);
      elapse(async, const Duration(seconds: 1));
      const t = kSampleRate;
      engine.emit(const FinalText('نن په کابل کی لویه غونډا وشوه.', from: t, to: 6 * t, times: [t, 2 * t, 3 * t, 4 * t, 5 * t, 5 * t]));
      elapse(async, const Duration(seconds: 12));
      expect(asked, hasLength(1));
      expect(s.captions.lines.first.text, 'نن په کابل کې لویه غونډه وشوه.');
      expect(s.checked, 1);
      s.stop();
      async.flushMicrotasks();
    });
  });

  test('a channel that is only read gets its audio at once', () {
    fakeAsync((async) {
      final s = session();
      s.start();
      async.flushMicrotasks();
      push(100);
      async.flushMicrotasks();
      elapse(async, const Duration(milliseconds: 100));
      expect(engine.blocks.length, 100);
      // Audio clock is continuous.
      expect(engine.blocks.last.startSample, 99 * kBlockSamples);
    });
  });

  test('with a shared stream, the engine works ahead of the ear, never twice', () {
    fakeAsync((async) {
      final route = FakeRoute();
      double? askedFrom;
      final s = CaptionSession(
        target: CaptionTarget(id: 'r1', name: 'Radio', urls: const ['http://a/1']),
        engine: () => engine,
        audible: true,
        lead: const Duration(seconds: 1),
        router: (url, {from}) async {
          askedFrom = from?.call();
          return route;
        },
        capture: (url, {userAgent}) {
          opened.add(url);
          final c = StreamController<CaptureEvent>();
          captures.add(c);
          return c.stream;
        },
        clock: () => now,
      );
      s.start();
      async.flushMicrotasks();
      expect(askedFrom, isNull);
      expect(opened, ['http://127.0.0.1/x']);
      // The capture begins at 96 s; the player is at 100 s.
      route.origin = 96;
      route.heard = 100;
      captures.last.add(const CaptureStatus(CaptureState.opening));
      push(120);
      async.flushMicrotasks();
      elapse(async, const Duration(milliseconds: 100));
      // Everything that is there from what is heard now on (8 s).
      expect(engine.blocks.length, inInclusiveRange(79, 81));
      expect(engine.blocks.first.streamTime, closeTo(100, 0.11));
      // The engine knows how much time it has for each of them.
      expect(engine.blocks.first.ahead, closeTo(0, 0.11));
      expect(engine.blocks.last.ahead, closeTo(8, 0.21));
      // The player is paused: at most 40 s are written in advance.
      push(400);
      async.flushMicrotasks();
      elapse(async, const Duration(seconds: 3));
      expect(engine.blocks.last.streamTime, closeTo(140, 0.15));
      // The capture is opened again and repeats 2 s: they are not sent twice.
      captures.last.add(const CaptureStatus(CaptureState.opening));
      route.origin = 146;
      route.heard = 120;
      push(200);
      async.flushMicrotasks();
      elapse(async, const Duration(milliseconds: 100));
      final times = [for (final b in engine.blocks) b.streamTime!];
      for (var i = 1; i < times.length; i++) {
        expect(times[i] - times[i - 1], closeTo(0.1, 0.02));
      }
      expect(times.last, closeTo(160, 0.15));
      s.stop();
      async.flushMicrotasks();
      expect(route.closed, isTrue);
    });
  });

  test('a paused player holds the audio', () {
    fakeAsync((async) {
      final s = session(audible: true);
      s.start();
      async.flushMicrotasks();
      push(60);
      async.flushMicrotasks();
      elapse(async, const Duration(seconds: 1));
      final before = engine.blocks.length;
      s.playbackPaused = true;
      elapse(async, const Duration(seconds: 2));
      expect(engine.blocks.length, before);
      s.playbackPaused = false;
      elapse(async, const Duration(seconds: 1));
      expect(engine.blocks.length, inInclusiveRange(before + 9, before + 11));
    });
  });

  test('a source that keeps failing is replaced by the next one', () {
    fakeAsync((async) {
      final s = session(urls: ['http://a/1', 'http://b/2']);
      s.start();
      async.flushMicrotasks();
      for (var i = 0; i < 3; i++) {
        captures.last.add(const CaptureStatus(CaptureState.retrying, 'HTTP error 404'));
        async.flushMicrotasks();
      }
      expect(opened, ['http://a/1', 'http://b/2']);
      expect(s.url, 'http://b/2');
      expect(s.state, SessionState.reconnecting);
    });
  });

  test('engine text reaches the captions; a failed engine shows why', () {
    fakeAsync((async) {
      final s = session();
      var notified = 0;
      s.addListener(() => notified++);
      s.start();
      async.flushMicrotasks();
      engine.emit(const InterimText('سلام'));
      async.flushMicrotasks();
      expect(s.captions.interim, 'سلام');
      engine.emit(const FinalText('سلام ملګرو.'));
      async.flushMicrotasks();
      expect(s.captions.open, 'سلام ملګرو.');
      engine.emit(const EngineStatus(EngineState.failed, 'API کیلي سمه نه ده'));
      async.flushMicrotasks();
      expect(s.state, SessionState.error);
      expect(s.message, 'API کیلي سمه نه ده');
      expect(notified, greaterThan(0));
      var done = false;
      s.stop().then((_) => done = true, onError: (Object e, StackTrace st) {
        // ignore: avoid_print
        print('stop failed: $e\n$st');
      });
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 1));
      expect(done, isTrue);
      expect(engine.stopped, isTrue);
      expect(s.state, SessionState.stopped);
    });
  });

  test('engine choice: every language streams; clips when asked; no vocabulary for Live', () {
    const s = EngineSettings(apiKey: 'k');
    for (final langs in const [['ps'], ['fa'], ['ps', 'fa'], <String>[]]) {
      expect(engineFor(CaptionTarget(id: 'a', name: 'a', urls: const [], langs: langs), s), EngineMode.live);
    }
    expect(
        engineFor(const CaptionTarget(id: 'd', name: 'd', urls: [], langs: ['ps']),
            const EngineSettings(apiKey: 'k', mode: EngineMode.clips)),
        EngineMode.clips);
    // Afghan channels switch between Pashto and Dari: both are hinted
    // (without a hint the model took Pashto for Urdu); never English.
    expect(liveLanguageCodes(['fa']), ['ps-AF', 'fa-AF']);
    expect(liveLanguageCodes(['ps']), ['ps-AF', 'fa-AF']);
    expect(liveLanguageCodes(['ps', 'en']), ['ps-AF', 'fa-AF']);
    expect(liveLanguageCodes(['en']), ['en-US']);
    expect(liveLanguageCodes(['en', 'ar']), isEmpty);
    final live = buildEngine(const CaptionTarget(id: 'r', name: 'RTA', urls: [], langs: ['ps']),
        const EngineSettings(apiKey: 'k')) as GeminiLiveEngine;
    expect(live.config.vocabulary, isEmpty);
    expect(live.config.manualTurns, isTrue);
    expect(live.config.transcribeMusic, isTrue);
    expect(live.config.afghan, isTrue);
    expect(live.config.setup.toString(), contains('ps-AF'));
    final quiet = buildEngine(const CaptionTarget(id: 'r', name: 'RTA', urls: [], langs: ['ps']),
        const EngineSettings(apiKey: 'k', skipSongs: true)) as GeminiLiveEngine;
    expect(quiet.config.transcribeMusic, isFalse);
    // Lines are checked in the accurate mode only.
    void ignore(int id, String? t, String? m) {}
    const t = CaptionTarget(id: 'r', name: 'RTA', urls: [], langs: ['ps']);
    expect(buildRefiner(t, const EngineSettings(apiKey: 'k'), ignore), isNotNull);
    expect(buildRefiner(t, const EngineSettings(apiKey: 'k', mode: EngineMode.live), ignore), isNull);
    expect(buildRefiner(t, const EngineSettings(apiKey: 'k', mode: EngineMode.clips), ignore), isNull);
    // Our own model's text is corrected without its sound, when there is a key.
    const own = EngineSettings(apiKey: '', writer: CaptionWriter.sammaa, server: 's', textModel: TextModel.gemini);
    expect(own.proofreads, isFalse);
    expect(buildRefiner(t, own, ignore), isNull);
    expect(buildRefiner(t, const EngineSettings(apiKey: 'k', writer: CaptionWriter.sammaa, server: 's'), ignore), isNull);
  });

  group('with the second ear', () {
    late List<int> asked;
    late List<String> answers;
    late ModelRouter router;

    CaptionSession twice() => CaptionSession(
          target: CaptionTarget(id: 'r1', name: 'Radio', urls: const ['http://a/1'], langs: const ['ps', 'fa']),
          engine: () => engine,
          ear: (s) => SecondEar(
            router: router,
            recent: s.recent,
            first: s.firstEar,
            clock: () => now,
            onHeard: s.onHeard,
            onMissed: s.onMissed,
            client: MockClient((r) async {
              asked.add(r.bodyBytes.length);
              return answers.isEmpty
                  ? http.Response('{"error":{"code":500}}', 500)
                  : http.Response(answers.removeAt(0), 200, headers: {'content-type': 'application/json; charset=utf-8'});
            }),
          ),
          capture: (url, {userAgent}) {
            final c = StreamController<CaptureEvent>();
            captures.add(c);
            return c.stream;
          },
          clock: () => now,
        );

    setUp(() {
      asked = [];
      answers = [];
      router = ModelRouter(apiKey: 'K', clock: () => now, models: const [ModelInfo('ear', ModelUse.ear, 1)]);
    });

    List<(String, double, double)> words(String t, double from, double step) =>
        [for (final (i, w) in t.split(' ').indexed) (w, from + i * step, from + i * step + step * 0.8)];

    test('what it hears stands in place of the live text; what the live text missed is written', () {
      fakeAsync((async) {
        final s = twice();
        s.start();
        async.flushMicrotasks();
        expect(s.hearsTwice, isTrue);
        push(400);
        async.flushMicrotasks();
        elapse(async, const Duration(milliseconds: 200));
        engine.emit(const FinalText('سلام درنو اورېدونکو غلط لیکل.', from: 0, to: 5 * kSampleRate));
        elapse(async, const Duration(milliseconds: 200));
        expect(s.captions.lines.single.state, TextState.checking);
        expect(s.checking, 1);
        answers = [
          answer([
            ('spk:0', words('سلام درنو اورېدونکو سم لیکل.', 0.5, 0.9)),
            ('spk:0', words('دا پوښتنه لومړي غوږ بیخي ونه لیکله.', 12, 1.2)),
          ]),
        ];
        // Nobody listens to this channel: it waits for a long passage.
        push(1200);
        async.flushMicrotasks();
        elapse(async, const Duration(seconds: 2));
        expect(asked, hasLength(1));
        final said = [for (final l in s.captions.lines) if (l.kind == LineKind.speech) l];
        expect(said.map((l) => l.text), ['سلام درنو اورېدونکو سم لیکل.', 'دا پوښتنه لومړي غوږ بیخي ونه لیکله.']);
        expect(said.every((l) => l.state == TextState.verified && l.speaker != null && l.times != null), isTrue);
        expect(s.checking, 0);
        s.stop();
        async.flushMicrotasks();
      });
    });

    test('without requests left the live text is finished at once', () {
      fakeAsync((async) {
        final s = twice();
        s.start();
        async.flushMicrotasks();
        push(100);
        async.flushMicrotasks();
        elapse(async, const Duration(milliseconds: 200));
        engine.emit(const FinalText('دا جمله یوازې لومړي غوږ واورېدله.', from: 0, to: 5 * kSampleRate));
        elapse(async, const Duration(milliseconds: 200));
        expect(s.captions.lines.single.state, TextState.checking);
        router.failed('ear', const ModelFailure(RestReason.perDay));
        elapse(async, const Duration(seconds: 2));
        expect(s.hearsTwice, isFalse);
        expect(asked, isEmpty);
        expect(s.captions.lines.single.state, isNot(TextState.checking));
        s.stop();
        async.flushMicrotasks();
      });
    });
  });
}

class FakeRoute implements AudioRoute {
  @override
  Future<(Uint8List, String)?> clip(double from, double to) async => null;

  @override
  String get url => 'http://127.0.0.1/x';
  @override
  double? origin;
  @override
  double? heard;
  bool closed = false;
  @override
  void close() => closed = true;
}

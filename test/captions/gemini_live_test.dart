import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_live.dart';
import 'package:tv_system/captions/types.dart';

import 'fakes.dart';

void main() {
  late List<FakeSocket> sockets;
  late List<EngineEvent> events;
  late DateTime now;

  GeminiLiveEngine engine({GeminiLiveConfig? config}) {
    final e = GeminiLiveEngine(
      config ?? const GeminiLiveConfig(apiKey: 'KEY'),
      connect: (uri) async {
        final s = FakeSocket();
        sockets.add(s);
        return s;
      },
      clock: () => now,
    );
    e.events.listen(events.add);
    return e;
  }

  setUp(() {
    sockets = [];
    events = [];
    now = DateTime(2026, 12, 22, 9);
  });

  /// Opens the engine's link with one quiet block and completes setup.
  FakeSocket open(GeminiLiveEngine e, FakeAsync async) {
    e.add(block(-1, voiced: false, at: now));
    async.flushMicrotasks();
    final s = sockets.last..server({'setupComplete': {}});
    async.flushMicrotasks();
    return s;
  }

  /// Feeds [d] of audio in 100 ms blocks, moving the clock and timers.
  void feed(GeminiLiveEngine e, FakeAsync async, Duration d,
      {bool voiced = true, AudioScene scene = AudioScene.speech}) {
    final end = now.add(d);
    var i = 0;
    while (now.isBefore(end)) {
      e.add(block(i++, voiced: voiced, at: now, scene: scene));
      now = now.add(kBlockDuration);
      async.elapse(kBlockDuration);
    }
  }

  test('connects with the first audio; turns from the app; audio before setupComplete is kept', () {
    fakeAsync((async) {
      final e = engine(
          config: const GeminiLiveConfig(apiKey: 'KEY', languageCodes: ['en-US'], vocabulary: ['Kabul']));
      e.start();
      async.flushMicrotasks();
      expect(sockets, isEmpty); // no audio yet: no session
      for (var i = 0; i < 5; i++) {
        e.add(block(i, at: now));
      }
      async.flushMicrotasks();
      final s = sockets.single;
      expect(s.kinds, ['setup']);
      expect(s.setup!['model'], 'models/gemini-transcribe-live-1');
      final t = s.setup!['inputAudioTranscription'] as Map<String, dynamic>;
      expect(t['languageCodes'], ['en-US']);
      expect(t['customVocabulary'], ['Kabul']);
      expect(t['mode'], 'VERBATIM');
      expect(s.setup!['realtimeInputConfig'], {
        'automaticActivityDetection': {'disabled': true},
      });
      s.server({'setupComplete': {}});
      async.flushMicrotasks();
      expect(s.kinds, ['setup', 'activityStart', 'audio', 'audio', 'audio', 'audio', 'audio']);
      e.add(block(5, at: now));
      expect(s.audioCount, 6);
      expect(base64Decode(s.lastAudio!).length, 3200);
      expect(events.whereType<EngineStatus>().map((x) => x.state), contains(EngineState.ready));
    });
  });

  test('interim and final text', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      e.add(block(0, at: now));
      now = now.add(const Duration(milliseconds: 100));
      e.add(block(1, voiced: false, at: now)); // speech ends here
      now = now.add(const Duration(milliseconds: 700));
      s.server({
        'serverContent': {
          'interimInputTranscription': {'text': 'د کابل'},
        },
      });
      s.server({
        'serverContent': {
          'inputTranscription': {'text': ' د کابل هوا ', 'languageCode': 'ps'},
        },
      });
      async.flushMicrotasks();
      expect(events.whereType<InterimText>().single.text, 'د کابل');
      final f = events.whereType<FinalText>().single;
      expect(f.text, 'د کابل هوا');
      expect(f.lang, 'ps');
      expect(f.latency, const Duration(milliseconds: 700));
    });
  });

  test('a turn is cut at a pause; audio is held until the server is done, then sent', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(milliseconds: 3500)); // speech
      expect(s.kinds.where((k) => k == 'activityStart').length, 1);
      expect(s.kinds, isNot(contains('activityEnd')));
      feed(e, async, const Duration(milliseconds: 300), voiced: false); // a short pause
      expect(s.kinds.last, 'activityEnd');
      expect(e.turns, 1);
      final cut = s.kinds.length;
      feed(e, async, const Duration(milliseconds: 400)); // the next words, held
      expect(s.kinds.length, cut);
      s.server({
        'serverContent': {
          'inputTranscription': {'text': 'سلام ملګرو', 'languageCode': 'ps'},
        },
      });
      s.server({
        'serverContent': {'generationComplete': true},
      });
      async.flushMicrotasks();
      expect(s.kinds.sublist(cut), ['activityStart', 'audio', 'audio', 'audio', 'audio']);
      final f = events.whereType<FinalText>().single;
      expect(f.text, 'سلام ملګرو');
      // From the end of speech (the first quiet block) to the text.
      expect(f.latency, const Duration(milliseconds: 700));
    });
  });

  test('continuous speech is cut at the latest after 14 s; no answer: go on after 2.5 s', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 14));
      expect(s.kinds.last, 'activityEnd');
      final cut = s.kinds.length;
      feed(e, async, const Duration(seconds: 3));
      expect(s.kinds[cut], 'activityStart'); // the server stayed silent
      expect(s.audioCount, greaterThan(150));
    });
  });

  test('silence ends the turn; no audio between turns but a keep-alive', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 1));
      feed(e, async, const Duration(seconds: 1), voiced: false);
      expect(s.kinds.last, 'activityEnd'); // 1 s of silence, before minTurn
      s.server({
        'serverContent': {'generationComplete': true},
      });
      async.flushMicrotasks();
      final audio = s.audioCount;
      feed(e, async, const Duration(seconds: 30), voiced: false);
      expect(s.audioCount, audio + 2); // one block every 15 s
      expect(s.kinds.where((k) => k == 'activityStart').length, 1);
    });
  });

  test('music opens no turn unless asked', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 20), scene: AudioScene.music);
      expect(s.kinds, isNot(contains('activityStart')));
      expect(s.audioCount, 1); // the keep-alive
      feed(e, async, const Duration(seconds: 1));
      expect(s.kinds, contains('activityStart')); // someone talks

      final m = engine(config: const GeminiLiveConfig(apiKey: 'KEY', transcribeMusic: true));
      m.start();
      final s2 = open(m, async);
      feed(m, async, const Duration(seconds: 1), scene: AudioScene.music);
      expect(s2.kinds, contains('activityStart'));
    });
  });

  test('music in the middle of a turn ends it', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 1));
      feed(e, async, const Duration(milliseconds: 100), scene: AudioScene.music);
      expect(s.kinds.last, 'activityEnd');
    });
  });

  test('a bad key stops it without retrying', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      e.add(block(0, at: now));
      async.flushMicrotasks();
      sockets.single.serverClose(1007, 'API key not valid. Please pass a valid API key.');
      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 2));
      e.add(block(1, at: now));
      async.flushMicrotasks();
      expect(sockets.length, 1);
      final failed = events.whereType<EngineStatus>().last;
      expect(failed.state, EngineState.failed);
      expect(failed.message, contains('API کیلي'));
    });
  });

  test('a key Google blocked as leaked stops it, saying so', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      e.add(block(0, at: now));
      async.flushMicrotasks();
      sockets.single.serverClose(1008, 'Your API key was reported as leaked. Please use another API key.');
      async.flushMicrotasks();
      final failed = events.whereType<EngineStatus>().last;
      expect(failed.state, EngineState.failed);
      expect(failed.message, contains('نوې کیلي'));
    });
  });

  test('a minute without audio closes the session: not an error; audio opens a new one', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      open(e, async);
      sockets.first.serverClose(1008, 'The operation was aborted.');
      async.flushMicrotasks();
      expect(events.whereType<EngineStatus>().last.state, EngineState.reconnecting);
      now = now.add(const Duration(seconds: 30)); // no audio meanwhile
      async.elapse(const Duration(seconds: 5));
      expect(sockets.length, 1); // nothing to send: no new session yet
      e.add(block(0, at: now));
      async.flushMicrotasks();
      expect(sockets.length, 2);
      sockets[1].server({'setupComplete': {}});
      async.flushMicrotasks();
      expect(sockets[1].kinds, ['setup', 'activityStart', 'audio']);
    });
  });

  test('a dropped connection comes back, and no audio is lost (the unanswered turn too)', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      open(e, async);
      e.add(block(0, at: now)); // a turn starts
      sockets.first.serverClose(1011, 'Internal error encountered.');
      async.flushMicrotasks();
      expect(events.whereType<EngineStatus>().last.state, EngineState.reconnecting);
      for (var i = 1; i <= 8; i++) {
        e.add(block(i, at: now)); // said while reconnecting
      }
      async.elapse(const Duration(seconds: 1));
      expect(sockets.length, 2);
      sockets[1].server({'setupComplete': {}});
      async.flushMicrotasks();
      // The quiet block before the turn, the turn's first block, and the 8 since.
      expect(sockets[1].kinds.take(2), ['setup', 'activityStart']);
      expect(sockets[1].audioCount, 10);
    });
  });

  test('a model that refuses turns from the app gets the server\'s pause detection', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      open(e, async);
      sockets.first.serverClose(1007, 'Invalid JSON payload received. Unknown name "activityStart" at realtime_input.');
      async.flushMicrotasks();
      expect(events.whereType<EngineStatus>().last.state, EngineState.reconnecting);
      async.elapse(const Duration(seconds: 1));
      expect(sockets.length, 2);
      final detection = (sockets[1].setup!['realtimeInputConfig'] as Map<String, dynamic>)
          ['automaticActivityDetection'] as Map<String, dynamic>;
      expect(detection['silenceDurationMs'], 300);
      sockets[1].server({'setupComplete': {}});
      async.flushMicrotasks();
      e.add(block(0, at: now));
      expect(sockets[1].kinds, isNot(contains('activityStart')));
      expect(sockets[1].audioCount, greaterThan(0));
    });
  });

  test('a new session takes over before 10 minutes, between turns', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      open(e, async);
      feed(e, async, const Duration(minutes: 8, seconds: 5));
      expect(sockets.length, 1);
      feed(e, async, const Duration(seconds: 10)); // 8:15: the spare connects early
      expect(sockets.length, 2);
      sockets[1].server({'setupComplete': {}});
      async.flushMicrotasks();
      feed(e, async, const Duration(seconds: 14)); // before 8:30: no switch
      expect(sockets[1].audioCount, 0);
      feed(e, async, const Duration(seconds: 20)); // the next break between turns
      expect(sockets[1].kinds, contains('activityStart'));
      expect(sockets[1].audioCount, greaterThan(0));
      async.elapse(const Duration(seconds: 6));
      expect(sockets.first.closed, isTrue);
    });
  });

  test('goAway moves to a new session at once', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      open(e, async);
      sockets.first.server({
        'goAway': {'timeLeft': '10s'},
      });
      async.flushMicrotasks();
      expect(sockets.length, 2);
      sockets[1].server({'setupComplete': {}});
      async.flushMicrotasks();
      e.add(block(0, at: now));
      expect(sockets[1].kinds, contains('activityStart'));
      expect(sockets[1].audioCount, greaterThan(0));
    });
  });

  test('a refused handshake with a bad key ends with a clear message', () {
    fakeAsync((async) {
      final asked = <Uri>[];
      final e = GeminiLiveEngine(
        const GeminiLiveConfig(apiKey: 'BADKEY'),
        connect: (uri) async => throw const WebSocketException(
            'Connection to https://x/ws?key=BADKEY was not upgraded to websocket'),
        clock: () => now,
        httpGet: (uri) async {
          asked.add(uri);
          return http.Response(
              '{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}',
              400);
        },
      );
      e.events.listen(events.add);
      e.start();
      e.add(block(0, at: now));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 2));
      expect(asked.single.path, '/v1beta/models/gemini-transcribe-live-1');
      final last = events.whereType<EngineStatus>().last;
      expect(last.state, EngineState.failed);
      expect(last.message, contains('API کیلي'));
      // The key never shows up in messages.
      expect(events.whereType<EngineDebug>().any((d) => d.text.contains('BADKEY')), isFalse);
      async.elapse(const Duration(minutes: 1));
      expect(events.whereType<EngineStatus>().last.state, EngineState.failed);
    });
  });

  test('works over a real WebSocket (binary frames too)', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final got = <String>[];
    server.listen((req) async {
      expect(req.uri.queryParameters['key'], 'KEY');
      final ws = await WebSocketTransformer.upgrade(req);
      var audio = 0;
      ws.listen((m) {
        final j = jsonDecode(m as String) as Map<String, dynamic>;
        if (j.containsKey('setup')) {
          got.add('setup');
          ws.add(utf8.encode(jsonEncode({'setupComplete': {}}))); // binary
        } else if (++audio == 3) {
          ws.add(jsonEncode({
            'serverContent': {
              'inputTranscription': {'text': 'سلام ملګرو', 'languageCode': 'ps'},
            },
          }));
        }
      });
    });
    final e = GeminiLiveEngine(GeminiLiveConfig(
      apiKey: 'KEY',
      endpoint: Uri.parse('ws://127.0.0.1:${server.port}/ws'),
    ));
    final text = e.events.where((x) => x is FinalText).cast<FinalText>().first;
    await e.start();
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      e.add(block(i, at: DateTime.now()));
    }
    // The first blocks may wait for setupComplete; keep feeding.
    final done = Completer<FinalText>();
    text.then(done.complete);
    var i = 3;
    while (!done.isCompleted && i < 50) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      e.add(block(i++, at: DateTime.now()));
    }
    expect((await done.future).text, 'سلام ملګرو');
    expect(got, ['setup']);
    await e.stop();
    await server.close(force: true);
  });
}

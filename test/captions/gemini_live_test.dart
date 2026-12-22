import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_live.dart';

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

  test('setup, then audio; audio before setupComplete is kept', () {
    fakeAsync((async) {
      final e = engine(
          config: const GeminiLiveConfig(apiKey: 'KEY', languageCodes: ['fa-IR'], vocabulary: ['کابل']));
      e.start();
      async.flushMicrotasks();
      final s = sockets.single;
      expect(s.kinds, ['setup']);
      expect(s.setup!['model'], 'models/gemini-transcribe-live-1');
      final t = s.setup!['inputAudioTranscription'] as Map<String, dynamic>;
      expect(t['languageCodes'], ['fa-IR']);
      expect(t['customVocabulary'], ['کابل']);
      expect(t['mode'], 'VERBATIM');
      for (var i = 0; i < 5; i++) {
        e.add(block(i, at: now));
      }
      expect(s.audioCount, 0);
      s.server({'setupComplete': {}});
      async.flushMicrotasks();
      expect(s.audioCount, 5);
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
      async.flushMicrotasks();
      final s = sockets.single..server({'setupComplete': {}});
      async.flushMicrotasks();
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

  test('a bad key stops it without retrying', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      async.flushMicrotasks();
      sockets.single.serverClose(1007, 'API key not valid. Please pass a valid API key.');
      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 2));
      expect(sockets.length, 1);
      final failed = events.whereType<EngineStatus>().last;
      expect(failed.state, EngineState.failed);
      expect(failed.message, contains('API کیلي'));
    });
  });

  test('a dropped connection comes back, and no audio is lost', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      async.flushMicrotasks();
      sockets.first.server({'setupComplete': {}});
      async.flushMicrotasks();
      e.add(block(0, at: now));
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
      expect(sockets[1].audioCount, 8);
    });
  });

  test('a new session takes over before 10 minutes, at a pause', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      async.flushMicrotasks();
      sockets.first.server({'setupComplete': {}});
      async.flushMicrotasks();
      var i = 0;
      void feed(Duration d, {bool voiced = true}) {
        final end = now.add(d);
        while (now.isBefore(end)) {
          e.add(block(i++, voiced: voiced, at: now));
          now = now.add(const Duration(milliseconds: 100));
        }
        async.flushMicrotasks();
      }

      feed(const Duration(minutes: 8, seconds: 5));
      expect(sockets.length, 1);
      feed(const Duration(seconds: 10)); // 8:15: the spare connects early
      expect(sockets.length, 2);
      sockets[1].server({'setupComplete': {}});
      async.flushMicrotasks();
      feed(const Duration(seconds: 20)); // 8:35, still talking: no switch
      expect(sockets[1].audioCount, 0);
      feed(const Duration(milliseconds: 200), voiced: false); // a pause
      expect(sockets.first.kinds.last, 'audioStreamEnd');
      final before = sockets[1].audioCount;
      feed(const Duration(seconds: 1));
      expect(sockets[1].audioCount, greaterThan(before));
      async.elapse(const Duration(seconds: 6));
      expect(sockets.first.closed, isTrue);
    });
  });

  test('goAway moves to a new session at once', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      async.flushMicrotasks();
      sockets.first.server({'setupComplete': {}});
      async.flushMicrotasks();
      sockets.first.server({
        'goAway': {'timeLeft': '10s'},
      });
      async.flushMicrotasks();
      expect(sockets.length, 2);
      sockets[1].server({'setupComplete': {}});
      async.flushMicrotasks();
      e.add(block(0, at: now));
      expect(sockets[1].audioCount, 1);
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

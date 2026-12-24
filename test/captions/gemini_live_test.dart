import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_live.dart';
import 'package:tv_system/captions/text_fix.dart';
import 'package:tv_system/captions/types.dart';

import 'fakes.dart';

void main() {
  late List<FakeSocket> sockets;
  late List<EngineEvent> events;
  late DateTime now;
  late int fed;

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
    fed = 0;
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
    while (now.isBefore(end)) {
      e.add(block(fed++, voiced: voiced, at: now, scene: scene));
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

  test('songs open turns by default; with "skip songs" only clear music opens none', () {
    fakeAsync((async) {
      final e = engine(config: const GeminiLiveConfig(apiKey: 'KEY', transcribeMusic: false));
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 20), scene: AudioScene.music);
      expect(s.kinds, isNot(contains('activityStart')));
      expect(s.audioCount, 1); // the keep-alive
      feed(e, async, const Duration(seconds: 1));
      expect(s.kinds, contains('activityStart')); // someone talks

      // Speech over a music bed (news with a jingle) is sent even then.
      final m = engine();
      m.start();
      final s2 = open(m, async);
      feed(m, async, const Duration(seconds: 1), scene: AudioScene.music);
      expect(s2.kinds, contains('activityStart'));
    });
  });

  test('with "skip songs", music in the middle of a turn ends it', () {
    fakeAsync((async) {
      final e = engine(config: const GeminiLiveConfig(apiKey: 'KEY', transcribeMusic: false));
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 1));
      feed(e, async, const Duration(milliseconds: 100), scene: AudioScene.music);
      expect(s.kinds.last, 'activityEnd');
    });
  });

  test('a turn without its final keeps the interim text the viewer read, with its audio', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 4));
      s.server({
        'serverContent': {
          'interimInputTranscription': {'text': 'ښځې ته وایي چې چا ته دا خبره ونه کړي'},
        },
      });
      async.flushMicrotasks();
      feed(e, async, const Duration(milliseconds: 1200), voiced: false); // the turn ends; no final comes
      feed(e, async, const Duration(seconds: 3), voiced: false);
      final finals = events.whereType<FinalText>().toList();
      expect(finals.map((f) => f.text), ['ښځې ته وایي چې چا ته دا خبره ونه کړي']);
      expect(finals.single.audio!.length, greaterThanOrEqualTo(4 * 16000));
      expect(e.keptInterims, 1);
      // Its final arriving late is not shown twice.
      s.server({
        'serverContent': {
          'inputTranscription': {'text': 'ښځې ته وایي چې چا ته دا خبره ونکړي.'},
        },
      });
      async.flushMicrotasks();
      expect(events.whereType<FinalText>(), hasLength(1));
    });
  });

  for (final refined in [true, false]) {
    test('a late final that repeats the kept interim adds ${refined ? 'nothing (the check hears the turn)' : 'only its new words'}', () {
      fakeAsync((async) {
        final e = engine(config: GeminiLiveConfig(apiKey: 'KEY', refined: refined));
        e.start();
        final s = open(e, async);
        feed(e, async, const Duration(seconds: 5));
        s.server({
          'serverContent': {
            'interimInputTranscription': {'text': 'داشته باشند که الحمدلله به سر این تلاش‌ها امروز ما'},
          },
        });
        async.flushMicrotasks();
        feed(e, async, const Duration(milliseconds: 1200), voiced: false);
        feed(e, async, const Duration(seconds: 3), voiced: false); // no final: the interim is kept
        s.server({
          'serverContent': {
            'inputTranscription': {
              'text': 'داشته باشند که الحمدلله به اثر این تلاش‌ها امروز ما شاهد پیشرفت بسیار خوبی صنعت هستیم',
            },
          },
        });
        async.flushMicrotasks();
        expect(events.whereType<FinalText>().map((f) => f.text), [
          'داشته باشند که الحمدلله به سر این تلاش‌ها امروز ما',
          if (!refined) 'شاهد پیشرفت بسیار خوبی صنعت هستیم',
        ]);
      });
    });
  }

  test('each final carries its turn audio; Urdu letters are fixed on Afghan channels', () {
    fakeAsync((async) {
      final e = engine(config: const GeminiLiveConfig(apiKey: 'KEY', afghan: true, languageCodes: ['ps-AF', 'fa-AF']));
      e.start();
      final s = open(e, async);
      expect((s.setup!['inputAudioTranscription'] as Map)['languageCodes'], ['ps-AF', 'fa-AF']);
      feed(e, async, const Duration(seconds: 3));
      feed(e, async, const Duration(milliseconds: 1200), voiced: false);
      s.server({
        'serverContent': {
          'inputTranscription': {'text': 'پہ کابل کے باران ورېږي'},
        },
      });
      async.flushMicrotasks();
      final f = events.whereType<FinalText>().single;
      expect(f.text, 'په کابل کې باران ورېږي');
      expect(f.audio!.length, greaterThanOrEqualTo(3 * 16000));
      expect(f.model, 'gemini-transcribe-live-1');
    });
  });

  test('a new turn that repeats the end of the last text shows only the new words', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 3));
      feed(e, async, const Duration(milliseconds: 1200), voiced: false);
      s.server({
        'serverContent': {
          'inputTranscription': {'text': 'خامخا به یې کوي'},
        },
      });
      async.flushMicrotasks();
      feed(e, async, const Duration(seconds: 3));
      feed(e, async, const Duration(milliseconds: 1200), voiced: false);
      s.server({
        'serverContent': {
          'inputTranscription': {'text': 'خامخا به یې کوي که نه دا تجربه وکړي'},
        },
      });
      async.flushMicrotasks();
      expect(events.whereType<FinalText>().map((f) => f.text), ['خامخا به یې کوي', 'که نه دا تجربه وکړي']);
    });
  });

  test('a few words over and over are not what a caller said; in a song they are the refrain', () {
    for (final song in [false, true]) {
      events.clear();
      fakeAsync((async) {
        final e = engine(config: const GeminiLiveConfig(apiKey: 'KEY', afghan: true, latinOk: false));
        e.start();
        final s = open(e, async);
        feed(e, async, const Duration(seconds: 3), scene: song ? AudioScene.music : AudioScene.phone);
        const loop = 'وړاندې د کورنۍ د ژوند د ژوند د ژوند د ژوند د ژوند د ژوند';
        s.server({
          'serverContent': {
            'interimInputTranscription': {'text': loop},
          },
        });
        async.flushMicrotasks();
        expect(events.whereType<InterimText>().where((i) => i.text.contains('د ژوند د ژوند')), song ? isNotEmpty : isEmpty);
        feed(e, async, const Duration(milliseconds: 1200), voiced: false);
        s.server({
          'serverContent': {
            'inputTranscription': {'text': loop},
          },
        });
        async.flushMicrotasks();
        expect(events.whereType<FinalText>().single.text, song ? loop : '…');
        e.stop();
      });
    }
  });

  test('invented text is never shown: the turn keeps its audio for the check; twice, a new session hears it again', () {
    fakeAsync((async) {
      final e = engine(config: const GeminiLiveConfig(apiKey: 'KEY', afghan: true, latinOk: false));
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 3));
      s.server({
        'serverContent': {
          'interimInputTranscription': {'text': '*`Step 1: `dp` ='},
        },
      });
      async.flushMicrotasks();
      expect(events.whereType<InterimText>().where((i) => i.text.contains('Step')), isEmpty);
      feed(e, async, const Duration(milliseconds: 1200), voiced: false);
      s.server({
        'serverContent': {
          'inputTranscription': {'text': '*`Step 1: `dp` = min cost to reach `(i, j)`*'},
        },
      });
      async.flushMicrotasks();
      final f = events.whereType<FinalText>().single;
      expect(f.text, '…');
      expect(f.audio!.length, greaterThanOrEqualTo(3 * 16000));
      expect(e.junkTexts, 1);
      // A second invention within a minute: a fresh session takes over and
      // gets the turn's audio again (nothing is shown for it meanwhile).
      feed(e, async, const Duration(seconds: 3));
      feed(e, async, const Duration(milliseconds: 1200), voiced: false);
      s.server({
        'serverContent': {
          'inputTranscription': {'text': 'Thank you for watching our channel'},
        },
      });
      async.flushMicrotasks();
      expect(events.whereType<FinalText>(), hasLength(1));
      expect(sockets, hasLength(2));
      final s2 = sockets.last..server({'setupComplete': {}});
      async.flushMicrotasks();
      // It goes up faster than speech, but not all at once: the server
      // answers a burst much later.
      expect(s2.audioCount, lessThan(20));
      feed(e, async, const Duration(seconds: 2), voiced: false);
      expect(s2.audioCount, greaterThanOrEqualTo(30));
    });
  });

  test('a turn with speech and no text goes to the check with its audio', () {
    fakeAsync((async) {
      final e = engine(config: const GeminiLiveConfig(apiKey: 'KEY', refined: true));
      e.start();
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 3));
      feed(e, async, const Duration(milliseconds: 1200), voiced: false);
      s.server({
        'serverContent': {'generationComplete': true},
      });
      async.flushMicrotasks();
      final f = events.whereType<FinalText>().single;
      expect(f.text, unheardMark);
      expect(f.audio!.length, greaterThanOrEqualTo(3 * 16000));
      expect(f.to! - f.from!, greaterThanOrEqualTo(3 * 16000 - 3 * kBlockSamples));
      expect(e.unheard, 1);
    });
  });

  test('nothing said is lost while Gemini cannot be reached: old audio goes to the check', () {
    fakeAsync((async) {
      final e = engine(config: const GeminiLiveConfig(apiKey: 'KEY', refined: true));
      e.start();
      feed(e, async, const Duration(seconds: 150)); // never ready
      final given = events.whereType<FinalText>().toList();
      expect(given, isNotEmpty);
      final checked = given.fold<int>(0, (n, f) => n + f.audio!.length) ~/ kBlockSamples;
      expect(checked, greaterThanOrEqualTo(1500 - 1200));
      // Without a gap between the pieces.
      for (var i = 1; i < given.length; i++) {
        expect(given[i].from, given[i - 1].to);
      }
    });
  });

  test('what the second ear has written meanwhile is not sent any more', () {
    fakeAsync((async) {
      final e = engine(config: const GeminiLiveConfig(apiKey: 'KEY', refined: true));
      e.start();
      feed(e, async, const Duration(seconds: 40)); // no connection yet
      e.skipTo(30 * kSampleRate);
      final s = open(e, async);
      feed(e, async, const Duration(seconds: 1));
      final sent = s.audioCount;
      // Ten seconds waited, not forty: they are gone in three.
      feed(e, async, const Duration(seconds: 5));
      expect(s.audioCount, lessThan(170));
      expect(s.audioCount, greaterThanOrEqualTo(sent));
    });
  });

  test('measures how late text is', () {
    fakeAsync((async) {
      final e = engine();
      e.start();
      final s = open(e, async);
      expect(e.textDelay, isNull);
      for (var i = 0; i < 3; i++) {
        feed(e, async, const Duration(milliseconds: 900));
        s.server({
          'serverContent': {
            'interimInputTranscription': {'text': 'سلام $i'},
          },
        });
        async.flushMicrotasks();
        feed(e, async, const Duration(milliseconds: 2300));
        feed(e, async, const Duration(milliseconds: 1200), voiced: false);
        s.server({
          'serverContent': {
            'inputTranscription': {'text': 'سلام علیکم $i'},
            'generationComplete': true,
          },
        });
        async.flushMicrotasks();
        feed(e, async, const Duration(seconds: 1), voiced: false);
      }
      expect(e.textDelay!.inMilliseconds, inInclusiveRange(800, 1000));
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

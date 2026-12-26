import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/sammaa.dart';
import 'package:tv_system/captions/engines/sammaa_server.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/types.dart';

import 'fakes.dart';

const _space = 'https://someone-sammaa.hf.space';

http.Response json(Object? j, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(j)), status);

final about = json({'name': 'sammaa', 'model': 'someone/model', 'langs': ['ps', 'fa', 'ar', 'en'], 'cores': 2, 'speed': 0.1});

/// The answer to a clip: [text], a word every half second.
http.Response words(String text) => json({
      'text': text,
      'words': [for (final (i, w) in text.split(' ').indexed) [w, i * 0.5, i * 0.5 + 0.4, 0.9]],
      'seconds': 3.0,
      'took': 0.3,
    });

void main() {
  late DateTime now;
  late List<EngineEvent> events;
  late int at;

  setUp(() {
    now = DateTime(2026, 12, 24, 9);
    events = [];
    at = 0;
  });

  SammaaEngine engine(FutureOr<http.Response> Function(http.Request) answer, {bool skipSongs = false}) {
    final e = SammaaEngine(
      SammaaServer(_space, token: ' hf_read ', client: MockClient((r) async => answer(r))),
      langs: const ['ps', 'fa'],
      afghan: true,
      skipSongs: skipSongs,
      clock: () => now,
    );
    e.events.listen(events.add);
    unawaited(e.start());
    return e;
  }

  void wait(FakeAsync async, double seconds) {
    for (var i = 0; i < seconds * 10; i++) {
      now = now.add(kBlockDuration);
      async.elapse(kBlockDuration);
    }
  }

  /// Three seconds of speech and the pause after them: one clip.
  void say(SammaaEngine e, FakeAsync async, {AudioScene scene = AudioScene.speech}) {
    for (var i = 0; i < 42; i++) {
      e.add(block(at++, voiced: i < 30, at: now, scene: scene));
      wait(async, 0.1);
    }
  }

  List<FinalText> texts() => events.whereType<FinalText>().toList();
  List<EngineStatus> states() => events.whereType<EngineStatus>().toList();

  group('the engine', () {
    test('sends each clip as FLAC, and gives the words with their places', () {
      fakeAsync((async) {
        final asked = <http.Request>[];
        final e = engine((r) {
          if (r.url.path == '/about') return about;
          asked.add(r);
          return words('سلام درنو اورېدونکو');
        });
        say(e, async);
        say(e, async);
        expect(asked.length, 2);
        expect(asked.first.url.toString(), '$_space/caption?langs=ps%2Cfa');
        expect(asked.first.headers['authorization'], 'Bearer hf_read');
        expect(ascii.decode(asked.first.bodyBytes.sublist(0, 4)), 'fLaC');
        expect(states().map((s) => s.state), [EngineState.connecting, EngineState.ready]);
        final second = texts()[1];
        expect(second.text, 'سلام درنو اورېدونکو');
        // The clip begins 0.3 s before the voice.
        final start = (42 - 3) * kBlockSamples;
        expect(second.from, start);
        expect(second.times, [start, start + 8000, start + 16000]);
        expect(second.to, start + 22400);
        expect(events.whereType<EnginePending>().last.count, 0);
      });
    });

    test('keeps the order of the speech when a later clip is written first', () {
      fakeAsync((async) {
        var n = 0;
        final e = engine((r) async {
          if (r.url.path == '/about') return about;
          final mine = ++n;
          await Future<void>.delayed(Duration(seconds: mine == 1 ? 9 : 1));
          return words('ټوټه $mine');
        });
        say(e, async);
        say(e, async);
        wait(async, 2);
        expect(n, 2);
        expect(texts(), isEmpty);
        wait(async, 6);
        expect(texts().map((t) => t.text), ['ټوټه 1', 'ټوټه 2']);
      });
    });

    test('waits for a Space that sleeps; nothing said meanwhile is lost', () {
      fakeAsync((async) {
        final awake = now.add(const Duration(seconds: 70));
        var n = 0;
        final e = engine((r) async {
          if (r.url.path.contains('by-subdomain')) return json({'id': 'someone/sammaa'});
          if (r.url.path.endsWith('/runtime')) return json({'stage': 'APP_STARTING'});
          // Hugging Face holds the request until the Space is up.
          while (now.isBefore(awake)) {
            await Future<void>.delayed(const Duration(seconds: 1));
          }
          return r.url.path == '/about' ? about : words('ټوټه ${++n}');
        });
        for (var i = 0; i < 5; i++) {
          say(e, async);
        }
        expect(states().last.state, EngineState.reconnecting);
        expect(states().last.message, contains('ویښېږي'));
        expect(events.whereType<EnginePending>().last.count, 5);
        wait(async, 90);
        expect(states().last.state, EngineState.ready);
        expect(texts().map((t) => t.text), [for (var i = 1; i <= 5; i++) 'ټوټه $i']);
        expect([for (final t in texts()) t.from], orderedEquals([...texts().map((t) => t.from!)]..sort()));
      });
    });

    test('sends a clip again in its place when the server failed', () {
      fakeAsync((async) {
        var n = 0;
        final e = engine((r) {
          if (r.url.path == '/about') return about;
          if (r.url.host == 'huggingface.co') return json({'id': 'someone/sammaa', 'stage': 'RUNNING'});
          return ++n == 2 ? http.Response('busy', 503) : words('ټوټه ${n > 2 ? n - 1 : n}');
        });
        for (var i = 0; i < 3; i++) {
          say(e, async);
        }
        wait(async, 5);
        expect(texts().map((t) => t.text), ['ټوټه 1', 'ټوټه 2', 'ټوټه 3']);
        expect([for (final t in texts()) t.from], [0, 39 * kBlockSamples, 81 * kBlockSamples]);
        expect(states().map((s) => s.state), contains(EngineState.reconnecting));
        expect(states().last.state, EngineState.ready);
      });
    });

    test('a clip the server cannot read is left out', () {
      fakeAsync((async) {
        var n = 0;
        final e = engine((r) => r.url.path == '/about' ? about : ++n == 1 ? json({'error': 'not a sound file'}, 400) : words('سم دی'));
        say(e, async);
        say(e, async);
        expect(texts().map((t) => t.text), ['سم دی']);
        expect(states().last.state, EngineState.ready);
      });
    });

    test('a clip that breaks the server does not hold up the others for ever', () {
      fakeAsync((async) {
        int? bad;
        var n = 0;
        final e = engine((r) {
          if (r.url.path == '/about') return about;
          if (r.url.host == 'huggingface.co') return json({'id': 'someone/sammaa', 'stage': 'RUNNING'});
          bad ??= r.bodyBytes.length;
          if (r.bodyBytes.length != bad) return words('سم دی');
          n++;
          return http.Response('broken', 500);
        });
        say(e, async);
        e.add(block(at++, at: now)); // the second clip is longer
        say(e, async);
        wait(async, 30);
        expect(n, 8);
        expect(texts().map((t) => t.text), ['سم دی']);
        expect(states().last.state, EngineState.ready);
      });
    });

    test('five minutes without internet lose nothing', () {
      fakeAsync((async) {
        final back = now.add(const Duration(minutes: 6));
        var n = 0;
        final e = engine((r) {
          if (now.isBefore(back)) throw http.ClientException('no route');
          return r.url.path == '/about' ? about : words('ټوټه ${++n}');
        });
        for (var i = 0; i < 60; i++) {
          say(e, async);
        }
        wait(async, 150);
        expect(texts().length, 60);
      });
    });

    test('stops at a wrong token, and says so', () {
      fakeAsync((async) {
        var asked = 0;
        final e = engine((_) {
          asked++;
          return http.Response('Not found', 404);
        });
        say(e, async);
        say(e, async);
        expect(states().last.state, EngineState.failed);
        expect(states().last.message, contains('ټوکن'));
        expect(asked, 1);
      });
    });

    test('music is not sent when songs are not wanted', () {
      fakeAsync((async) {
        var asked = 0;
        final e = engine((r) {
          if (r.url.path == '/about') return about;
          asked++;
          return words('سندره');
        }, skipSongs: true);
        say(e, async, scene: AudioScene.music);
        expect(asked, 0);
        expect(events.whereType<EnginePending>().last.count, 0);
      });
    });
  });

  test('a long text is cut at its longest pauses', () {
    var t = 0.0;
    final all = [
      for (var i = 0; i < 40; i++)
        SammaaWord('کلمه$i', t += i == 13 ? 1.2 : i == 27 ? 0.9 : 0.5, t + 0.4),
    ];
    final parts = SammaaEngine.pieces(all, longest: 110);
    expect(parts.map((p) => p.first.text), ['کلمه0', 'کلمه13', 'کلمه27']);
    expect(parts.expand((p) => p), all);
    expect(SammaaEngine.pieces(const []), isEmpty);
  });

  group('the server', () {
    Future<String> find(String typed, {String token = 'hf_read'}) => SammaaServer.find(typed, token,
        client: MockClient((r) async {
          final (name, role) = switch (r.headers['authorization']) {
            'Bearer hf_read' => ('someone', 'read'),
            'Bearer hf_write' => ('someone', 'write'),
            'Bearer hf_new' => ('newcomer', 'fineGrained'),
            _ => ('', ''),
          };
          if (name.isEmpty) return json({'error': 'Invalid credentials'}, 401);
          return switch (r.url.path) {
            '/api/whoami-v2' => json({'name': name, 'auth': {'type': 'access_token', 'accessToken': {'displayName': 'app', 'role': role}}}),
            '/api/spaces/someone/sammaa' => json({'id': 'someone/sammaa', 'host': _space}),
            '/api/spaces/someone/new' => json({'id': 'someone/new'}),
            _ => json({'error': 'Repository not found'}, 404),
          };
        }));

    test('is found from the token alone, or from what was typed', () async {
      expect(await find(''), _space);
      expect(await find('someone/sammaa'), _space);
      expect(await find('https://huggingface.co/spaces/someone/sammaa'), _space);
      expect(await find('huggingface.co/spaces/someone/sammaa?logs=container'), _space);
      expect(await find(' $_space/ '), _space);
      expect(await find('someone-sammaa.hf.space'), _space);
      expect(await find('http://192.168.1.5:7860/'), 'http://192.168.1.5:7860');
    });

    test('says what is missing', () async {
      Matcher error(String text, {bool fatal = true}) =>
          throwsA(isA<SammaaError>().having((e) => e.message, 'message', contains(text)).having((e) => e.fatal, 'fatal', fatal));
      await expectLater(find('', token: ''), error('ټوکن ورکړئ'));
      await expectLater(find('', token: 'hf_other'), error('ټوکن سم نه دی'));
      await expectLater(find('someone/else'), error('«someone/else»'));
      await expectLater(find('', token: 'hf_new'), error('Kaggle'));
      await expectLater(find('', token: 'hf_write'), error('Write'));
      await expectLater(find('someone/new'), error('لا نه دی چمتو', fatal: false));
      final page = SammaaServer(_space, client: MockClient((_) async => http.Response('<html>', 200)));
      await expectLater(page.about(), error('زموږ موډل نشته'));
    });

    test('knows how many channels it can write', () async {
      final a = await SammaaServer(_space, client: MockClient((_) async => about)).about();
      expect(a.model, 'someone/model');
      expect(a.channels, 6);
    });
  });

  test('the settings choose the writer and the reserve', () {
    const gemini = EngineSettings(apiKey: 'KEY', server: _space);
    const ours = EngineSettings(apiKey: 'KEY', server: _space, writer: CaptionWriter.sammaa);
    const none = EngineSettings(apiKey: 'KEY', writer: CaptionWriter.sammaa);
    const channel = CaptionTarget(id: 'x', name: 'X', urls: ['u'], langs: ['ps', 'en']);
    expect([gemini.ready, ours.ready, none.ready], [true, true, false]);
    expect([gemini.checks, ours.checks, none.checks], [true, false, false]);
    expect([gemini.lead, ours.lead, none.lead], [34, 30, null]);
    final e = buildEngine(channel, ours);
    expect(e, isA<SammaaEngine>());
    expect((e as SammaaEngine).langs, ['ps', 'fa', 'ar', 'en']);
    expect(sammaaLanguages(const []), ['ps', 'fa', 'ar', 'en']);
    expect(sammaaLanguages(const ['fa']), ['ps', 'fa', 'ar', 'en']);
    expect(sammaaLanguages(const ['ur', 'ar']), ['ps', 'fa', 'ar', 'en']);
    expect(sammaaLanguages(const ['ur']), isEmpty);
  });
}

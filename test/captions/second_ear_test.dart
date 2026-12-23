import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/engines/second_ear.dart';
import 'package:tv_system/captions/recent_audio.dart';
import 'package:tv_system/captions/types.dart';

import 'fakes.dart';

const s = kSampleRate;

/// `'سلام@1.2-1.6'`: a word with its place in seconds.
HeardWord w(String t) {
  final i = t.lastIndexOf('@');
  final at = t.substring(i + 1).split('-').map((x) => (double.parse(x) * s).round()).toList();
  return HeardWord(t.substring(0, i), at[0], at[1]);
}

HeardPart part(String voice, String words) => HeardPart(voice, [for (final x in words.split(' ')) w(x)]);

/// An answer of the server: words with their places after the beginning of
/// the sound that was sent.
String answer(List<(String, List<(String, double, double)>)> parts) => jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              for (final (voice, words) in parts)
                {
                  'text': words.map((x) => x.$1).join(' '),
                  'audioTranscription': {
                    'text': words.map((x) => x.$1).join(' '),
                    'speakerLabel': voice,
                    'words': [
                      for (final (word, a, b) in words)
                        {'word': word, if (a > 0) 'startOffset': '${a.toStringAsFixed(3)}s', 'endOffset': '${b.toStringAsFixed(3)}s'},
                    ],
                  },
                },
            ],
          },
        },
      ],
    });

void main() {
  test('an answer is read word by word, with its voices', () {
    final a = EarAnswer.parse(
        answer([
          ('spk:0', [('سلام', 0, 0.4), ('علیکم', 0.5, 7.9)]),
          ('spk:1', [('وعلیکم', 8.0, 8.5)]),
        ]),
        at: 10 * s)!;
    expect(a.parts.map((p) => p.voice), ['spk:0', 'spk:1']);
    expect(a.words.first.from, 10 * s);
    // A word does not run on into the pause after it.
    expect(a.words.elementAt(1).to, lessThan(13 * s));
    expect(a.words.last.from, 18 * s);
    expect(EarAnswer.parse('{"candidates":[{"finishReason":"STOP"}]}', at: 0)!.parts, isEmpty);
    expect(EarAnswer.parse('no', at: 0), isNull);
  });

  test('words written before are found again though their times moved', () {
    final tail = [w('دا@8.0-8.2'), w('خبره@8.3-8.8'), w('مهمه@8.9-9.3'), w('ده.@9.4-9.7')];
    // The same words a second and a half later, then new ones.
    final parts = [part('spk:0', 'دا@9.5-9.7 خبره@9.8-10.3 مهمه@10.4-10.8 ده.@10.9-11.2 بل@11.6-11.8 خبر@11.9-12.4')];
    final (known, fresh) = SecondEar.split(parts, 10 * s, tail);
    expect(known.single.text, 'دا خبره مهمه ده.');
    expect(fresh.single.text, 'بل خبر');
    // And when they moved the other way, nothing is lost.
    final early = [part('spk:0', 'دا@7.0-7.2 خبره@7.3-7.8 مهمه@7.9-8.3 ده.@8.4-8.7 بل@9.1-9.3 خبر@9.4-9.9 راغی@10.0-10.4')];
    final (_, rest) = SecondEar.split(early, 10 * s, tail);
    expect(rest.single.text, 'بل خبر راغی');
    expect(rest.single.words.first.from, 10 * s, reason: 'never before the place where the passage begins');
    // Nothing known: by the time alone.
    final (a, b) = SecondEar.split(early, 9 * s, const []);
    expect(a.single.words, hasLength(4));
    expect(b.single.words, hasLength(3));
  });

  test('what the passage before missed is written from the next answer', () {
    final known = [part('spk:0', [for (var i = 0; i < 12; i++) 'نوې$i@${10 + i}.1-${10 + i}.8'].join(' '))];
    // Two words where somebody talks all the time.
    expect(SecondEar.missedFrom([w('از@12.0-12.2'), w('او@18.0-18.3')], known, 22 * s), 9 * s + s ~/ 10);
    // The first half stands; the second was missed.
    expect(SecondEar.missedFrom([for (var i = 0; i < 6; i++) w('زړې$i@${10 + i}.0-${10 + i}.8')], known, 22 * s), closeTo(14 * s, 2 * s));
    // It has them all.
    expect(SecondEar.missedFrom([for (var i = 0; i < 12; i++) w('زړې$i@${10 + i}.0-${10 + i}.8')], known, 22 * s), isNull);
    // Nothing more was heard this time either.
    expect(SecondEar.missedFrom(const [], [part('spk:0', 'یو@10-11 دوه@12-13')], 22 * s), isNull);
  });

  test('a passage ends with its last whole sentence', () {
    final one = [part('spk:0', 'لومړۍ@1-2 جمله@2-3 پای.@3-14 دوهمه@14.3-15 جمله@15-16 نیمه@16-19.8')];
    expect(SecondEar.sentenceEnd(one, 0, 20 * s), closeTo(14 * s, s));
    // Another voice ends it as well.
    final two = [part('spk:0', 'یو@1-2 دوه@2-15'), part('spk:1', 'درې@15.2-16 څلور@16-19.9')];
    expect(SecondEar.sentenceEnd(two, 0, 20 * s), closeTo(15 * s, s ~/ 4));
    // The speaker is silent long before the end.
    final done = [part('spk:0', 'یو@1-2 دوه@2-15')];
    expect(SecondEar.sentenceEnd(done, 0, 20 * s), 20 * s);
    // No sentence ends: at the longest breath, not in the last word.
    final long = [part('spk:0', 'یو@1-5 دوه@5-9 درې@9-13 څلور@13.6-16 پنځه@16-19.9')];
    expect(SecondEar.sentenceEnd(long, 0, 20 * s), closeTo(13.2 * s, s ~/ 2));
  });

  group('at work', () {
    late DateTime now;
    late RecentAudio recent;
    late List<Map<String, dynamic>> asked;
    late List<Hearing> heard;
    late List<(int, int)> missed;
    late List<http.Response> answers;
    late ModelRouter router;

    SecondEar ear({bool watched = true, List<({String text, int from, int to})> Function(int, int)? first}) => SecondEar(
          router: router,
          recent: recent,
          watched: watched,
          first: first,
          languageCodes: const ['ps-AF', 'fa-AF'],
          clock: () => now,
          client: MockClient((r) async {
            expect(r.url.path, '/v1beta/models/ear:generateContent');
            expect(r.headers['x-goog-api-key'], 'K');
            asked.add(jsonDecode(r.body) as Map<String, dynamic>);
            return answers.removeAt(0);
          }),
          onHeard: heard.add,
          onMissed: (a, b) => missed.add((a, b)),
        );

    http.Response ok(List<(String, List<(String, double, double)>)> parts) =>
        http.Response(answer(parts), 200, headers: {'content-type': 'application/json; charset=utf-8'});

    /// Speech with a short pause every five seconds.
    void sound(int from, int to, {bool voiced = true}) {
      for (var i = from * 10; i < to * 10; i++) {
        recent.add(block(i, voiced: voiced && i % 50 > 3));
      }
    }

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 80));

    setUp(() {
      now = DateTime.utc(2026, 12, 23, 9);
      recent = RecentAudio();
      asked = [];
      heard = [];
      missed = [];
      answers = [];
      router = ModelRouter(apiKey: 'K', clock: () => now, models: const [ModelInfo('ear', ModelUse.ear, 1)]);
    });

    test('half a minute with what is around it; the next begins at the end of the last sentence', () async {
      final e = ear();
      List<(String, double, double)> say(String text, double at) => [for (final (i, x) in text.split(' ').indexed) (x, at + i * 0.6, at + i * 0.6 + 0.5)];
      const start = 'تر دې مخکې ډېر څه وویل شول چې موږ یې ټول دلته لیکو او هېڅ نه پرېږدو.';
      const first = 'دا د خبرونو لومړۍ جمله ده چې پوره وویل شوه.';
      const whole = 'بله خبره بیا ټوله واورېدل شوه او نور ډېر څه هم ورسره وویل شول چې دلته یې لیکو تر پایه پورې.';
      answers = [
        ok([
          ('spk:0', [...say(start, 5), ...say(first, 18.4), ...say('بله خبره نیمه', 24.6)]),
        ]),
        // (The sound sent begins 15 s before; the words come a second early.)
        ok([
          ('spk:0', [...say(first, 8.2), ...say(whole, 14.4)]),
        ]),
      ];
      sound(0, 20);
      e.tick(heard: 0, more: true);
      await settle();
      expect(asked, isEmpty, reason: 'the sound that is there already is still being read');
      sound(20, 30);
      e.tick(heard: 0);
      await settle();
      final config = (asked.single['generationConfig'] as Map)['audioTranscriptionConfig'] as Map;
      expect(config, {
        'languageCodes': ['ps-AF', 'fa-AF'],
        'diarization': true,
        'wordTimestamp': true,
      });
      expect(heard.single.from, 0);
      expect(heard.single.sure, closeTo(24.4 * s, s ~/ 2));
      expect(e.reached, heard.single.sure);
      expect(e.requests, 1);

      sound(30, 56);
      now = now.add(const Duration(seconds: 20));
      e.tick(heard: 10 * s);
      await settle();
      expect(heard, hasLength(2));
      final h = heard.last;
      expect(h.from, heard.first.sure);
      expect(h.start, closeTo(h.from - SecondEar.before, 2 * kBlockSamples));
      expect(h.before.map((p) => p.text).join(' '), first);
      expect(h.parts.map((p) => p.text).join(' '), whole);
    });

    test('it does not wait for a full passage when the words are about to be heard', () async {
      final e = ear();
      answers = [
        ok([
          ('spk:0', [('سلام.', 1, 11)]),
        ]),
      ];
      sound(0, 14);
      e.tick(heard: 0);
      await settle();
      expect(heard, hasLength(1));
    });

    test('an answer without words is asked for again, with other edges; then the first ear stands', () async {
      final e = ear();
      answers = [ok(const []), ok(const []), ok(const [])];
      sound(0, 30);
      e.tick(heard: 0);
      await settle();
      expect(asked, hasLength(3));
      expect(heard.single.parts, isEmpty);
      expect(e.empty, 1);
    });

    test('so is one with a few words for half a minute of talk; the fuller answer counts', () async {
      final e = ear();
      final full = [for (var i = 0; i < 24; i++) ('کلمه$i', 1.0 + i, 1.8 + i)];
      answers = [
        ok([
          ('spk:0', [('به', 0.5, 0.6), ('دهن', 0.6, 0.7), ('ایران', 0.7, 0.8)]),
        ]),
        ok([('spk:0', full)]),
      ];
      sound(0, 30);
      e.tick(heard: 0);
      await settle();
      expect(asked, hasLength(2));
      expect(heard.single.parts.map((p) => p.words.length), [3, 24]);

      // The other answers are no better: the first one stands.
      answers = [
        ok([
          ('spk:0', [('یو', 16, 16.4), ('دوه', 17, 17.4), ('درې.', 18, 18.4)]),
        ]),
        ok(const []),
        ok(const []),
      ];
      sound(30, 60);
      now = now.add(const Duration(seconds: 20));
      e.tick(heard: 10 * s);
      await settle();
      expect(heard.last.parts.single.text, 'یو دوه درې.');
    });

    test('a hole in the middle of a voice is asked for again, with other edges', () async {
      List<(String, double, double)> say(String text, double at) => [for (final (i, x) in text.split(' ').indexed) (x, at + i * 0.6, at + i * 0.6 + 0.5)];
      const before = 'من از شما برادرها خواهش می‌کنم که این گپ ما را بشنوید', after = 'و باز این جنجال پیدا شد که شما خبر ندارید.';
      const lost = 'به خانه ما آمدند و باز موترها ره می‌بردن به زور از پیش ما';
      final holed = ok([
        ('spk:0', [...say(before, 1), ...say(after, 18.6)]),
      ]);
      Map<dynamic, dynamic> config(Map<String, dynamic> body) => (body['generationConfig'] as Map)['audioTranscriptionConfig'] as Map;

      // The first other cut has it: it begins five seconds before, and the
      // words that stand already come half a second late.
      var e = ear();
      answers = [
        holed,
        ok([
          ('spk:1', [...say('این گپ ما را بشنوید', 1.6), ...say(lost, 6), ...say(after, 16.4)]),
        ]),
      ];
      sound(0, 32);
      e.tick(heard: 0);
      await settle();
      expect(asked, hasLength(2));
      expect(heard.single.parts.map((p) => p.text), [before, lost, after]);
      expect(heard.single.parts.map((p) => p.voice).toSet(), hasLength(2), reason: 'the voices of two answers have names of their own');

      // Only the last has: it begins inside the hole, in the language there.
      e = ear();
      heard.clear();
      asked.clear();
      answers = [
        holed,
        ok(const []),
        ok([
          ('spk:0', [...say('موترها ره می‌بردن به زور از پیش ما هر روز', 0.5), ...say(after, 10.2)]),
        ]),
      ];
      e.tick(heard: 0);
      await settle();
      expect(asked, hasLength(3));
      expect(config(asked[1])['languageCodes'], ['ps-AF', 'fa-AF']);
      expect(config(asked[2])['languageCodes'], ['fa-AF']);
      expect(heard.single.parts.map((p) => p.text), [before, 'موترها ره می‌بردن به زور از پیش ما هر روز', after]);
    });

    test('half a minute that was not understood is heard with the next passage', () async {
      final e = ear();
      final all = [for (var i = 0; i < 44; i++) ('کلمه$i', 1.0 + i, 1.7 + i)];
      answers = [ok(const []), ok(const []), ok(const []), ok([('spk:0', all)])];
      sound(0, 30);
      e.tick(heard: 0);
      await settle();
      final end = heard.single.sure;
      expect(heard.single.parts, isEmpty);
      sound(30, 60);
      now = now.add(const Duration(seconds: 20));
      e.tick(heard: 10 * s);
      await settle();
      expect(heard, hasLength(2));
      expect(heard.first.doubt, closeTo(end - SecondEar.before + s, 5 * kBlockSamples), reason: 'nothing of it is given out yet');
      expect(heard.last.from, closeTo(end - SecondEar.before, 2 * kBlockSamples), reason: 'the overlap is written now');
      expect(heard.last.doubt, isNull);
      expect(heard.last.parts.single.words.first.text, 'کلمه0');
      expect(heard.last.before, isEmpty);
    });

    test('a refused request comes back; without any requests left the first ear is told', () async {
      final e = ear();
      answers = [
        http.Response('{"error":{"code":503,"message":"busy"}}', 503),
        ok([
          ('spk:0', [('سلام.', 1, 25)]),
        ]),
      ];
      sound(0, 30);
      e.tick(heard: 0);
      await settle();
      expect(heard, isEmpty);
      expect(missed, isEmpty);
      for (var i = 0; i < 40 && heard.isEmpty; i++) {
        now = now.add(const Duration(seconds: 1));
        e.tick(heard: 0);
        await settle();
      }
      expect(heard, hasLength(1));
      router.failed('ear', const ModelFailure(RestReason.perDay));
      sound(30, 40);
      e.tick(heard: 0);
      expect(e.able, isFalse);
      expect(missed.last.$2, 40 * s);
    });

    test('silence is not sent', () async {
      final e = ear();
      sound(0, 60, voiced: false);
      e.tick(heard: 0);
      await settle();
      expect(asked, isEmpty);
      expect(e.reached, greaterThan(50 * s));
    });

    test('a passage in the wrong language is asked for alone', () async {
      final e = ear(
          first: (a, b) => [
                (text: 'سلام دا د پښتو یوه جمله ده چې زه یې وایم', from: 0, to: 12 * s),
                (text: 'این یک جمله دری است که من می‌گویم برای شما', from: 13 * s, to: 27 * s),
              ].where((l) => l.to > a && l.from < b).toList());
      answers = [
        ok([
          ('spk:0', [
            for (final (i, x) in 'سلام دا د پښتو یوه جمله ده چې زه یې وایم'.split(' ').indexed) (x, 1.0 + i, 1.8 + i),
            for (final (i, x) in 'دا د دري یوه جمله ده چې زه یې تاسو ته وایم.'.split(' ').indexed) (x, 14.0 + i, 14.8 + i),
          ]),
        ]),
        ok([
          ('spk:0', [for (final (i, x) in 'این یک جمله دری است که من می‌گویم برای شما.'.split(' ').indexed) (x, 1.0 + i, 1.8 + i)]),
        ]),
      ];
      sound(0, 30);
      e.tick(heard: 0);
      await settle();
      expect(asked, hasLength(2));
      final text = heard.single.parts.map((p) => p.text).join(' ');
      expect(text, contains('سلام دا د پښتو یوه جمله ده'));
      expect(text, contains('این یک جمله دری است'));
      expect(text, isNot(contains('دا د دري')));
    });

    test('the first ear is not believed about the language when the second question says otherwise', () async {
      // A caller's Dari that the first ear took for Pashto, and made up.
      final e = ear(
          first: (a, b) => [
                (text: 'وګړي چې د قران او سنتو په رڼا کې د ژوندون په اړه خبرې کوي', from: 2 * s, to: 26 * s),
              ].where((l) => l.to > a && l.from < b).toList());
      final dari = [for (final (i, x) in 'من از شما برادرها خواهش کردم که هر برنامه که دارید نیم ساعت است و وقت ما کم است.'.split(' ').indexed) (x, 2.0 + i * 1.2, 3.0 + i * 1.2)];
      answers = [
        ok([('spk:0', dari)]),
        ok([('spk:0', dari.take(16).toList())]),
      ];
      sound(0, 30);
      e.tick(heard: 0);
      await settle();
      expect(asked, hasLength(2));
      expect(heard.single.parts.single.voice, 'spk:0');
      expect(heard.single.parts.single.words, hasLength(dari.length));
    });

    test('the requests of a free day are shared out', () {
      final e = ear();
      final other = ear(watched: false);
      expect(e.span, 26);
      expect(other.able, isTrue);
      void ask(int n) {
        for (var i = 0; i < n; i++) {
          now = now.add(const Duration(seconds: 10));
          router.pick(ModelUse.ear);
        }
      }

      ask(150);
      expect(e.span, 50);
      expect(other.able, isFalse, reason: 'the rest is for the channel that is heard');
      ask(80);
      expect(e.span, 100);
      ask(100);
      expect(e.span, 26, reason: 'a key that gives more is not a free one');
      expect(other.able, isTrue);
    });
  });

  test('a passage is cut in a pause, late and where the first ear ended a line', () {
    final sound = [for (var i = 0; i < 300; i++) block(i, voiced: !(i >= 200 && i < 206) && !(i >= 251 && i < 254))];
    final cut = SecondEar.cutPlace(sound, 26 * s, 28 * s);
    expect(cut, inInclusiveRange(20 * s, 25.5 * s));
    expect(SecondEar.cutPlace(sound, 26 * s, 28 * s, lines: {(25.2 * s).round()}), (25.2 * s).round());
    // Nobody takes a breath.
    final solid = [for (var i = 0; i < 300; i++) block(i)];
    expect(SecondEar.cutPlace(solid, 26 * s, 28 * s), inInclusiveRange(24 * s, 28 * s));
  });
}

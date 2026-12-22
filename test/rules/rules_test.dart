import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/capture/capture_api.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/hub.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/session.dart';
import 'package:tv_system/captions/types.dart';
import 'package:tv_system/rules/alert.dart';
import 'package:tv_system/rules/alert_store.dart';
import 'package:tv_system/rules/judge.dart';
import 'package:tv_system/rules/rule.dart';
import 'package:tv_system/rules/rule_watch.dart';
import 'package:tv_system/rules/templates.dart';
import 'package:tv_system/rules/words.dart';

import '../captions/fakes.dart';
import '../captions/signals.dart';

class _Hub extends CaptionHub {
  _Hub() : super(settings: () => throw UnimplementedError());
  final list = <CaptionSession>[];
  @override
  List<CaptionSession> get sessions => list;
}

/// What Gemini sends back.
http.Response _answer(List<Map<String, Object?>> verdicts) => http.Response.bytes(
    utf8.encode(jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': jsonEncode(verdicts)},
            ],
          },
        },
      ],
    })),
    200);

void main() {
  test('words are found with endings and other spellings, not inside other words', () {
    List<String> said(String text, List<String> words) =>
        [for (final h in findWords(text, words)) text.substring(h.start, h.end)];
    expect(said('پرون په کابله کې چاودنه وشوه', ['کابل']), ['کابله']);
    expect(said('د انتخاباتو په اړه', ['انتخابات']), ['انتخاباتو']);
    expect(said('دوې حملې وشوې', ['حمله']), ['حملې']);
    // Arabic yeh and kaf, as typed on some keyboards.
    expect(said('ملي راډيو', ['ملی راډیو']), ['ملي راډيو']);
    expect(said('په ۱۰۵ ميټر کې', ['105']), ['۱۰۵']);
    expect(said('دا خبر دی، بېړنی خبر', ['بېړنی خبر']), ['بېړنی خبر']);
    expect(said('بندیز ولګېد', ['بند']), isEmpty);
    expect(said('کورنۍ', ['کور']), isEmpty);
  });

  test('a rule knows its channels and hours, also past midnight, and survives saving', () {
    final r = Rule(
      id: 'a',
      name: 'شپه',
      words: const ['برید'],
      channels: const {'x'},
      moods: const {Mood.angry},
      evidence: Evidence.video,
      fromMinute: 22 * 60,
      toMinute: 2 * 60,
    );
    expect(r.watches('x', DateTime(2026, 1, 1, 23)), isTrue);
    expect(r.watches('x', DateTime(2026, 1, 1, 1)), isTrue);
    expect(r.watches('x', DateTime(2026, 1, 1, 12)), isFalse);
    expect(r.watches('y', DateTime(2026, 1, 1, 23)), isFalse);
    final again = Rule.fromJson(jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>);
    expect(again.toJson(), r.toJson());
    expect(again.copyWith(hours: () => null).watches('x', DateTime(2026, 1, 1, 12)), isTrue);
    expect(r.copyWith(enabled: false).watches('x', DateTime(2026, 1, 1, 23)), isFalse);
  });

  test('the ready-made rules: many, each its own, none empty', () {
    final all = [for (final g in ruleTemplates) ...g.rules];
    expect(all.length, greaterThan(50));
    expect(templateById.length, all.length);
    expect(all.where((r) => r.empty), isEmpty);
  });

  group('watching', () {
    late DateTime now;
    late FakeEngine engine;
    late StreamController<CaptureEvent> capture;
    late CaptionSession session;
    late _Hub hub;
    late AlertStore store;
    late List<Alert> told;
    late List<Rule> rules;
    late RuleWatch watch;
    late List<Map<String, dynamic>> asked;
    late List<Map<String, Object?>> verdicts;

    void start(FakeAsync async, {String? dir}) {
      engine = FakeEngine();
      capture = StreamController<CaptureEvent>();
      asked = [];
      told = [];
      session = CaptionSession(
        target: CaptionTarget(id: 'r1', name: 'ملي راډیو', urls: const ['http://a/1']),
        engine: () => engine,
        capture: (url, {userAgent}) => capture.stream,
        clock: () => now,
      );
      hub = _Hub();
      store = AlertStore(dir: dir);
      watch = RuleWatch(
        hub: hub,
        rules: () => rules,
        store: store,
        judge: Judge(
          router: () => ModelRouter(apiKey: 'KEY'),
          client: MockClient((req) async {
            asked.add(jsonDecode(req.body) as Map<String, dynamic>);
            return _answer(verdicts);
          }),
        ),
        onAlert: told.add,
        clock: () => now,
      );
      session.start();
      async.flushMicrotasks();
      hub.list.add(session);
      hub.notify();
    }

    void elapse(FakeAsync async, Duration d) {
      final end = now.add(d);
      while (now.isBefore(end)) {
        now = now.add(const Duration(milliseconds: 100));
        async.elapse(const Duration(milliseconds: 100));
      }
    }

    void sound(FakeAsync async, Int16List pcm) {
      for (final b in blocks(pcm)) {
        capture.add(CapturePcm(Int16List.fromList(b)));
      }
      async.flushMicrotasks();
      elapse(async, const Duration(milliseconds: 200));
    }

    /// A finished line. (It ends with a full stop.)
    void say(FakeAsync async, String text) {
      engine.emit(FinalText(text));
      elapse(async, const Duration(seconds: 5));
    }

    setUp(() {
      now = DateTime(2026, 12, 22, 9);
      verdicts = [];
    });

    test('a word makes one warning, with its passage; repeats join it', () {
      fakeAsync((async) {
        rules = [
          const Rule(id: 'b', name: 'چاودنه', words: ['چاودنه', 'برید'], exclude: ['تمرین'], evidence: Evidence.text),
        ];
        start(async);
        sound(async, speechLike(5));
        say(async, 'د هوا حالات به ښه وي.');
        expect(store.all, isEmpty);
        say(async, 'په ښار کې چاودنه وشوه.');
        expect(store.all, hasLength(1));
        expect(told, hasLength(1));
        expect(store.all.single.text, contains('چاودنه وشوه'));
        expect(store.all.single.found, contains('چاودنه'));
        say(async, 'د برید مسوولیت چا نه دی منلی.');
        expect(store.all, hasLength(1));
        expect(store.all.single.count, 2);
        // Much later it is a new matter.
        elapse(async, const Duration(minutes: 2));
        say(async, 'دا د پوځ تمرین و، برید نه و.');
        expect(store.all, hasLength(1), reason: 'an exception');
        say(async, 'بل برید هم وشو.');
        expect(store.all, hasLength(2));
        watch.dispose();
      });
    });

    test('music that lasts makes a warning, a short tune does not', () {
      fakeAsync((async) {
        rules = [
          const Rule(id: 'm', name: 'موسیقي', sounds: {SoundEvent.music}, soundSeconds: 8, evidence: Evidence.text),
        ];
        start(async);
        sound(async, musicLike(6));
        elapse(async, const Duration(seconds: 2));
        expect(store.all, isEmpty);
        sound(async, musicLike(8));
        elapse(async, const Duration(seconds: 2));
        expect(store.all, hasLength(1));
        expect(store.all.single.sound, SoundEvent.music);
        watch.dispose();
      });
    });

    test('topics and moods are judged together, twice a minute at most', () {
      fakeAsync((async) {
        rules = [
          const Rule(id: 't', name: 'اوبه', topic: 'د اوبو کموالی', evidence: Evidence.text),
          const Rule(id: 'q', name: 'قهر', moods: {Mood.angry}, evidence: Evidence.text),
        ];
        start(async);
        sound(async, speechLike(5));
        verdicts = [
          {'p': 1, 'rule': 't', 'first': 2, 'last': 2, 'sure': 90, 'why': 'د اوبو شکایت کوي'},
          {'p': 1, 'rule': 'q', 'first': 1, 'last': 1, 'sure': 40, 'why': 'نه'},
          {'p': 7, 'rule': 't', 'first': 1, 'last': 1, 'sure': 99, 'why': 'no such passage'},
        ];
        say(async, 'سلام درنو اورېدونکو.');
        say(async, 'زموږ په کلي کې څاګانې وچې شوې دي.');
        elapse(async, const Duration(seconds: 40));
        expect(asked, hasLength(1));
        final text = jsonEncode(asked.single);
        expect(text, contains('د اوبو کموالی'));
        expect(text, contains('angry'));
        expect(store.all, hasLength(1));
        expect(store.all.single.ruleId, 't');
        expect(store.all.single.text, contains('څاګانې'));
        expect(store.all.single.why, 'د اوبو شکایت کوي');
        // Nobody spoke since: nothing is asked.
        elapse(async, const Duration(minutes: 3));
        expect(asked, hasLength(1));
        watch.dispose();
      });
    });

    test('sleeps when no channel is written', () {
      fakeAsync((async) {
        rules = const [];
        start(async);
        expect(async.periodicTimerCount, greaterThan(1));
        hub.list.clear();
        hub.notify();
        final n = async.periodicTimerCount;
        watch.dispose();
        expect(async.periodicTimerCount, n);
      });
    });
  });

  test('warnings and recordings are kept on the device; deleting can be undone', () async {
    final dir = await Directory.systemTemp.createTemp('alerts');
    addTearDown(() => dir.delete(recursive: true));
    Alert a(String id, {String? audio}) => Alert(
        id: id,
        ruleId: 'r',
        ruleName: 'اصل',
        icon: 'star',
        severity: Severity.urgent,
        channelId: 'c',
        channelName: 'چینل',
        at: DateTime(2026, 12, 22, 9, int.parse(id)),
        text: 'متن $id',
        audio: audio);
    final s = AlertStore(dir: dir.path);
    expect(await s.saveMedia('1.flac', Uint8List.fromList([1, 2, 3])), isTrue);
    final one = a('1', audio: '1.flac');
    s
      ..add(one)
      ..add(a('2'));
    s.remove(one);
    s.restore(one);
    await s.save();
    final again = AlertStore(dir: dir.path);
    await again.load();
    expect([for (final x in again.all) x.id], ['2', '1']);
    expect(again.all.last.audio, '1.flac');
    expect(File(again.files.pathOf('1.flac')!).existsSync(), isTrue);
    expect(await again.files.size(), greaterThan(3));
    again.all.first.kept = true;
    again.clear();
    expect([for (final x in again.all) x.id], ['2']);
    await again.save();
  });
}

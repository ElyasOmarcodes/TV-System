import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sammaa_school/core/batch.dart';
import 'package:sammaa_school/core/class_room.dart';
import 'package:sammaa_school/core/clip_sound.dart';
import 'package:sammaa_school/core/flac.dart';
import 'package:sammaa_school/core/keep.dart';
import 'package:sammaa_school/core/mixed.dart';
import 'package:sammaa_school/core/said.dart';
import 'package:sammaa_school/core/teacher.dart';
import 'package:sammaa_school/core/voice.dart';
import 'package:sammaa_school/core/wave.dart';
import 'package:sammaa_school/main.dart';
import 'package:sammaa_school/ui/lit.dart';
import 'package:sammaa_school/ui/look.dart';
import 'package:sammaa_school/ui/pieces.dart';
import 'package:sammaa_school/ui/strength.dart';
import 'package:sammaa_school/ui/words.dart';

const code = 'ABCDE-FGHJK';
const invite = 'me-sammaa-class.$code';

/// The class of `asr/ghag/classroom.py`, small.
class FakeClass {
  FakeClass({this.owner = false, this.can = const ['find', 'leave', 'overview', 'class', 'lines', 'read', 'text', 'try', 'cut', 'spell', 'trust', 'judge', 'queue', 'rights', 'packs', 'words']});
  final bool owner;

  /// Empty: a server of the first version.
  final List<String> can;

  /// What came with each sound, the last search, and what the owner decided.
  final sounds = <Map<String, dynamic>>[];
  Map<String, String> search = {};
  final rules = <String, dynamic>{'goal': 5.0, 'daily': 10, 'notice': '', 'radio': true};
  final person = <String, dynamic>{'name': 'احمد', 'on': true, 'trust': false};
  final lines = <Map<String, dynamic>>[];
  static final days = [for (var i = 0; i < 30; i++) i > 26 ? 4.0 : 0.0];
  final asked = <String>[];
  final clips = <Map<String, dynamic>>[
    for (var i = 0; i < 3; i++)
      {'id': 'c$i', 'who': 'p1', 'name': 'احمد', 'state': 'open', 'seconds': 4.0, 'lang': 'ps', 'draft': 'دا لومړی متن $i دی'.replaceAll('$i', 'څه'), 'kind': 'mic', 'title': 'غږ', 'db': 32},
  ];
  final got = BytesBuilder();
  int size = 0;

  /// Who else judges now, and clips another was faster with.
  final busy = <Map<String, dynamic>>[];
  final late = <Map<String, dynamic>>[];

  /// So many answers get lost first.
  int lost = 0;
  Map<String, dynamic>? order;

  Map<String, dynamic> told(String state) {
    final n = clips.where((c) => c['state'] == state).length;
    return {'clips': n, 'hours': n * 4 / 3600, 'langs': {'ps': n * 4 / 3600}, 'kinds': {'mic': n * 4 / 3600}, 'clean': n, 'noisy': 0, 'same': 0, 'change': 12.0};
  }

  late final client = MockClient((r) async {
    http.Response say(Object j, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(j)), status);
    if (r.url.host == 'huggingface.co') {
      return switch (r.url.path) {
        '/api/whoami-v2' => say({'name': 'me', 'auth': {'accessToken': {'role': 'read'}}}),
        '/api/spaces/me/sammaa-class' => say({'host': 'https://me-sammaa-class.hf.space'}),
        _ => say({}, 404),
      };
    }
    expect(r.url.host, 'me-sammaa-class.hf.space');
    final path = r.url.path;
    asked.add('${r.method} $path');
    if (r.headers['x-key'] != (owner ? 'hf_read' : code)) return say({'error': 'دا کوډ سم نه دی.'}, 401);
    final q = path.startsWith('/sound/') || r.body.isEmpty ? const <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    Map<String, dynamic> clip() => clips.firstWhere((c) => c['id'] == path.split('/')[2]);
    switch ((r.method, path)) {
      case ('GET', '/me'):
        return say({
          'role': owner ? 'owner' : 'worker', 'name': owner ? 'me' : 'احمد', 'owner': 'me', 'today': 0.0, 'radio': true,
          for (final s in ['open', 'waiting', 'yes', 'no']) s: told(s),
          'judge': person['judge'] == true, 'id': owner ? 'owner' : 'p1', 'rights': [for (final r in Right.values) if (owner || person[r.name] == true) r.name],
          'waiting_for_me': owner || person['judge'] == true ? told('waiting')['clips'] : 0,
          if (can.isNotEmpty) ...{'can': can, 'days': days, 'daily': rules['daily'], 'notice': rules['notice'], 'lines': lines.length},
        });
      case ('GET', '/clips'):
        final s = search = r.url.queryParameters;
        final of = [for (final c in clips) if (s['state']!.split(',').contains(c['state']) && '${c['text'] ?? c['draft']}'.contains(s['q'] ?? '')) c].skip(int.parse(s['first'] ?? '0')).toList();
        final packs = {for (final c in of) if (c['state'] == 'yes') c['order'] ?? 'next'};
        if (s['pack'] case final k?) of.removeWhere((c) => (c['order'] ?? 'next') != k);
        return say({'clips': of, 'of': of.length, 'hours': of.length * 4 / 3600, 'packs': [for (final k in packs) {'id': k, 'n': k == 'next' ? 2 : 1, 'clips': 1}]});
      case ('GET', '/queue'):
        return say({'of': told('waiting')['clips'], 'busy': busy, 'people': [if (told('waiting')['clips'] != 0) {'id': 'p1', 'name': 'احمد', 'on': true, 'waiting': told('waiting')}]});
      case ('DELETE', '/review'):
        return say({});
      case ('GET', '/review'):
        final all = [for (final c in clips) if ((owner || c['who'] != 'p1') && c['state'] == 'waiting') c];
        return say({'clips': all.take(owner ? 200 : 2).toList(), 'of': all.length});
      case ('GET', '/overview'):
        return say({
          for (final s in ['waiting', 'yes', 'no']) s: told(s),
          'days': {'yes': days, 'waiting': days, 'no': days}, 'people': 1, 'active': 1, 'lines': lines.length, 'rules': rules,
          'hard': [{'word': 'هماغه', 'heard': 'حکومت', 'lang': 'ps', 'n': 5}],
          'news': [{'who': 'p1', 'name': 'احمد', 'at': DateTime.now().millisecondsSinceEpoch ~/ 1000, 'clips': 3, 'hours': 0.01}],
        });
      case ('POST', '/class'):
        for (final e in q.entries) {
          if (e.value != null) rules[e.key] = e.value;
        }
        return say(rules);
      case ('GET', '/lines'):
        return say({'lines': lines, 'of': lines.length});
      case ('POST', '/lines'):
        final some = sentences(q['text'] as String);
        lines.addAll([for (final s in some) {'id': 'l${lines.length}${s.hashCode}', 'text': s, 'lang': q['lang'], 'read': 0}]);
        return say({'added': some.length, 'had': 0, 'bad': 0});
      case ('POST', '/spell'):
        return say({'words': [if ('${q['text']}'.contains('کښي')) {'word': 'کښي', 'better': 'کې'}]});
      case ('POST', '/leave'):
        clips.removeWhere((c) => (q['ids'] as List).contains(c['id']));
        return say({'clips': 1});
      case ('POST', '/radio'):
        return say({'clips': q['n']});
      case ('POST', '/people/p1'):
        for (final k in ['name', 'on', for (final r in Right.values) r.name]) {
          if (q[k] != null) person[k] = q[k];
        }
        return say({'invite': invite});
      case ('POST', '/sound'):
        size = q['size'] as int;
        sounds.add(q);
        got.clear();
        return say({'id': 's1'});
      case ('PUT', '/sound/s1'):
        final at = int.parse(r.url.queryParameters['at']!);
        if (at == got.length) got.add(r.bodyBytes);
        if (lost > 0) {
          lost--;
          throw const SocketException('gone');
        }
        return say({'state': got.length == size ? 'waiting' : 'coming', 'got': got.length});
      case ('GET', '/sound/s1'):
        return say({
          'state': got.length < size ? 'coming' : 'done', 'got': got.length, 'done': 0.95, 'clips': 3, 'heard': 'دا مې واورېدل',
          if (sounds.last['try'] == true) 'words': [['سلام', 0.1, 0.5, 0.97], ['نړۍ', 0.6, 1.0, 0.4]],
        });
      case ('POST', '/judge'):
        if (late.any((l) => (q['ids'] as List).contains(l['id']))) return say({'clips': 0, 'hours': 0, 'late': late});
        for (final c in clips) {
          if ((q['ids'] as List).contains(c['id']) || c['who'] == q['who']) {
            c['state'] = q['yes'] == true ? 'yes' : 'no';
            c['note'] = q['note'];
          }
        }
        return say({'clips': 1, 'hours': 0});
      case ('GET', '/people'):
        return say({
          'people': [
            {'id': 'p1', ...person, 'open': 0, 'judged': 4, 'days': days, 'last': DateTime.now().millisecondsSinceEpoch ~/ 1000, 'invite': invite, for (final s in ['waiting', 'yes', 'no']) s: told(s)},
          ],
        });
      case ('GET', '/training'):
        final n = told('yes');
        return say({
          'goal': 5.0, 'fresh': order == null ? n : told('none'), 'learnt': 0.0, 'waiting': told('waiting')['clips'], 'busy': null,
          'people': [if (order == null && n['clips'] != 0) {'id': 'p1', 'name': 'احمد', ...n}],
          'orders': [?order], 'next': order == null ? 1 : 2,
        });
      case ('POST', '/training'):
        order = {'id': 't1', 'n': 1, 'made': 1, 'state': 'ready', 'hours': 0.1, 'fresh': 2, 'people': ['احمد'], 'who': q['who']};
        return say(order!);
      case ('DELETE', '/training'):
        order = null;
        return say({'clips': 2});
      case ('GET', _) when path.endsWith('/words'):
        return say({'at': [for (var i = 0; i < '${clip()['draft']}'.split(' ').length; i++) ...[i * 100, i * 100 + 80]]});
      case ('GET', _) when path.endsWith('/sound'):
        return http.Response.bytes(File('test/voice.flac').readAsBytesSync(), 200);
      case ('POST', _) when path.endsWith('/cut'):
        clip()['seconds'] = (q['to'] as num) - (q['from'] as num);
        return say(clip());
      case ('POST', _) when path.startsWith('/clip/'):
        final text = q['text'] as String;
        if (text.contains('۲')) return say({'error': 'عددونه په کلمو ولیکئ.'}, 422);
        clip().addAll({'text': text, 'lang': q['lang'], 'state': owner ? 'yes' : 'waiting', 'change': 10.0});
        return say(clip());
      case ('DELETE', _) when path.startsWith('/clip/'):
        clip()['state'] = 'skip';
        return say({});
    }
    return say({'error': 'نشته: $path'}, 404);
  });
}

Future<Teacher> teacher(FakeClass c, {Map<String, Object> prefs = const {}, String? dir, http.Client? client}) async {
  SharedPreferences.setMockInitialValues(prefs);
  return Teacher(await Keep.load(), dir: dir, client: client ?? c.client, pause: Duration.zero);
}

const joined = {'server': 'https://me-sammaa-class.hf.space', 'code': code};
const asOwner = {'server': 'https://me-sammaa-class.hf.space', 'token': 'hf_read'};

Future<void> show(WidgetTester t, Teacher teacher, {Size size = const Size(390, 844), bool night = false}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  teacher.keep.light.value = night ? 'dark' : 'light';
  await t.pumpWidget(School(teacher, sound: false, still: true));
  await settle(t);
}

/// (Turning marks never come to rest: pump, do not settle.)
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

/// Scrolls to what a list has not even built yet.
Future<void> reach(WidgetTester t, Finder it, {bool last = false, bool up = false}) async {
  final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down && !w.excludeFromSemantics);
  await t.scrollUntilVisible(it, up ? -150 : 150, scrollable: last ? list.last : list.first);
  // In the middle: a head floats over the top, and a bar over the bottom.
  await Scrollable.ensureVisible(t.element(it), alignment: 0.5);
  await settle(t);
}

Finder named(String tip) => find.byWidgetPredicate((w) => w is Tooltip && w.message == tip);

class SilentMic extends Microphone {
  bool closed = false;
  @override
  Future<Stream<Uint8List>?> open() async => Stream.periodic(const Duration(milliseconds: 100), (_) {
        final b = ByteData(3200);
        for (var i = 0; i < 1600; i++) {
          b.setInt16(i * 2, i.isEven ? 6000 : -6000, Endian.little);
        }
        return b.buffer.asUint8List();
      });
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> close() async => closed = true;
}

void main() {
  test('an invitation is found in the message it came in', () {
    for (final m in [invite, invite.toLowerCase(), 'سلام احمد!\n۳. دا بلنه پکې ولیکئ:\n$invite\n', ' me-sammaa-class . ABCDE - FGHJK ']) {
      expect(readInvite(m), (server: 'https://me-sammaa-class.hf.space', code: code), reason: m);
    }
    for (final m in ['', 'ABCDE-FGHJK', 'سلام', 'me-class.ABCDE-FGHJKL']) {
      expect(readInvite(m), isNull, reason: m);
    }
  });

  test('changed words are marked, the others are not', () {
    expect(changed('یو دوه درې'.split(' '), 'یو دوه څلور درې'.split(' ')), [false, false, true, false]);
    expect(changed('یو دوه درې'.split(' '), 'یو درې'.split(' ')), [false, false]);
    expect(changed('a b c'.split(' '), 'a x c'.split(' ')), [false, true, false]);
  });

  test('a file goes up in parts, and goes on where the line broke', () async {
    final c = FakeClass()..lost = 2;
    final t = await teacher(c, prefs: joined);
    final bytes = Uint8List.fromList([for (var i = 0; i < ClassRoom.part * 2 + 100; i++) i % 251]);
    t.send(XFile.fromData(bytes, name: 'a.mp3'), 'a.mp3');
    while (t.sending.single.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(t.sending.single.error, isNull);
    expect(t.sending.single.state, SendState.done);
    expect(t.sending.single.clips, 3);
    expect(c.got.takeBytes(), bytes);
  });

  test('a recording waits on the disk until it has arrived', () async {
    final dir = Directory.systemTemp.createTempSync('teach');
    addTearDown(() => dir.deleteSync(recursive: true));
    final c = FakeClass();
    final mic = SilentMic();
    final v = VoiceRecording(mic);
    await v.start();
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await v.pause();
    final before = v.length;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(v.length, before);
    expect(v.peak, greaterThan(0.5));
    await v.stop();
    expect(mic.closed, isTrue);

    // No line: it stays, also for the next run of the app.
    final off = await teacher(c, prefs: joined, dir: dir.path, client: MockClient((_) async => throw const SocketException('no')));
    await off.sendVoice(v);
    while (off.sending.single.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(off.sending.single.again, isTrue);
    expect(dir.listSync(), hasLength(1));
    off.dispose();

    final again = await teacher(c, prefs: joined, dir: dir.path);
    await again.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    while (again.sending.single.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(again.sending.single.state, SendState.done);
    expect(String.fromCharCodes(c.got.takeBytes().take(4)), 'fLaC');
    expect(dir.listSync(), isEmpty);
  });

  test('the picture of a sound is read out of its FLAC file', () {
    // Silence, a loud second, silence, a quiet one.
    final pcm = Int16List(16000 * 4);
    for (var i = 0; i < pcm.length; i++) {
      final loud = switch (i ~/ 16000) { 1 => 20000, 3 => 2500, _ => 0 };
      pcm[i] = (loud * math.sin(i / 9) + (i * 7919 % 13) - 6).round();
    }
    for (final keep in [null, 40]) {
      final w = waveOf(flacBytes(pcm, sampleRate: 16000, keep: keep), bars: 8)!;
      expect(w[2], greaterThan(0.99));
      expect(w[0], lessThan(0.05));
      expect(w[6], inInclusiveRange(0.2, 0.4));
    }
    expect(waveOf(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('a FLAC file of the real server is read to the last sample', () {
    final want = jsonDecode(File('test/voice.json').readAsStringSync()) as List;
    final got = waveOf(File('test/voice.flac').readAsBytesSync(), bars: want.length)!;
    for (var i = 0; i < want.length; i++) {
      expect(got[i], closeTo(want[i] as num, 0.002), reason: 'bar $i');
    }
  });

  test('every word of another writing has its time', () {
    final said = Said.of('دا یوه ښه خبره ده', [0, 40, 50, 90, 100, 140, 150, 190, 200, 240])!;
    expect(said.when(['دا', 'یوه', 'ښه', 'خبره،', 'ده.']), said.spans); // marks are not heard
    // A new word shares the time of what stood there; what was left out is passed over.
    final other = said.when('دا یوه ډېره ښه ده'.split(' '));
    expect(other, hasLength(5));
    expect((other[0], other[1], other[3], other[4]), (said.spans[0], said.spans[1], said.spans[2], said.spans[4]));
    expect(other[2].from, 0.9);
    expect(other[2].to, 1.0);
    for (final text in ['بل', 'هېڅ یو نه دی ورته متن اوږد']) {
      final all = said.when(text.split(' '));
      expect(all.first.from, 0);
      expect(all.last.to, closeTo(2.4, 1e-9));
      for (var i = 1; i < all.length; i++) {
        expect(all[i].from, closeTo(all[i - 1].to, 1e-9));
      }
    }
    expect(Said.of('دا بله ده', [0, 40]), isNull); // of another text
    expect([-1.0, 0.0, 0.42, 0.45, 1.2, 2.8, 2.9].map((t) => wordAt(said.spans, t)), [null, 0, 0, 1, 2, 4, null]);
  });

  test('without times the words are laid over the moments one speaks', () {
    // A second of silence, a loud one, a second of silence, a loud one.
    final pcm = Int16List(16000 * 4);
    for (var i = 0; i < pcm.length; i++) {
      pcm[i] = ((i ~/ 16000).isOdd ? 20000 * math.sin(i / 9) : i * 7919 % 13 - 6).round();
    }
    final s = Said.guess('یوه دوه درې پنځه', flacBytes(pcm, sampleRate: 16000), 4)!.spans;
    expect(s[0].from, closeTo(1, 0.15));
    expect(s[1].to, lessThan(2.2));
    expect(s[2].from, greaterThan(1.9));
    expect(s[3].to, closeTo(4, 0.15));
    expect(Said.guess('یوه', Uint8List(4), 4), isNull);
  });

  test('who may what is told in one word', () {
    expect([roleOf(true, {}), roleOf(false, {}), roleOf(false, {Right.trust}), roleOf(false, {Right.judge, Right.trust}), roleOf(false, {...Right.values}), roleOf(false, {Right.lines})],
        ['مدیر', 'کارکوونکی', 'کارکوونکی', 'کتونکی', 'مرستیال مدیر', 'همکار، ځانګړي واکونه لري']);
  });

  test('the flowing colours: a strong phone, a weak one, and one to be tried', () async {
    const gb = 1000 * 1000 * 1000;
    expect(Strength.byMemory(15 * gb), isTrue);
    expect(Strength.byMemory(8 * gb), isNull);
    expect(Strength.byMemory(null), isNull);
    expect(Strength.byMemory(15 * gb, weak: true), isFalse);
    expect(Strength.stumbles([for (var i = 0; i < 100; i++) i < 8 ? 30 : 5], 16.7), isFalse);
    expect(Strength.stumbles([for (var i = 0; i < 100; i++) i < 20 ? 30 : 5], 16.7), isTrue);
    // On from before there was a judge: judged anew. Chosen since: it stays.
    SharedPreferences.setMockInitialValues({'flow': true});
    expect((await Keep.load()).flow.value, isFalse);
    SharedPreferences.setMockInitialValues({'flow': true, 'flowBy': 'person'});
    expect((await Keep.load()).flow.value, isTrue);
  });

  test('numbers are written as people here write them', () {
    expect(howLong(40 / 3600), '۴۰ ثانیې');
    expect(howLong(0.2), '۱۲ دقیقې');
    expect(howLong(1.44), '۱٫۴ ساعته');
    expect(howMany(5.0), '۵');
  });

  testWidgets('a person comes in, corrects a clip, leaves one out and brings it back', (t) async {
    final c = FakeClass();
    await show(t, await teacher(c));
    await t.tap(find.byKey(const Key('i-worker')));
    await settle(t);
    await t.enterText(find.byKey(const Key('invite')), 'me-sammaa-class.WRONG-WRONG');
    await t.tap(find.byKey(const Key('join')));
    await settle(t);
    expect(find.text('دا کوډ سم نه دی.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('invite')), 'بلنه: $invite');
    await t.tap(find.byKey(const Key('join')));
    await settle(t);
    expect(find.textContaining('پخیر، احمد'), findsOneWidget);
    expect(find.text('۳ ټوټې سمون ته په تمه دي'), findsOneWidget);
    for (final his in ['کتنه', 'کسان', 'روزنه']) {
      expect(find.text(his), findsNothing); // what is the owner's is not shown
    }

    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    expect(find.text('۳ ټوټې پاتې'), findsOneWidget);
    await t.enterText(find.byKey(const Key('clip-text')), 'په ۲۰ بجو');
    await t.tap(find.byKey(const Key('clip-send')));
    await settle(t);
    expect(find.text('عددونه په کلمو ولیکئ.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('clip-text')), 'په شلو بجو');
    await t.tap(find.byKey(const Key('clip-send')));
    await settle(t);
    expect(c.clips.first['text'], 'په شلو بجو');
    expect(find.text('۲ ټوټې پاتې'), findsOneWidget);

    await t.tap(find.byKey(const Key('clip-skip')));
    await settle(t);
    expect(find.text('۱ ټوټې پاتې'), findsOneWidget);
    await t.tap(find.text('بېرته یې راوله'));
    await settle(t);
    expect(find.text('۲ ټوټې پاتې'), findsOneWidget);
    expect(c.asked.where((a) => a.startsWith('DELETE')), isEmpty);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(const Key('clip-send')));
      await settle(t);
    }
    expect(find.text('مننه! ټولې ټوټې مو سمې کړې'), findsOneWidget);
    await t.pump(const Duration(seconds: 8));
  });

  test('pieces that came together stay together, the newest file first', () {
    Piece p(String id, String title, int made, {String kind = 'file', int place = 0, String state = 'open'}) =>
        Piece({'id': id, 'who': 'o', 'state': state, 'kind': kind, 'title': title, 'made': made, 'place': place, 'places': place == 0 ? 0 : 9});
    final all = batches([p('a', 'x.mp3', 1000), p('b', 'x.mp3', 1001), p('c', 'y.mp3', 5000), p('d', 'x.mp3', 9000), p('r', 'BBC', 700, kind: 'radio'), p('s', 'RTA', 701, kind: 'radio')],
        [p('e', 'y.mp3', 5000, place: 7, state: 'yes')]);
    expect([for (final b in all) [for (final o in b.open) o.id].join()], ['d', 'c', 'ab', 'rs']);
    expect(all[1].done.single.id, 'e');
    expect(all[2].numberOf(all[2].open[1]), 2);
    expect(all[1].numberOf(all[1].done.single), 7);
    expect(all[1].of, 9);
  });

  testWidgets('any piece of any file is opened from the list; what was begun stays', (t) async {
    final c = FakeClass(owner: true);
    c.clips.clear();
    for (final (file, made, n) in [('پخوانی.mp3', 1000, 3), ('نوی.mp3', 9000, 41)]) {
      for (var i = 1; i <= n; i++) {
        c.clips.add({'id': '$made-$i', 'who': 'owner', 'state': 'open', 'seconds': 4.0, 'lang': 'ps', 'draft': 'متن ${digits(i)}'.replaceAll(RegExp('[۰-۹]'), 'څه'), 'kind': 'file', 'title': file, 'made': made, 'place': i, 'places': n, 'db': 32});
      }
    }
    await show(t, await teacher(c, prefs: asOwner));
    await reach(t, find.byKey(const Key('bring')));
    await t.tap(find.byKey(const Key('bring')));
    await settle(t);
    await t.tap(find.text('متن سم کړئ').last);
    await settle(t);
    expect(find.text('ټولې ټوټې'), findsOneWidget);
    expect(find.text('نوی.mp3'), findsOneWidget);
    expect(find.text('۴۱ ټوټې · ۴۱ پاتې', findRichText: true).evaluate().length + find.textContaining('۴۱ پاتې').evaluate().length, greaterThan(0));
    await reach(t, find.byKey(const Key('piece-9000-41')));
    await t.tap(find.byKey(const Key('piece-9000-41')));
    await settle(t);
    expect(find.text('ټوټه ۴۱ له ۴۱'), findsOneWidget);
    expect(c.search['who'], 'owner'); // not the open work of others

    // Back by one: what was written waits.
    await t.enterText(find.byKey(const Key('clip-text')), 'نیم متن');
    await t.tap(find.byKey(const Key('before')));
    await settle(t);
    expect(find.text('ټوټه ۴۰ له ۴۱'), findsOneWidget);
    await t.tap(find.byKey(const Key('after')));
    await settle(t);
    expect(find.text('نیم متن'), findsOneWidget);
    await t.tap(find.byKey(const Key('clip-send')));
    await settle(t);
    expect(c.clips.last['text'], 'نیم متن');
    expect(c.clips.where((x) => x['state'] == 'open'), hasLength(43)); // the forty before it were left alone
    // The other file comes after this one.
    expect(find.text('ټوټه ۱ له ۳'), findsOneWidget);

    await t.tap(find.byKey(const Key('list')));
    await settle(t);
    await t.tap(find.byKey(const Key('piece-1000-2')));
    await settle(t);
    expect(find.text('ټوټه ۲ له ۳'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  test('a text with several languages keeps its marks', () {
    const said = 'هغه وویل <ar>بسم الله</ar> او بیا';
    expect(plain(said), 'هغه وویل بسم الله او بیا');
    expect(languagesIn(said, 'ps'), ['ps', 'ar']);
    final paper = Paper()..load(said, 'ps');
    expect(paper.text, plain(said));
    expect(paper.written('ps'), said);
    expect(paper.own.contains('الله'), isFalse);
    // Written before it, inside it, at its end, and behind it.
    paper.value = TextEditingValue(text: paper.text.replaceFirst('هغه', 'هغه بیا'));
    paper.value = TextEditingValue(text: paper.text.replaceFirst('بسم الله', 'بسم ټول الله'));
    paper.value = TextEditingValue(text: paper.text.replaceFirst('الله', 'اللهم'));
    paper.value = TextEditingValue(text: paper.text.replaceFirst('اللهم ', 'اللهم، '));
    expect(paper.written('ps'), 'هغه بیا وویل <ar>بسم ټول اللهم،</ar> او بیا');
    paper.swap('بیا', 'وروسته');
    expect(paper.written('ps'), 'هغه وروسته وویل <ar>بسم ټول اللهم،</ar> او وروسته');
    paper.speak(0, paper.text.length, null);
    expect(paper.written('ps'), paper.text);
    paper.dispose();
  });

  testWidgets('one goes back to what was sent, and mends it', (t) async {
    final c = FakeClass();
    await show(t, await teacher(c, prefs: joined));
    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    final field = find.byKey(const Key('clip-text'));
    await t.enterText(field, 'لومړی متن');
    await t.tap(find.byKey(const Key('clip-send')));
    await settle(t);
    expect(c.clips[0]['text'], 'لومړی متن');
    expect(find.text('۲ ټوټې پاتې'), findsOneWidget);
    await t.tap(find.byKey(const Key('before')));
    await settle(t);
    expect(t.widget<TextField>(field).controller!.text, 'لومړی متن');
    expect(find.textContaining('مو لېږلې ده'), findsOneWidget);
    await t.enterText(field, 'لومړی متن، سم شوی.');
    await t.tap(find.byKey(const Key('clip-send')));
    await settle(t);
    expect(c.clips[0]['text'], 'لومړی متن، سم شوی.');
    expect(find.text('۲ ټوټې پاتې'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(const Key('clip-send')));
      await settle(t);
    }
    await t.pump(const Duration(seconds: 3));
    await t.tap(find.byKey(const Key('again')));
    await settle(t);
    expect(find.byKey(const Key('clip-text')), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('words of another language are marked, by touch and by selection', (t) async {
    final c = FakeClass(can: const ['find', 'spell', 'mix']);
    await show(t, await teacher(c, prefs: joined));
    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    final field = find.byKey(const Key('clip-text'));
    await t.enterText(field, 'هغه وویل بسم الله الرحمن او thanks بیا');
    await settle(t);
    await reach(t, find.byKey(const Key('mix')));
    await t.tap(find.byKey(const Key('mix')));
    await settle(t);
    await t.tap(find.byKey(const Key('word-2')));
    await t.pump();
    await t.longPress(find.byKey(const Key('word-4')));
    await t.pump();
    await t.tap(find.byKey(const Key('mix-ok')));
    await settle(t);
    await t.drag(find.byType(Scrollable).first, const Offset(0, 300));
    await settle(t);
    final paper = t.widget<TextField>(field).controller! as Paper;
    paper.selection = TextSelection(baseOffset: paper.text.indexOf('thanks'), extentOffset: paper.text.indexOf('thanks') + 6);
    await t.pump();
    await t.tap(find.byKey(const Key('part-en')));
    await t.pump();
    await t.tap(find.byKey(const Key('clip-send')));
    await settle(t);
    expect(c.clips[0]['text'], 'هغه وویل <ar>بسم الله الرحمن</ar> او <en>thanks</en> بیا');
    await t.tap(find.byKey(const Key('before')));
    await settle(t);
    expect((t.widget<TextField>(field).controller! as Paper).written('ps'), c.clips[0]['text']);
  });

  testWidgets('the arrow keys go where they point', (t) async {
    final c = FakeClass();
    await show(t, await teacher(c, prefs: joined));
    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    final field = find.byKey(const Key('clip-text'));
    await t.tap(field);
    await t.enterText(field, 'سلام نړۍ');
    final paper = t.widget<TextField>(field).controller!..selection = const TextSelection.collapsed(offset: 3);
    await t.pump();
    double x() {
      final e = t.state<EditableTextState>(find.descendant(of: field, matching: find.byType(EditableText))).renderEditable;
      return e.getLocalRectForCaret(paper.selection.extent).left;
    }

    final from = x();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(paper.selection.baseOffset, 4);
    expect(x(), lessThan(from));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(paper.selection.baseOffset, 2);
    expect(x(), greaterThan(from));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect((paper.selection.baseOffset, paper.selection.extentOffset), (2, 3));
    // English runs the other way.
    await reach(t, find.text('انګلیسي').first);
    await t.tap(find.text('انګلیسي').first);
    await settle(t);
    await t.tap(field);
    paper.selection = const TextSelection.collapsed(offset: 3);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(paper.selection.baseOffset, 2);
  });

  testWidgets('a worker who may judge hears the work of others, lot after lot', (t) async {
    final c = FakeClass(can: const ['find', 'judge', 'mix']);
    c.person['judge'] = true;
    for (final x in c.clips) {
      x['state'] = 'waiting';
      x['who'] = 'p2';
      x['name'] = 'مریم';
      x['text'] = 'متن ${x['id']}';
    }
    await show(t, await teacher(c, prefs: joined));
    await reach(t, find.byKey(const Key('judge')));
    await t.tap(find.byKey(const Key('judge')));
    await settle(t);
    expect(find.text('ټوټه ۱ له ۲'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert_rounded), findsNothing);
    await t.tap(find.text('سم کړئ'));
    await settle(t);
    await t.enterText(find.byKey(const Key('clip-text')), 'سم شوی متن');
    await t.tap(find.byKey(const Key('clip-send')));
    await settle(t);
    expect(c.clips[0]['text'], 'سم شوی متن');
    c.clips[0]['state'] = 'yes';
    await t.tap(find.byKey(const Key('judge-yes')));
    await settle(t);
    expect(c.clips[1]['state'], 'yes');
    await t.pump(const Duration(seconds: 3));
    await t.tap(find.byKey(const Key('more')));
    await settle(t);
    expect(find.text('ټوټه ۱ له ۱'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('the owner goes back to a piece that was accepted', (t) async {
    final c = FakeClass(owner: true);
    for (final x in c.clips) {
      x['state'] = 'waiting';
      x['text'] = 'متن ${x['id']}';
    }
    await show(t, await teacher(c, prefs: asOwner));
    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    await t.tap(find.byKey(const Key('hear-p1')));
    await settle(t);
    await t.tap(find.byKey(const Key('judge-yes')));
    await settle(t);
    expect(c.clips[0]['state'], 'yes');
    expect(find.text('ټوټه ۲ له ۳'), findsOneWidget);
    await t.tap(find.byKey(const Key('before')));
    await settle(t);
    expect(find.text('ټوټه ۱ له ۳'), findsOneWidget);
    expect(find.text('دا مو مخکې منلې ده.'), findsOneWidget);
    await t.tap(find.byKey(const Key('after')));
    await settle(t);
    await t.tap(find.byKey(const Key('after')));
    await settle(t);
    await t.tap(find.byKey(const Key('judge-yes')));
    await settle(t);
    expect(find.text('ټوټه ۲ له ۳'), findsOneWidget); // the one that was passed over
  });

  testWidgets('the owner judges, orders the training, and takes it back', (t) async {
    final c = FakeClass(owner: true);
    for (final x in c.clips) {
      x.addAll({'state': 'waiting', 'text': 'دا سم متن څه دی', 'change': 10.0, 'sent': 1});
    }
    final who = await teacher(c);
    await show(t, who);
    await t.tap(find.byKey(const Key('i-owner')));
    await settle(t);
    await t.enterText(find.byKey(const Key('owner-token')), ' hf_read ');
    await t.tap(find.byKey(const Key('join')));
    await settle(t);
    expect(who.keep.server.value, 'https://me-sammaa-class.hf.space');
    expect(who.keep.token.value, 'hf_read');
    expect(find.text('۳ ټوټې کتنې ته په تمه دي'), findsOneWidget);

    // The board says what comes next, one step after another.
    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    await t.tap(find.byKey(const Key('hear-p1')));
    await settle(t);
    expect(find.text('ټوټه ۱ له ۳'), findsOneWidget);
    await t.tap(find.byKey(const Key('judge-yes')));
    await settle(t);
    await t.tap(find.byKey(const Key('judge-no')));
    await settle(t);
    await t.tap(find.text('متن سم نه دی'));
    await settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.enter); // the keyboard of a laptop says yes too
    await settle(t);
    expect([for (final x in c.clips) x['state']], ['yes', 'no', 'yes']);
    expect(c.clips[1]['note'], 'متن سم نه دی');
    expect(find.text('۲ ومنل شوې، ۱ رد شوې.'), findsOneWidget);
    await t.tap(find.text('بېرته'));
    await settle(t);
    expect(find.text('ټول کار مو کتلی دی'), findsOneWidget);
    await t.tap(find.byKey(const Key('tab-home')));
    await settle(t);
    expect(find.text('ټول کار مو کتلی دی'), findsOneWidget);

    await reach(t, find.byKey(const Key('open-training')));
    await t.tap(find.byKey(const Key('open-training')));
    await settle(t);
    await reach(t, find.byKey(const Key('order')));
    await t.tap(find.byKey(const Key('order')));
    await settle(t);
    await t.tap(find.text('بیا هم یې چمتو کړئ')); // far from five hours: asked first
    await settle(t);
    expect(c.order!['who'], ['p1']);
    expect(find.text('Save Version ټک کړئ'), findsOneWidget);
    await reach(t, find.text('دا روزنه لغوه کړئ'));
    await t.tap(find.text('دا روزنه لغوه کړئ'));
    await settle(t);
    await t.tap(find.text('لغوه یې کړئ'));
    await settle(t);
    expect(c.order, isNull);
    await t.pump(const Duration(seconds: 5));
  });

  for (final (name, size, letters, night) in const [
    ('a small phone', Size(340, 640), 1.0, false),
    ('large letters and the night', Size(390, 780), 1.45, true),
    ('a tablet', Size(820, 1100), 1.0, false),
    ('a window', Size(1300, 820), 1.0, false),
  ]) {
    testWidgets('every page of the owner fits: $name', (t) async {
      final c = FakeClass(owner: true)
        ..order = {
          'id': 't1', 'made': 1, 'state': 'done', 'hours': 5.2, 'fresh': 900, 'people': ['احمد', 'زرغونه'], 'started': 1, 'ended': 2, 'better': true,
          'before': {'ps': 22.9, 'fa': 9.5, 'ar': 10.5, 'en': 11.3}, 'after': {'ps': 21.4, 'fa': 9.6, 'ar': 11.2, 'en': 11.3},
        };
      c.clips[0]['state'] = 'waiting';
      c.clips[1]['state'] = 'yes';
      c.lines.add({'id': 'l1', 'text': 'دا یوه جمله ده', 'lang': 'ps', 'read': 2});
      final who = await teacher(c, prefs: asOwner);
      who.keep.letters.value = letters;
      await show(t, who, size: size, night: night);
      final wide = size.width >= 900;
      Future<void> back() async {
        await t.tap(find.byKey(const Key('back')).last);
        await settle(t);
      }

      for (final place in ['review', 'people', 'training', 'work', 'library', 'lines', 'try', 'settings']) {
        final room = const {'work': 'teach', 'try': 'trial'}[place] ?? place;
        final way = find.byKey(Key(wide ? 'room-$room' : 'open-$place'));
        await reach(t, way);
        await t.tap(way);
        await settle(t);
        switch (place) {
          case 'review':
            await t.tap(find.byKey(const Key('hear-all')));
            await settle(t);
            expect(find.byKey(const Key('judge-yes')), findsOneWidget);
            await back();
          case 'people':
            await t.tap(find.byKey(const Key('person-p1')));
            await settle(t);
            for (var i = 0; i < 4; i++) {
              await t.drag(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down && !w.excludeFromSemantics).last, const Offset(0, -400));
              await settle(t);
            }
            await back();
          case 'library':
            expect(find.byKey(const Key('search')), findsOneWidget);
            await t.tap(find.byKey(const Key('filter')));
            await settle(t);
            await reach(t, find.text('وښایئ'), last: true);
            await t.tap(find.text('وښایئ'));
            await settle(t);
          default:
            for (var i = 0; i < 5; i++) {
              await t.drag(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down && !w.excludeFromSemantics).last, const Offset(0, -500));
              await settle(t);
            }
        }
        if (wide) continue;
        const tabs = {'review', 'people', 'training'};
        if (tabs.contains(place)) {
          await t.tap(find.byKey(const Key('tab-home')));
          await settle(t);
        } else {
          await back();
        }
      }
      await t.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('a first server without the new abilities: the rest works', (t) async {
    final c = FakeClass(owner: true, can: const []);
    c.clips[0]['state'] = 'waiting';
    await show(t, await teacher(c, prefs: asOwner));
    expect(find.text('۱ ټوټې کتنې ته په تمه دي'), findsOneWidget);
    expect(c.asked, isNot(contains('GET /overview')));
    for (final place in ['lines', 'try']) {
      await reach(t, find.byKey(Key('open-$place')));
      await t.tap(find.byKey(Key('open-$place')));
      await settle(t);
      expect(find.text('دا برخه نوی سرور غواړي'), findsOneWidget);
      await t.tap(find.byKey(const Key('back')));
      await settle(t);
    }
  });

  testWidgets('a card is thrown: right is yes, left is no with a reason, a little is nothing', (t) async {
    final c = FakeClass(owner: true);
    for (final x in c.clips) {
      x.addAll({'state': 'waiting', 'text': 'دا سم متن څه دی', 'change': 10.0, 'sent': 1});
    }
    final who = await teacher(c, prefs: asOwner);
    await show(t, who);
    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    await t.tap(find.byKey(const Key('hear-all')));
    await settle(t);
    final card = find.textContaining('سمّاع لیکلي وو');
    await t.drag(card, const Offset(60, 0));
    await settle(t);
    expect(c.clips[0]['state'], 'waiting');
    await t.drag(card, const Offset(220, 0));
    await settle(t);
    expect(c.clips[0]['state'], 'yes');
    await t.drag(card, const Offset(-220, 0));
    await settle(t);
    await t.tap(find.text('غږ ښه نه اورېدل کېږي'));
    await settle(t);
    expect(c.clips[1], containsPair('note', 'غږ ښه نه اورېدل کېږي'));
    await t.tap(named('مخکینۍ ټوټه'));
    await settle(t);
    expect(find.text('دا مو مخکې رد کړې ده.'), findsOneWidget);
    await t.tap(find.byKey(const Key('judge-yes')));
    await settle(t);
    expect(c.clips[1]['state'], 'yes');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('search, filters, and many at once', (t) async {
    final c = FakeClass(owner: true);
    c.clips[0].addAll({'state': 'yes', 'text': 'کابل ښکلی دی'});
    c.clips[1].addAll({'state': 'waiting', 'text': 'هرات لرې دی'});
    c.clips[2].addAll({'state': 'waiting', 'text': 'کندهار ګرم دی'});
    await show(t, await teacher(c, prefs: asOwner), size: const Size(1300, 820));
    await t.tap(find.byKey(const Key('room-library')));
    await settle(t);
    expect(find.textContaining('۳ ټوټې'), findsOneWidget);
    await t.enterText(find.byKey(const Key('search')), 'کابل');
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
    expect(c.search['q'], 'کابل');
    expect(find.text('کابل ښکلی دی'), findsOneWidget);
    expect(find.text('هرات لرې دی'), findsNothing);
    await t.tap(named('پاک'));
    await settle(t);
    await t.tap(find.byKey(const Key('filter')));
    await settle(t);
    await t.tap(find.text('شور لري'));
    await settle(t);
    await t.tap(find.text('وښایئ'));
    await settle(t);
    expect(c.search['about'], 'noisy');
    await t.longPress(find.text('هرات لرې دی'));
    await settle(t);
    await t.tap(find.text('کندهار ګرم دی'));
    await settle(t);
    expect(find.text('۲ ټاکل شوې'), findsOneWidget);
    await t.tap(named('ومنئ'));
    await settle(t);
    expect([for (final x in c.clips) x['state']], ['yes', 'yes', 'yes']);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('spelling, letters, the text of the model, and cutting', (t) async {
    final c = FakeClass();
    c.clips[0]['doubt'] = [1];
    await show(t, await teacher(c, prefs: joined));
    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    final field = find.byKey(const Key('clip-text'));
    String text() => t.widget<TextField>(field).controller!.text;
    await t.enterText(field, 'په کور کښي');
    await t.pump(const Duration(milliseconds: 800));
    await settle(t);
    await reach(t, find.text('ښه املا'));
    expect(find.text('ښه املا'), findsOneWidget);
    await reach(t, find.textContaining('کې', findRichText: true).last, last: true);
    await t.tap(find.textContaining('کې', findRichText: true).last);
    await settle(t);
    expect(text(), 'په کور کې');
    await t.tap(find.text('ښ').last);
    await settle(t);
    expect(text(), 'په کور کېښ');
    await t.tap(find.text('د سمّاع متن'));
    await settle(t);
    expect(text(), c.clips[0]['draft']);
    await t.tap(named('غږ لنډ کړئ'));
    await settle(t);
    await t.dragFrom(t.getTopLeft(find.byKey(const Key('sound'))) + const Offset(20, 90), const Offset(120, 0));
    await settle(t);
    await t.tap(find.byKey(const Key('cut-ok')));
    await settle(t);
    expect(c.asked, contains('POST /clip/c0/cut'));
    expect(c.clips[0]['seconds'], lessThan(3.5));
    await t.pump(const Duration(seconds: 8));
  });

  testWidgets('sentences are brought in by the owner and read aloud by the others', (t) async {
    final c = FakeClass(owner: true);
    await show(t, await teacher(c, prefs: asOwner), size: const Size(1300, 820));
    await t.tap(find.byKey(const Key('room-lines')));
    await settle(t);
    await t.tap(find.byKey(const Key('add-lines')));
    await settle(t);
    await t.enterText(find.byKey(const Key('lines-text')), 'نن هوا ښه ده. زموږ کلی ډېر ښکلی دی.');
    await settle(t);
    await t.tap(find.text('۲ جملې زیاتې کړئ'));
    await settle(t);
    expect([for (final l in c.lines) l['text']], ['نن هوا ښه ده', 'زموږ کلی ډېر ښکلی دی']);
    await t.pump(const Duration(seconds: 5));
    await t.pumpWidget(const SizedBox());

    final w = FakeClass()..lines.addAll(c.lines);
    for (final x in w.clips) {
      x['state'] = 'yes';
    }
    final who = (await teacher(w, prefs: joined))..microphone = SilentMic.new;
    await show(t, who);
    await t.tap(find.byKey(const Key('next'))); // the day's goal is not reached: read
    await settle(t);
    expect(find.text('نن هوا ښه ده'), findsOneWidget);
    await t.tap(find.byKey(const Key('read')));
    for (var i = 0; i < 15; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.byKey(const Key('read')));
    await settle(t);
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('read-send')));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await settle(t);
    expect(w.sounds.single, containsPair('read', 'نن هوا ښه ده'));
    expect(find.text('زموږ کلی ډېر ښکلی دی'), findsOneWidget);
    expect(find.text('سمّاع واورېدل: دا مې واورېدل'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('the model is tried, and nothing is kept', (t) async {
    final c = FakeClass();
    final who = (await teacher(c, prefs: joined))..microphone = SilentMic.new;
    await show(t, who);
    await t.tap(find.byKey(const Key('tab-trial')));
    await settle(t);
    await t.tap(find.byKey(const Key('try')));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('try')));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await settle(t);
    expect(c.sounds.single['try'], isTrue);
    expect(find.text('نړۍ'), findsOneWidget);
    expect(find.byKey(const Key('teach')), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('settings: what it looks like, and what holds for all', (t) async {
    final c = FakeClass(owner: true);
    final who = await teacher(c, prefs: asOwner);
    await show(t, who);
    await t.tap(find.byKey(const Key('settings')));
    await settle(t);
    await t.tap(find.text('تیاره'));
    await settle(t);
    Look look() => Look.of(t.element(find.byKey(const Key('letters'))));
    expect(look().dark, isTrue);
    await t.tap(find.text('انار'));
    await settle(t);
    expect(look().accent.name, 'انار');
    await reach(t, find.byKey(const Key('notice')), last: true);
    await t.tap(find.byKey(const Key('notice')));
    await settle(t);
    await t.enterText(find.byKey(const Key('words')), 'نن جملې ولولئ');
    await t.tap(find.byKey(const Key('words-ok')));
    await settle(t);
    expect(c.rules['notice'], 'نن جملې ولولئ');
    final again = Teacher(await Keep.load(), client: c.client);
    expect((again.keep.light.value, again.keep.accent.value), ('dark', 3));

    // And the others read it, until they put it away.
    await t.pumpWidget(const SizedBox());
    final w = FakeClass()..rules['notice'] = 'نن جملې ولولئ';
    await show(t, await teacher(w, prefs: joined));
    expect(find.text('me: نن جملې ولولئ'), findsOneWidget);
    await t.tap(named('پټ یې کړئ'));
    await settle(t);
    expect(find.text('me: نن جملې ولولئ'), findsNothing);
  });

  testWidgets('the word that is heard is lit, in the text and in the field', (t) async {
    final sound = ClipSound(enabled: false);
    final said = ValueNotifier<Said?>(Said.of('دا ښه ده', [0, 40, 100, 140, 200, 240]));
    addTearDown(sound.dispose);
    addTearDown(said.dispose);
    final lit = <String?>[];
    Future<void> at(double part) async {
      sound.playing = true;
      sound.where.value = 1;
      sound.where.value = part;
      await t.pump(const Duration(milliseconds: 200));
    }

    for (final field in [false, true]) {
      const text = 'دا ډېره ښه، ده';
      final c = TextEditingController(text: text);
      addTearDown(c.dispose);
      await t.pumpWidget(MaterialApp(
        theme: Look.theme(await (() async {
          SharedPreferences.setMockInitialValues({});
          return Keep.load();
        })(), dark: false, still: true),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Lit(sound: sound, seconds: 4, said: said, text: text, touch: true, builder: (context, now) {
              lit.add(now?.textInside(text));
              return field ? TextField(controller: c) : const Text(text, key: Key('text'));
            }),
          ),
        ),
      ));
      for (final (part, word) in [(0.05, 'دا'), (0.15, 'ډېره'), (0.3, 'ښه،'), (0.55, 'ده'), (0.9, null)]) {
        await at(part);
        expect(lit.last, word);
      }
      sound.playing = false;
      sound.where.value = 0.05;
      await t.pump();
      expect(lit.last, isNull); // only while it is heard
    }
    // What was heard is known only later: from then on.
    said.value = null;
    await at(0.05);
    expect(lit.last, isNull);
    said.value = Said.of('دا', [0, 400]);
    await t.pump();
    expect(lit.last, 'دا');
  });

  testWidgets('another judge is at work: it is told, and who was faster is right', (t) async {
    final c = FakeClass(owner: true)..busy.add({'id': 'p7', 'name': 'مریم', 'clips': 12});
    for (final x in c.clips) {
      x.addAll({'state': 'waiting', 'text': 'متن ${x['id']}', 'sent': 100});
    }
    await show(t, await teacher(c, prefs: asOwner));
    await t.tap(find.byKey(const Key('tab-review')));
    await settle(t);
    expect(find.byKey(const Key('busy')), findsOneWidget);
    expect(find.text('۱۲ ټوټې'), findsOneWidget);
    await t.tap(find.byKey(const Key('hear-p1')));
    await settle(t);
    c.late.add({'id': 'c0', 'what': 'no', 'name': 'مریم'});
    await t.tap(find.byKey(const Key('judge-yes')));
    await settle(t);
    expect(find.text('دا ټوټه مریم دمخه رد کړې وه. څه بدل نه شول.'), findsOneWidget);
    expect(find.text('ټوټه ۱ له ۲'), findsOneWidget); // it is not one of these any more
    c.late.clear();
    await t.tap(find.byKey(const Key('judge-yes')));
    await settle(t);
    expect([for (final x in c.clips) x['state']], ['waiting', 'yes', 'waiting']);
    expect(c.asked, isNot(contains('DELETE /review')));
    await t.tap(find.byKey(const Key('back')));
    await settle(t);
    expect(c.asked, contains('DELETE /review')); // the rest is for the others
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('somebody is raised to the side of the owner, or given one right', (t) async {
    final c = FakeClass(owner: true);
    c.clips.first.addAll({'state': 'yes', 'text': 'متن'});
    await show(t, await teacher(c, prefs: asOwner));
    await t.tap(find.byKey(const Key('tab-people')));
    await settle(t);
    await t.tap(find.byKey(const Key('person-p1')));
    await settle(t);
    await reach(t, find.byKey(const Key('level-2')), last: true);
    await t.tap(find.byKey(const Key('level-2')));
    await settle(t);
    await t.tap(find.text('هو، واک ورکوم'));
    await settle(t);
    expect([for (final r in Right.values) c.person[r.name]], everyElement(isTrue));
    expect(find.textContaining('مرستیال مدیر · '), findsOneWidget);
    await reach(t, find.byKey(const Key('each-right')), last: true);
    await t.tap(find.byKey(const Key('each-right')));
    await settle(t);
    await reach(t, find.byKey(const Key('may-train')), last: true);
    await t.tap(find.byKey(const Key('may-train')));
    await settle(t);
    expect((c.person['train'], c.person['people']), (false, true));
    await reach(t, find.byKey(const Key('level-0')), last: true, up: true);
    await t.tap(find.byKey(const Key('level-0')));
    await settle(t);
    expect([for (final r in Right.values) c.person[r.name]], [false, true, false, false, false]);
  });

  testWidgets('whoever stands beside the owner has the same rooms; one right gives one door', (t) async {
    final all = FakeClass();
    for (final r in Right.values) {
      all.person[r.name] = true;
    }
    all.clips.first.addAll({'state': 'yes', 'text': 'متن'});
    all.rules['notice'] = 'نن ډېر کار وکړئ.';
    await show(t, await teacher(all, prefs: joined));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('me: نن ډېر کار وکړئ.'), findsOneWidget);
    expect(find.byKey(const Key('tab-review')), findsOneWidget);
    await t.tap(find.byKey(const Key('tab-people')));
    await settle(t);
    await t.tap(find.byKey(const Key('person-p1')));
    await settle(t);
    expect(find.byKey(const Key('level-0'), skipOffstage: false), findsNothing); // only the owner gives rights
    await t.tap(find.byKey(const Key('back')));
    await settle(t);
    await reach(t, find.byKey(const Key('tab-training')));
    await t.tap(find.byKey(const Key('tab-training')));
    await settle(t);
    await t.pumpWidget(const SizedBox());

    final some = FakeClass();
    some.person['lines'] = true;
    await show(t, await teacher(some, prefs: joined));
    expect(find.byKey(const Key('tab-review')), findsNothing);
    await reach(t, find.byKey(const Key('open-lines')));
    expect(find.byKey(const Key('open-people')), findsNothing);
    await t.tap(find.byKey(const Key('open-lines')));
    await settle(t);
    expect(find.byKey(const Key('add-lines')), findsOneWidget);
  });

  testWidgets('what was sent is a package of its own, and the new goes into the next', (t) async {
    final c = FakeClass(owner: true)..order = {'id': 't1', 'n': 1, 'made': 1800000000, 'state': 'ready', 'hours': 2.4, 'fresh': 1031, 'people': ['احمد']};
    c.clips[0].addAll({'state': 'yes', 'text': 'زوړ متن', 'order': 't1'});
    c.clips[1].addAll({'state': 'yes', 'text': 'نوی متن'});
    await show(t, await teacher(c, prefs: asOwner));
    await t.tap(find.byKey(const Key('tab-training')));
    await settle(t);
    await reach(t, find.byKey(const Key('next-pack')));
    expect(find.text('راتلونکې بسته (۲)'), findsOneWidget);
    await reach(t, find.byKey(const Key('sent-t1')));
    expect(find.text('نوبت ته په تمه'), findsOneWidget);
    await t.tap(find.byKey(const Key('sent-t1')));
    await settle(t);
    await t.tap(find.byKey(const Key('pack-sounds')));
    await settle(t);
    expect(find.text('زوړ متن', findRichText: true), findsOneWidget);
    expect(find.text('نوی متن', findRichText: true), findsNothing);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(const Key('back')).last);
      await settle(t);
    }
    // In the library they stand apart, too.
    await t.tap(find.byKey(const Key('tab-home')));
    await settle(t);
    await reach(t, find.byKey(const Key('open-library')));
    await t.tap(find.byKey(const Key('open-library')));
    await settle(t);
    await t.tap(find.byKey(const Key('pack-2')));
    await settle(t);
    expect(c.search['pack'], 'next');
    expect(find.text('نوی متن', findRichText: true), findsOneWidget);
    expect(find.text('زوړ متن', findRichText: true), findsNothing);
  });

  testWidgets('a person is renamed and trusted', (t) async {
    final c = FakeClass(owner: true);
    await show(t, await teacher(c, prefs: asOwner));
    await t.tap(find.byKey(const Key('tab-people')));
    await settle(t);
    await t.tap(find.byKey(const Key('person-p1')));
    await settle(t);
    expect(find.text(invite), findsOneWidget); // nothing sent yet: the invitation is what matters
    await t.tap(named('نوم بدل کړئ'));
    await settle(t);
    await t.enterText(find.byKey(const Key('words')), 'احمد شاه');
    await t.tap(find.byKey(const Key('words-ok')));
    await settle(t);
    expect(c.person['name'], 'احمد شاه');
    await reach(t, find.byKey(const Key('each-right')), last: true);
    await t.tap(find.byKey(const Key('each-right')));
    await settle(t);
    await reach(t, find.text('باوري کس'), last: true);
    await t.tap(find.text('باوري کس'));
    await settle(t);
    await t.tap(find.text('هو، باور کوم'));
    await settle(t);
    expect(c.person['trust'], isTrue);
    await reach(t, find.byKey(const Key('may-judge')), last: true);
    await t.tap(find.byKey(const Key('may-judge')));
    await settle(t);
    await t.tap(find.text('هو، واک ورکوم'));
    await settle(t);
    expect(c.person['judge'], isTrue);
  });

  testWidgets('the microphone: recorded, and sent', (t) async {
    final c = FakeClass();
    final who = (await teacher(c, prefs: joined))..microphone = SilentMic.new;
    await show(t, who);
    await t.tap(find.byKey(const Key('bring')));
    await settle(t);
    await t.tap(find.byKey(const Key('record-open')).last);
    await settle(t);
    expect(find.byKey(const Key('record-send')), findsNothing);
    await t.tap(find.byKey(const Key('record')));
    for (var i = 0; i < 50; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('۰۰:۰۵'), findsOneWidget);
    await t.tap(find.byKey(const Key('record'))); // a rest
    await settle(t);
    expect(find.text('۰۰:۰۵'), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('record-send')));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await t.pump(const Duration(seconds: 3));
    await settle(t);
    expect(find.text('۳ ټوټې چمتو شوې؛ اوس یې متن سم کړئ'), findsOneWidget);
    expect(String.fromCharCodes(c.got.takeBytes().take(4)), 'fLaC');
    await t.pump(const Duration(seconds: 5));
  });
}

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
import 'package:sammaa_school/core/class_room.dart';
import 'package:sammaa_school/core/flac.dart';
import 'package:sammaa_school/core/keep.dart';
import 'package:sammaa_school/core/teacher.dart';
import 'package:sammaa_school/core/voice.dart';
import 'package:sammaa_school/core/wave.dart';
import 'package:sammaa_school/main.dart';
import 'package:sammaa_school/ui/kit.dart';
import 'package:sammaa_school/ui/words.dart';

const code = 'ABCDE-FGHJK';
const invite = 'me-sammaa-class.$code';

/// The class of `asr/ghag/classroom.py`, small.
class FakeClass {
  FakeClass({this.owner = false});
  final bool owner;
  final asked = <String>[];
  final clips = <Map<String, dynamic>>[
    for (var i = 0; i < 3; i++)
      {'id': 'c$i', 'who': 'p1', 'name': 'احمد', 'state': 'open', 'seconds': 4.0, 'lang': 'ps', 'draft': 'دا لومړی متن $i دی'.replaceAll('$i', 'څه'), 'kind': 'mic', 'title': 'غږ', 'db': 32},
  ];
  final got = BytesBuilder();
  int size = 0;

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
          'waiting_for_me': owner ? told('waiting')['clips'] : 0,
        });
      case ('GET', '/clips'):
        final of = [for (final c in clips) if (r.url.queryParameters['state']!.split(',').contains(c['state'])) c];
        return say({'clips': of, 'of': of.length});
      case ('POST', '/sound'):
        size = q['size'] as int;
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
        return say({'state': got.length < size ? 'coming' : 'done', 'got': got.length, 'done': 0.95, 'clips': 3});
      case ('POST', '/judge'):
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
            {'id': 'p1', 'name': 'احمد', 'on': true, 'last': DateTime.now().millisecondsSinceEpoch ~/ 1000, 'invite': invite, for (final s in ['waiting', 'yes', 'no']) s: told(s)},
          ],
        });
      case ('GET', '/training'):
        final n = told('yes');
        return say({
          'goal': 5.0, 'fresh': order == null ? n : told('none'), 'learnt': 0.0, 'waiting': told('waiting')['clips'], 'busy': null,
          'people': [if (order == null && n['clips'] != 0) {'id': 'p1', 'name': 'احمد', ...n}],
          'orders': [?order],
        });
      case ('POST', '/training'):
        order = {'id': 't1', 'made': 1, 'state': 'ready', 'hours': 0.1, 'fresh': 2, 'people': ['احمد'], 'who': q['who']};
        return say(order!);
      case ('DELETE', '/training'):
        order = null;
        return say({'clips': 2});
      case ('GET', _) when path.endsWith('/sound'):
        return http.Response.bytes([1, 2, 3], 200);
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

Future<void> show(WidgetTester t, Teacher teacher, {Size size = const Size(390, 844), ThemeMode mode = ThemeMode.light}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(School(teacher, sound: false, mode: mode));
  await settle(t);
}

/// (Turning marks never come to rest: pump, do not settle.)
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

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
    expect(Marked.changed('یو دوه درې'.split(' '), 'یو دوه څلور درې'.split(' ')), [false, false, true, false]);
    expect(Marked.changed('یو دوه درې'.split(' '), 'یو درې'.split(' ')), [false, false]);
    expect(Marked.changed('a b c'.split(' '), 'a x c'.split(' ')), [false, true, false]);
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
    expect(find.text('سلام، احمد'), findsOneWidget);
    expect(find.text('۳ ټوټې ستاسو سمون ته په تمه دي'), findsOneWidget);
    for (final his in ['کتنه', 'کارکوونکي', 'روزنه']) {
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
    expect(find.text('۳ ټوټې ستاسو پرېکړې ته په تمه دي'), findsOneWidget);

    // The board says what comes next, one step after another.
    await t.tap(find.byKey(const Key('next')));
    await settle(t);
    await t.tap(find.byKey(const Key('hear-p1')));
    await settle(t);
    expect(find.text('احمد: ۱ له ۳'), findsOneWidget);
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
    expect(find.text('اوس د کتلو څه نشته'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await settle(t);
    expect(find.text('ټول کار مو کتلی دی'), findsOneWidget);

    await t.ensureVisible(find.byKey(const Key('open-training')));
    await t.tap(find.byKey(const Key('open-training')));
    await settle(t);
    await t.ensureVisible(find.byKey(const Key('order')));
    await t.tap(find.byKey(const Key('order')));
    await settle(t);
    await t.tap(find.text('بیا هم یې چمتو کړئ')); // far from five hours: asked first
    await settle(t);
    expect(c.order!['who'], ['p1']);
    expect(find.text('Save Version ټک کړئ'), findsOneWidget);
    await t.ensureVisible(find.text('دا روزنه لغوه کړئ'));
    await t.tap(find.text('دا روزنه لغوه کړئ'));
    await settle(t);
    await t.tap(find.text('لغوه یې کړئ'));
    await settle(t);
    expect(c.order, isNull);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('every page fits a small phone, large letters, the night, and a window', (t) async {
    for (final (size, letters, mode) in const [
      (Size(340, 640), 1.0, ThemeMode.light),
      (Size(390, 780), 1.4, ThemeMode.dark),
      (Size(1300, 820), 1.0, ThemeMode.light),
    ]) {
      t.platformDispatcher.textScaleFactorTestValue = letters;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final c = FakeClass(owner: true)
        ..order = {
          'id': 't1', 'made': 1, 'state': 'done', 'hours': 5.2, 'fresh': 900, 'people': ['احمد', 'زرغونه'], 'started': 1, 'ended': 2, 'better': true,
          'before': {'ps': 22.9, 'fa': 9.5, 'ar': 10.5, 'en': 11.3}, 'after': {'ps': 21.4, 'fa': 9.6, 'ar': 11.2, 'en': 11.3},
        };
      c.clips[0]['state'] = 'waiting';
      c.clips[1]['state'] = 'yes';
      await t.pumpWidget(const SizedBox());
      await show(t, await teacher(c, prefs: asOwner), size: size, mode: mode);
      final wide = size.width >= 900;
      for (final place in ['review', 'people', 'training', 'work']) {
        final way = find.byKey(Key(wide ? 'room-$place' : 'open-$place'));
        await t.ensureVisible(way);
        await t.tap(way);
        await settle(t);
        if (place == 'review') {
          await t.tap(find.byKey(const Key('hear-p1')));
          await settle(t);
          expect(find.byKey(const Key('judge-yes')), findsOneWidget);
          await t.tap(find.byType(BackButton).last);
          await settle(t);
        }
        if (place == 'people') {
          await t.tap(find.text('احمد'));
          await settle(t);
          expect(find.text(invite), findsOneWidget);
          await t.tap(find.byType(BackButton).last);
          await settle(t);
        }
        if (!wide) {
          await t.tap(find.byType(BackButton).last);
          await settle(t);
        }
      }
      await t.pump(const Duration(seconds: 5));
    }
  });

  testWidgets('the microphone: recorded, and sent', (t) async {
    final c = FakeClass();
    final who = (await teacher(c, prefs: joined))..microphone = SilentMic.new;
    await show(t, who);
    await t.tap(find.byKey(const Key('record-open')));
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

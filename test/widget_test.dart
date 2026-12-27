import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tv_system/app/catalog.dart';
import 'package:tv_system/app/channel.dart';
import 'package:tv_system/app/gemini_check.dart';
import 'package:tv_system/app/player.dart';
import 'package:tv_system/app/scope.dart';
import 'package:tv_system/app/settings.dart';
import 'package:tv_system/captions/hub.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/main.dart';
import 'package:tv_system/rules/alert.dart';
import 'package:tv_system/rules/rule.dart';
import 'package:tv_system/ui/glass.dart';
import 'package:tv_system/ui/intro.dart';
import 'package:tv_system/ui/player_pane.dart';
import 'package:tv_system/ui/rules_page.dart';

final _json = File('assets/catalog.json').readAsStringSync();

Future<AppServices> services({bool intro = true}) async {
  SharedPreferences.setMockInitialValues({'intro.seen': intro});
  final settings = await Settings.load();
  final catalog = Catalog();
  await catalog.load(prefs: settings.prefs, assetJson: _json);
  return AppServices(
    settings: settings,
    catalog: catalog,
    player: PlayerController(enabled: false),
    hub: CaptionHub(settings: () => settings.engine),
  );
}

void main() {
  test('the directory is well formed', () {
    final j = jsonDecode(_json) as Map<String, dynamic>;
    expect(j['format'], 1);
    final ids = <String>{};
    for (final c in (j['channels'] as List).cast<Map<String, dynamic>>()) {
      expect(ids.add(c['id'] as String), isTrue, reason: 'duplicate ${c['id']}');
      expect(c['kind'], anyOf('tv', 'radio'));
      for (final s in (c['sources'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        final u = Uri.parse(s['url'] as String);
        expect(u.isScheme('https') || u.isScheme('http'), isTrue, reason: '${c['id']}');
      }
    }
    for (final f in (j['fm'] as List).cast<Map<String, dynamic>>()) {
      final mhz = (f['mhz'] as num).toDouble();
      expect(mhz, inInclusiveRange(87.5, 108.0));
      if (f['channel'] != null) expect(ids, contains(f['channel']));
    }
    // The published copy is the same file.
    expect(File('catalog/channels.json').readAsStringSync(), _json);
  });

  test('search by name, Latin name and FM frequency', () async {
    final s = await services();
    final cat = s.catalog;
    expect(cat.channels.every((c) => c.playable), isTrue);
    expect(cat.search('طلوع').channels.map((c) => c.id), contains('tv-tolo'));
    expect(cat.search('bbc').channels, isNotEmpty);
    final fm = cat.search('105.2');
    expect(fm.fm.map((f) => f.place), containsAll(['kabul', 'logar']));
    expect(fm.channels.first.id, 'radio-rta');
    // Persian digits and the Arabic decimal sign.
    expect(cat.search('۱۰۵٫۲').channels.first.id, 'radio-rta');
    expect(cat.search('', kind: ChannelKind.radio).channels.every((c) => c.isRadio), isTrue);
    // Favourites come first.
    final last = cat.channels.last.id;
    expect(cat.search('', favourites: {last}).channels.first.id, last);
  });

  test('a newer published directory replaces the built-in one; a broken one does not', () async {
    final s = await services();
    final j = jsonDecode(_json) as Map<String, dynamic>;
    j['updated'] = '2099-01-01';
    (j['channels'] as List).add({
      'id': 'tv-new',
      'kind': 'tv',
      'name': 'نوی چینل',
      'langs': ['ps'],
      'sources': [
        {'url': 'https://example.org/live.m3u8'},
      ],
    });
    final cat = Catalog(remote: Uri.parse('https://example.org/channels.json'));
    await cat.load(assetJson: _json);
    expect(await cat.refresh(s.settings.prefs, client: MockClient((_) async => http.Response('{"format":1', 200))),
        isFalse);
    expect(cat.byId('tv-new'), isNull);
    final ok = await cat.refresh(s.settings.prefs,
        client: MockClient((_) async => http.Response.bytes(utf8.encode(jsonEncode(j)), 200)));
    expect(ok, isTrue);
    expect(cat.byId('tv-new'), isNotNull);
    // Next start uses the saved copy.
    final again = Catalog();
    await again.load(prefs: s.settings.prefs, assetJson: _json);
    expect(again.byId('tv-new'), isNotNull);
  });

  test('key check reports a bad key in Pashto', () async {
    final r = await checkGeminiKey(
      'bad',
      ['gemini-transcribe-live-1'],
      client: MockClient((_) async => http.Response(
          '{"error":{"code":400,"message":"API key not valid. Please pass a valid API key."}}', 400)),
    );
    expect(r.ok, isFalse);
    expect(r.message, contains('API کیلي'));
    final good = await checkGeminiKey(
      'good',
      ['gemini-transcribe-live-1', 'gemini-3.5-flash-lite'],
      client: MockClient((req) async {
        expect(req.headers['x-goog-api-key'], 'good');
        return http.Response(
            '{"models":[{"name":"models/gemini-transcribe-live-1"},{"name":"models/gemini-3.5-flash-lite"}]}', 200);
      }),
    );
    expect(good.ok, isTrue);
    expect(good.models.values.every((v) => v), isTrue);
  });

  testWidgets('desktop: FM search; play; captions need a key', (tester) async {
    final s = await services();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TvSystemApp(services: s, splash: false));
    await tester.pump();
    for (final place in ['چینلونه', 'لایو', 'خبرداري', 'اصول', 'تنظیمات']) {
      expect(find.text(place), findsWidgets);
    }

    await tester.enterText(find.byType(TextField).first, '105.2');
    await tester.pump();
    expect(find.text('په FM څپو کې'), findsOneWidget);

    // Play it, then ask for captions without a key: sent to settings.
    await tester.tap(find.text('د افغانستان ملي راډیو').last);
    await tester.pump();
    expect(s.player.current.value?.id, 'radio-rta');
    await tester.tap(find.byKey(const Key('cc-button')));
    await tester.pump();
    expect(s.tab.value, Tabs.settings);
    expect(s.hub.sessions, isEmpty);
    await s.player.stop();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('phone: glass bar, then the player page; pause shows at once', (tester) async {
    final s = await services();
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TvSystemApp(services: s, splash: false));
    await tester.pump();
    expect(find.byType(GlassBar), findsOneWidget);
    await tester.tap(find.text(s.catalog.channels.first.name).last);
    // (A connecting line runs forever: pump, do not settle. The pushed
    // page is offstage for its first frame.)
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.byKey(const Key('cc-button')), findsOneWidget);
    s.player.status.value = PlayerStatus.playing;
    await tester.pump();
    await tester.tap(find.byKey(const Key('play-button')));
    expect(s.player.status.value, PlayerStatus.paused);
    await s.player.stop();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('phone: the introduction, page by page, once', (tester) async {
    final s = await services(intro: false);
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TvSystemApp(services: s));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 600)); // the splash plays and goes
    }
    expect(find.byType(Intro), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byKey(const Key('intro-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(s.settings.introSeen.value, isTrue);
    expect(find.byType(Intro), findsNothing);
    expect(find.byType(GlassBar), findsOneWidget);
  });

  testWidgets('the introduction leads to our own model too', (tester) async {
    final s = await services(intro: false);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TvSystemApp(services: s, splash: false));
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byKey(const Key('intro-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
    }
    await tester.tap(find.text('یا زموږ خپل موډل، سمّاع، ونښلوئ'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(s.settings.introSeen.value, isTrue);
    expect(s.settings.writer.value, CaptionWriter.sammaa);
    expect(find.text('د سمّاع سرور'), findsOneWidget);
  });

  testWidgets('a rule: picked, written, changed; its warning is shown and undone', (tester) async {
    final s = await services();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TvSystemApp(services: s, splash: false));
    s.tab.value = Tabs.rules;
    await tester.pump(const Duration(milliseconds: 400));
    final before = s.settings.rules.value.length;

    // From the ready-made ones.
    await tester.tap(find.text('له نمونو یې وټاکئ'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.tap(find.text('د قهر خبرې'));
    await tester.tap(find.text('خوشحاله خبرې'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('2 زیات کړئ'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(s.settings.rules.value.length, before + 2);

    // An own one.
    await tester.tap(find.text('خپل اصل جوړ کړئ'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(RuleEditor), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'اوبه');
    await tester.enterText(find.byType(TextField).at(1), 'اوبه، بند');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-rule')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    final mine = s.settings.rules.value.first;
    expect(mine.name, 'اوبه');
    expect(mine.words, ['اوبه', 'بند']);

    // Its warning: on top of any page, then in the list.
    final a = Alert(
      id: 'x',
      ruleId: mine.id,
      ruleName: mine.name,
      icon: 'star',
      severity: Severity.urgent,
      channelId: 'radio-rta',
      channelName: 'ملي راډیو',
      at: DateTime.now(),
      text: 'د بند اوبه کمې شوې دي',
      found: ['بند', 'اوبه'],
    );
    s.alerts.add(a);
    s.newAlert.value = a;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('اوبه · ملي راډیو'), findsOneWidget);
    s.tab.value = Tabs.alerts;
    await tester.pump(const Duration(seconds: 10)); // the banner goes
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('د بند اوبه کمې شوې دي', findRichText: true), findsWidgets);
    s.alerts.remove(a);
    s.alerts.restore(a);
    expect(s.alerts.all.single.id, 'x');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('our own model is connected with its token alone', (tester) async {
    final s = await services();
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TvSystemApp(services: s, splash: false));
    s.tab.value = Tabs.settings;
    await tester.pump(const Duration(milliseconds: 500));
    expect(s.settings.canCaption, isFalse);
    expect(s.toggleCaptions(s.catalog.byId('radio-rta')!), contains('Gemini'));
    await tester.tap(find.text('سمّاع'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(s.settings.writer.value, CaptionWriter.sammaa);
    expect(s.toggleCaptions(s.catalog.byId('radio-rta')!), contains('سمّاع'));

    http.Response json(Object j, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(j)), status);
    Future<void> connect(String token) async {
      await tester.enterText(find.widgetWithText(TextField, 'hf_…'), token);
      final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'ونښلوئ او وازمویئ'));
      http.runWithClient(
        button.onPressed!,
        () => MockClient((r) async => r.headers['authorization'] != 'Bearer hf_read'
            ? json({'error': 'Invalid credentials'}, 401)
            : switch (r.url.path) {
                '/api/whoami-v2' => json({'name': 'someone'}),
                '/api/spaces/someone/sammaa' => json({'host': 'https://someone-sammaa.hf.space'}),
                '/about' => json({'name': 'sammaa', 'model': 'someone/model', 'langs': ['ps', 'fa'], 'speed': 0.1}),
                _ => json({}, 404),
              }),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await connect('hf_wrong');
    expect(find.text('ټوکن سم نه دی.'), findsOneWidget);
    expect(s.settings.canCaption, isFalse);
    await connect('hf_read');
    expect(find.textContaining('ونښلول شو. موډل: someone/model'), findsOneWidget);
    expect(s.settings.server.value, 'https://someone-sammaa.hf.space');
    expect(s.settings.canCaption, isTrue);
    // It is still there after a restart of the app.
    final again = await Settings.load();
    expect([again.writer.value, again.server.value, again.serverToken.value],
        [CaptionWriter.sammaa, 'https://someone-sammaa.hf.space', 'hf_read']);
    await tester.pump(const Duration(seconds: 5));
  });

  for (final size in const [Size(1600, 950), Size(1100, 720), Size(800, 600), Size(390, 780)]) {
    testWidgets('every page lays out at ${size.width.round()}×${size.height.round()}', (tester) async {
      final s = await services();
      s.settings.apiKey.value = 'test-key';
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(TvSystemApp(services: s, splash: false));
      await tester.pump();
      // A playing TV channel and a radio, in light and dark.
      for (final id in ['tv-tolo', 'radio-rta']) {
        await s.player.play(s.catalog.byId(id)!);
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          s.settings.themeMode.value = mode;
          for (final tab in [0, 1, 2, 3, 4]) {
            s.tab.value = tab;
            await tester.pump(const Duration(milliseconds: 500));
          }
        }
      }
      s.tab.value = 0;
      s.theatre.value = true;
      await tester.pump(const Duration(milliseconds: 500));
      // The settings page shows the key's ranked models.
      s.tab.value = Tabs.settings;
      await tester.pump(const Duration(milliseconds: 500));
      if (size.width < 920) {
        await tester.tap(find.text('کیلي او ماډلونه'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
      }
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pump();
      expect(find.text('gemini-transcribe-live-1', skipOffstage: false), findsOneWidget);
      expect(find.text('gemini-3-flash-preview', skipOffstage: false), findsOneWidget);
      // The same page for our own model.
      s.settings.writer.value = CaptionWriter.sammaa;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('د سمّاع سرور', skipOffstage: false), findsOneWidget);
      expect(find.text('gemini-transcribe-live-1', skipOffstage: false), findsNothing);
      // Gemini reads its text, until that is switched off.
      expect(find.text('د متن سمون', skipOffstage: false), findsOneWidget);
      s.settings.textModel.value = TextModel.none;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('د متن سمون', skipOffstage: false), findsNothing);
      await s.player.stop();
      await tester.pump(const Duration(seconds: 5));
    });
  }
}

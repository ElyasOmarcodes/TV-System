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
import 'package:tv_system/main.dart';
import 'package:tv_system/ui/channels_page.dart';

final _json = File('assets/catalog.json').readAsStringSync();

Future<AppServices> services() async {
  SharedPreferences.setMockInitialValues({});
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

  testWidgets('three places; FM search; captions need a key', (tester) async {
    final s = await services();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TvSystemApp(services: s));
    await tester.pump();
    expect(find.text('چینلونه'), findsWidgets);
    expect(find.text('ژوندی متن'), findsWidgets);
    expect(find.text('تنظیمات'), findsWidgets);

    await tester.enterText(find.byType(TextField).first, '105.2');
    await tester.pump();
    expect(find.text('په FM څپو کې'), findsOneWidget);
    expect(find.text('د افغانستان ملي راډیو'), findsWidgets);

    // Play it, then ask for captions without a key: sent to settings.
    await tester.tap(find.text('د افغانستان ملي راډیو').last);
    await tester.pump();
    expect(s.player.current.value?.id, 'radio-rta');
    await tester.tap(find.byKey(const Key('cc-button')));
    await tester.pump();
    expect(s.tab.value, 2);
    expect(s.hub.sessions, isEmpty);
    await s.player.stop();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('phone layout: list, then the player page', (tester) async {
    final s = await services();
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TvSystemApp(services: s));
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.byType(ListTile).evaluate().isEmpty
        ? find.text(s.catalog.channels.first.name).first
        : find.byType(ListTile).first);
    // (A connecting spinner turns forever: pump, do not settle. The
    // pushed page is offstage for its first frame.)
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(find.byKey(const Key('cc-button')), findsOneWidget);
    await s.player.stop();
    await tester.pump(const Duration(seconds: 5));
  });

  for (final size in const [Size(1600, 950), Size(1100, 720), Size(800, 600), Size(390, 780)]) {
    testWidgets('every page lays out at ${size.width.round()}×${size.height.round()}', (tester) async {
      final s = await services();
      s.settings.apiKey.value = 'test-key';
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(TvSystemApp(services: s));
      await tester.pump();
      // A playing TV channel and a radio, in light and dark.
      for (final id in ['tv-tolo', 'radio-rta']) {
        await s.player.play(s.catalog.byId(id)!);
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          s.settings.themeMode.value = mode;
          for (final tab in [0, 1, 2]) {
            s.tab.value = tab;
            await tester.pump(const Duration(milliseconds: 500));
          }
        }
      }
      s.tab.value = 0;
      s.theatre.value = true;
      await tester.pump(const Duration(milliseconds: 500));
      // The settings page shows the key's ranked models.
      s.tab.value = 2;
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('gemini-transcribe-live-1'), findsOneWidget);
      expect(find.text('gemini-3-flash-preview'), findsOneWidget);
      // While lines are checked, a speech-to-text-only model is not in use.
      expect(find.text('یوازې د کلپونو لپاره'), findsWidgets);
      await s.player.stop();
      await tester.pump(const Duration(seconds: 5));
    });
  }
}

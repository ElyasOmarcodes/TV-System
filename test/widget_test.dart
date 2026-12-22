import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tv_system/app_state.dart';
import 'package:tv_system/data/channels.dart';
import 'package:tv_system/data/frequencies.dart';
import 'package:tv_system/main.dart';
import 'package:tv_system/models.dart';
import 'package:tv_system/screens/tuner_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('channel data is well formed', () {
    final all = [...tvChannels, ...radioStations];
    expect(all.map((c) => c.id).toSet().length, all.length,
        reason: 'ids must be unique');
    for (final c in all) {
      expect(c.hasDirect || c.hasYoutube, isTrue, reason: '${c.id} has no source');
      if (c.hasDirect) {
        expect(Uri.parse(c.streamUrl!).isScheme('https'), isTrue,
            reason: '${c.id} must use https');
      }
      if (c.hasYoutube) {
        expect(RegExp(r'^UC[\w-]{22}$').hasMatch(c.youtubeChannelId!), isTrue,
            reason: '${c.id} has a malformed YouTube channel id');
      }
      expect(c.isTv, c.id.startsWith('tv-'));
    }
    // The big Afghan broadcasters are all present.
    for (final id in ['tv-tolo', 'tv-tolonews', 'tv-lemar', 'tv-shamshad',
        'tv-1tv', 'tv-ariana', 'tv-rta', 'tv-afintl', 'radio-bbc-pashto']) {
      expect(all.any((c) => c.id == id), isTrue, reason: id);
    }
  });

  test('M3U import adds new channels and skips duplicates', () {
    final s = AppState(enablePlayback: false);
    const m3u = '''#EXTM3U
#EXTINF:-1 tvg-logo="https://x.test/a.png",Test One
https://example.com/one.m3u8
#EXTINF:-1,Test Two
https://example.com/two.m3u8
#EXTINF:-1,Dup of RTA
https://rta-tv.akamaized.net/live/SD/RTA-1/RTA/RTA-1.m3u8
''';
    expect(s.importM3u(m3u, MediaKind.tv), 2);
    expect(s.tv.where((c) => c.custom).map((c) => c.name), ['Test One', 'Test Two']);
    expect(s.importM3u(m3u, MediaKind.tv), 0);
  });

  test('custom channels survive JSON round trip', () {
    const c = Channel(
      id: 'custom-1',
      kind: MediaKind.radio,
      name: 'زما راډیو',
      latinName: 'My radio',
      region: Region.inside,
      category: Category.music,
      languages: ['پښتو'],
      streamUrl: 'https://example.com/live.mp3',
    );
    final back = Channel.fromJson(c.toJson());
    expect(back.name, c.name);
    expect(back.streamUrl, c.streamUrl);
    expect(back.category, Category.music);
    expect(back.custom, isTrue);
  });

  testWidgets('phone: tabs, filters, favorites and mini-player', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const TvSystemApp(enablePlayback: false));
    await tester.pumpAndSettle();
    expect(find.text('ټي وي سیستم'), findsWidgets);

    // TV tab, filter abroad: Afghanistan International is there, RTA is not.
    await tester.tap(find.byIcon(Icons.live_tv_outlined).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('له بهر').first);
    await tester.pumpAndSettle();
    expect(find.text('افغانستان انټرنشنل'), findsOneWidget);
    expect(find.text('ملي تلویزیون'), findsNothing);

    // Radio tab: play a station, the mini-player appears.
    await tester.tap(find.byIcon(Icons.radio_outlined).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.play_arrow_rounded).first);
    await tester.pump();
    expect(find.text('ژوندۍ راډیو'), findsOneWidget);

    // Favorite it: the heart fills.
    final hearts = find.byIcon(Icons.favorite_rounded).evaluate().length;
    await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
    await tester.pump();
    expect(find.byIcon(Icons.favorite_rounded).evaluate().length, hearts + 1);

    // Recordings tab explains that recording needs the native app here.
    await tester.tap(find.byIcon(Icons.fiber_manual_record_outlined).last);
    await tester.pumpAndSettle();
    expect(find.text('ثبتونه'), findsWidgets);

    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
  });

  test('frequency text is understood in any digits', () {
    expect(parseFm('105.2'), 105.2);
    expect(parseFm('105,2 FM'), 105.2);
    expect(parseFm('۱۰۵٫۲'), 105.2);
    expect(parseFm('FM 88'), 88.0);
    expect(parseFm('1052'), 105.2);
    expect(parseFm('120.5'), isNull);
    final q = parseSat('۱۰۷۶۲ h 30000')!;
    expect(q.mhz, 10762);
    expect(q.pol, 'H');
    expect(q.symbolRate, 30000);
    expect(parseSat('11220V')!.pol, 'V');
    expect(parseSat('105.2'), isNull);
    expect(sameStation('د افغانستان ملي راډیو', 'د افغانستان ملي رادیو'), isTrue);
    expect(sameStation('Arman FM 98.1', 'Arman FM'), isTrue);
    expect(sameStation('Radio Kunduz', 'Radio Killid'), isFalse);
  });

  test('frequency directory is well formed and linked', () {
    final s = AppState(enablePlayback: false);
    final ids = {for (final c in s.all) c.id};
    final all = [...fmDirectory, ...satDirectory];
    expect(all.map((f) => f.id).toSet().length, all.length);
    final places = {for (final p in provinces) p.id};
    final sats = {for (final x in satellites) x.id};
    for (final f in fmDirectory) {
      expect(f.mhz, inInclusiveRange(87.5, 108.0), reason: f.id);
      expect(places, contains(f.place), reason: f.id);
    }
    for (final f in satDirectory) {
      expect(sats, contains(f.place), reason: f.id);
      expect(f.pol, anyOf('H', 'V'));
    }
    for (final f in all) {
      if (f.channelId != null) expect(ids, contains(f.channelId), reason: f.id);
    }
    // 105.2 in Kabul is the national radio, and it plays.
    final rta = s.fmAt(105.2, province: 'kabul').single;
    expect(s.channelOf(rta)?.id, 'radio-rta');
    expect(s.seekFm(105.2, up: true, province: 'kabul'), 106.1);
    expect(s.seekFm(88.0, up: false, province: 'kabul'), 107.7);
    // A satellite transponder lists its channels.
    final t = s.satMatching(parseSat('10762 H')!);
    expect(t.map((f) => f.channelId), containsAll(['tv-afintl', 'tv-1tv']));
  });

  test('registering a frequency links a stream by itself', () async {
    final s = AppState(enablePlayback: false);
    // With a stream address: a new channel is made and linked.
    final (f1, c1) = await s.registerFrequency(
      band: Band.fm,
      mhz: 101.1,
      name: 'زما محلي راډیو',
      place: 'logar',
      streamUrl: 'https://example.com/live.mp3',
    );
    expect(c1?.streamUrl, 'https://example.com/live.mp3');
    expect(c1?.frequency, '101.1 FM');
    expect(s.fmAt(101.1, province: 'logar').single.channelId, c1?.id);
    expect(f1.custom, isTrue);
    // By name: an existing station is found without any network call.
    final (_, c2) = await s.registerFrequency(
      band: Band.fm,
      mhz: 93.5,
      name: 'Ariana FM',
      place: 'herat',
    );
    expect(c2?.id, 'radio-ariana');
    // Satellite by name.
    final (_, c3) = await s.registerFrequency(
      band: Band.satellite,
      mhz: 11000,
      pol: 'H',
      name: 'Shamshad TV',
      place: 'yahsat',
    );
    expect(c3?.id, 'tv-shamshad');
    // Saved frequencies come back after a restart.
    final back = Frequency.fromJson(f1.toJson());
    expect(back.label, '101.1 FM');
    expect(back.channelId, c1?.id);
  });

  testWidgets('phone: type 105.2 in the tuner and the national radio plays',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const TvSystemApp(enablePlayback: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.sensors_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('څپې'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, '۱۰۵.۲');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.text('105.2'), findsWidgets);
    expect(find.text('د افغانستان ملي راډیو'), findsWidgets);
    // Satellite view lists transponders.
    await tester.tap(find.text('سټلایټ تلویزیون'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('10762 H 30000'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(TunerScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('10762 H 30000'), findsOneWidget);
    expect(find.text('Afghanistan International HD'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide dashboard lays out without overflow', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const TvSystemApp(enablePlayback: false));
    await tester.pumpAndSettle();
    expect(find.text('ستاسو کتنه او اورېدنه'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

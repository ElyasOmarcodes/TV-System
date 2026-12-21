import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tv_system/app_state.dart';
import 'package:tv_system/data/channels.dart';
import 'package:tv_system/main.dart';
import 'package:tv_system/models.dart';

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

    // Favorite it; the favorites tab is no longer empty.
    await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.favorite_border_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('تر اوسه مو هېڅ نه دي خوښ کړي'), findsNothing);

    // Recordings tab explains that recording needs the native app here.
    await tester.tap(find.byIcon(Icons.fiber_manual_record_outlined).last);
    await tester.pumpAndSettle();
    expect(find.text('ثبتونه'), findsWidgets);

    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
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

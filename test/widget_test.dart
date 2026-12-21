import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tv_system/data/channels.dart';
import 'package:tv_system/main.dart';
import 'package:tv_system/models.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('channel data is well formed', () {
    final ids = allChannels.map((c) => c.id).toSet();
    expect(ids.length, allChannels.length, reason: 'ids must be unique');
    for (final c in allChannels) {
      expect(Uri.parse(c.streamUrl).isScheme('https'), isTrue,
          reason: '${c.id} must use https');
      expect(c.isTv, c.id.startsWith('tv-'));
    }
    expect(tvChannels.any((c) => c.region == Region.abroad), isTrue);
    expect(radioStations.any((c) => c.region == Region.inside), isTrue);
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

    // Favorite it and see it on the favorites tab.
    await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.favorite_border_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('تر اوسه مو هېڅ نه دي خوښ کړي'), findsNothing);

    // Stop playback so periodic timers end.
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

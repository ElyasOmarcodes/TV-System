import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/main.dart';

void main() {
  testWidgets('app pumps and navigation tabs switch screens', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const TvSystemApp());
    await tester.pumpAndSettle();

    // Home (کور) is shown first.
    expect(find.text('ټي وي سیستم'), findsWidgets);
    expect(find.text('اوس ژوندی خپرېږي'), findsOneWidget);

    // TV tab.
    await tester.tap(find.byIcon(Icons.live_tv_outlined).first);
    await tester.pumpAndSettle();
    expect(find.text('ټول'), findsWidgets);

    // Category filter really filters: سپورت shows لمړ.
    await tester.tap(find.text('سپورت').first);
    await tester.pumpAndSettle();
    expect(find.text('لمړ'), findsWidgets);

    // Radio tab: play a station, mini-player appears.
    await tester.tap(find.byIcon(Icons.radio_outlined).first);
    await tester.pumpAndSettle();
    expect(find.text('هندوکش غږ'), findsWidgets);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded).first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.close_rounded), findsWidgets);

    // Favorites tab (هندوکش غږ is a default favorite).
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.favorite_border_rounded),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('خوښې راډیوګانې'), findsOneWidget);

    // Settings tab: dark mode switch exists and toggles.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.settings_outlined),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('تیاره حالت'), findsOneWidget);
    await tester.tap(find.byType(Switch).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('د اپ په اړه'), findsOneWidget);
  });
}

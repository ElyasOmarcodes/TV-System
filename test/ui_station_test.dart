import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/presenter.dart';
import 'package:tv_system/captions/session.dart';
import 'package:tv_system/captions/types.dart';
import 'package:tv_system/main.dart';
import 'package:tv_system/app/scope.dart';
import 'package:tv_system/ui/add_station.dart';
import 'package:tv_system/ui/live_text.dart';
import 'package:tv_system/ui/theme.dart';

import 'captions/fakes.dart';
import 'widget_test.dart' show services;

class _Written extends CaptionSession {
  _Written()
      : super(target: const CaptionTarget(id: 'x', name: 'X', urls: ['http://x'], langs: ['ps'], isRadio: true), engine: FakeEngine.new);

  @override
  CaptionView get view => CaptionView(lines: captions.lines.length);
}

void main() {
  test('name and wave are told apart', () {
    expect(nameAndWave('زینت 105.7'), ('زینت', 105.7));
    expect(nameAndWave('۱۰۵٫۷'), ('', 105.7));
    expect(nameAndWave('105,7 FM Zeenat'), ('zeenat', 105.7));
    expect(nameAndWave('Radio 2'), ('Radio 2', null));
    expect(nameAndWave('BBC 1200'), ('BBC 1200', null));
  });

  test('a station known by its wave is found by name, in either writing', () async {
    final cat = (await services()).catalog;
    for (final q in ['زینت', 'zeenat', 'Zinat', 'راډیو زینت', 'زینت لوګر']) {
      final hits = cat.fmNamed(q).toList();
      expect(hits.map((f) => (f.mhz, f.place)), contains((105.7, 'logar')), reason: q);
      expect(hits.length, lessThan(4), reason: q);
    }
    expect(cat.search('طلوع').fm, isEmpty);
  });

  for (final size in const [Size(1280, 760), Size(400, 860)]) {
    testWidgets('«زینت 105.7» is saved by its wave alone (${size.width.round()})', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await services();
      await tester.pumpWidget(TvSystemApp(services: s, splash: false));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const Key('add-station')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byKey(const Key('station-query')), 'زینت 105.7');
      await tester.pump();
      expect(find.text('راډیو زینت'), findsOneWidget);
      await tester.tap(find.byKey(const Key('save-wave')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final c = s.settings.customChannels.value.single;
      expect(c.sources, ['fm://105.7']);
      expect(c.waveOnly, isTrue);
      expect(c.fm, '105.7 FM');
      expect(s.catalog.byId(c.id), isNotNull);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('who speaks, what is sung and what is recited stand apart', (tester) async {
    final s = await services();
    final session = _Written();
    final at = DateTime(2026);
    var id = 0;
    CaptionLine line(String t, {Manner m = Manner.talk, int? n, String? who, String? place}) =>
        CaptionLine(id: id++, text: t, at: at, manner: m, speaker: n, who: who, place: place);
    session.captions.lines.addAll([
      line('سلام وروڼو', n: 1, who: 'کوربه'),
      line('ښه راغلاست', n: 1, who: 'کوربه'),
      line('مننه', n: 2),
      line('زما وطنه', m: Manner.nasheed),
      line('ښکلی وطنه', m: Manner.nasheed),
      line('فَبِأَيِّ آلَاءِ', m: Manner.quran, place: 'الرحمن 36'),
    ]);
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(theme: lightTheme, home: Scaffold(body: LiveText(session))),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('ویاند ۱ — کوربه'), findsOneWidget);
    expect(find.text('ویاند ۲'), findsOneWidget);
    expect(find.text('نشید'), findsOneWidget);
    expect(find.text('تلاوت'), findsOneWidget);
    expect(find.textContaining('الرحمن 36'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

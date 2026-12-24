import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/assembler.dart';
import 'package:tv_system/captions/presenter.dart';
import 'package:tv_system/captions/types.dart';

import 'fakes.dart';

void main() {
  const second = kSampleRate;

  CaptionPresenter presenter({Set<int> pauses = const {}}) {
    final p = CaptionPresenter();
    for (var i = 0; i < 400; i++) {
      p.voice.add(block(i, voiced: !pauses.contains(i ~/ 10)));
    }
    return p;
  }

  CaptionLine line(int id, String text, int from, int to, {LineKind kind = LineKind.speech}) =>
      CaptionLine(id: id, text: text, at: DateTime(2026), from: from * second, to: to * second, kind: kind);

  test('words light up with the voice; what is not heard yet is known but dim', () {
    final p = presenter();
    final lines = [line(0, 'یو دوه درې څلور', 0, 4), line(1, 'پنځه شپږ', 4, 6), line(2, 'اووه اته', 20, 22)];
    final a = p.show(lines, open: '', at: 2 * second);
    expect(a.lines, 0);
    expect(a.current, lines[0]);
    expect('${a.said} ${a.ahead}', 'یو دوه درې څلور');
    expect(a.said.split(' ').length, inInclusiveRange(2, 3));
    final b = p.show(lines, open: '', at: 5 * second);
    expect(b.lines, 1);
    expect(b.current, lines[1]);
    // Between two lines: both spoken ones are over, the next is not told.
    final c = p.show(lines, open: '', at: 10 * second);
    expect(c.lines, 2);
    expect(c.said, isEmpty);
  });

  test('a pause does not run the words on', () {
    final p = presenter(pauses: {2, 3, 4, 5, 6, 7});
    final l = [line(0, 'یو دوه درې څلور پنځه شپږ', 0, 10)];
    final before = p.show(l, open: '', at: 2 * second).said;
    expect(p.show(l, open: '', at: 7 * second).said, before);
    expect(p.show(l, open: '', at: 9 * second).said.length, greaterThan(before.length));
  });

  test('a corrected text does not take lit words back', () {
    final p = presenter();
    final said = p.show([line(0, 'یو دوه درې څلور', 0, 4)], open: '', at: 3 * second).said.split(' ').length;
    final after = p.show([line(0, 'یو دوهدرېاوږدهکلمه درې څلور پنځه', 0, 4)], open: '', at: 3 * second);
    expect(after.said.split(' ').length, greaterThanOrEqualTo(said));
  });

  test('nobody listens: everything is shown at once', () {
    final v = presenter().show([line(0, 'یو', 0, 4)], open: 'دوه', openFrom: 5 * second, openTo: 6 * second);
    expect(v.lines, 1);
    expect(v.said, 'دوه');
    expect(v.timed, isFalse);
  });

  test('unfinished text whose words have places lights each at its own', () {
    final p = presenter();
    CaptionView at(double t) => p.show(const [],
        open: 'یو دوه درې څلور',
        openFrom: 2 * second,
        openTo: 12 * second,
        openTimes: const [2 * second, 3 * second, 10 * second, 11 * second],
        at: (t * second).round());
    expect(at(1).said, isEmpty);
    expect(at(5).said, 'یو دوه');
    expect(at(9).said, 'یو دوه');
    expect(at(10.5).said, 'یو دوه درې');
    expect(at(10.5).ahead.trim(), 'څلور');
  });

  test('the text still being heard waits for its moment too', () {
    final p = presenter();
    final early = p.show([], open: 'دوه درې', openFrom: 5 * second, openTo: 8 * second, at: 2 * second);
    expect(early.said, isEmpty);
    final v = p.show([], open: 'دوه درې', openFrom: 5 * second, openTo: 8 * second, at: 5 * second);
    expect(v.said, 'دوه');
    expect(v.ahead, 'درې');
  });

  test('words written after a song began stand before its marker', () {
    final a = CaptionAssembler();
    a.setScene(AudioScene.speech, at: 0);
    a.setScene(AudioScene.music, at: 10 * second);
    a.addFinal('دا د سندرې نه مخکې خبرې وې چې وروسته راغلې.', from: 4 * second, to: 9 * second);
    expect([for (final l in a.lines) l.kind], [LineKind.speech, LineKind.music]);
    a.addFinal('او دا بیا د سندرې نه وروسته ویل کېږي.', from: 14 * second, to: 19 * second);
    expect([for (final l in a.lines) l.kind], [LineKind.speech, LineKind.music, LineKind.speech]);
  });
}

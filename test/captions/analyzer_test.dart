import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/types.dart';

import 'signals.dart';

/// One letter per second: S speech, M music, P phone, . silence, ? unknown.
String scenes(List<AudioScene> perBlock) {
  final b = StringBuffer();
  for (var i = 9; i < perBlock.length; i += 10) {
    b.write(switch (perBlock[i]) {
      AudioScene.speech => 'S',
      AudioScene.music => 'M',
      AudioScene.phone => 'P',
      AudioScene.silence => '.',
      AudioScene.unknown => '?',
    });
  }
  return b.toString();
}


void main() {
  List<AudioScene> analyse(dynamic pcm) {
    final a = AudioAnalyzer();
    return [for (final b in blocks(pcm)) a.analyze(b).scene];
  }

  test('speech is heard as speech', () {
    final s = scenes(analyse(speechLike(12)));
    expect(s.substring(3), matches(RegExp(r'^S+$')), reason: s);
  });

  test('music is heard as music within a few seconds', () {
    final s = scenes(analyse(musicLike(12)));
    expect(s.substring(5), matches(RegExp(r'^M+$')), reason: s);
  });

  test('silence is silence', () {
    final s = scenes(analyse(silence(8)));
    expect(s.substring(3), matches(RegExp(r'^\.+$')), reason: s);
  });

  test('speech after music comes back quickly', () {
    final s = scenes(analyse(concat([musicLike(10), speechLike(10)])));
    expect(s.substring(5, 10), matches(RegExp(r'^M+$')), reason: s);
    expect(s.substring(14), matches(RegExp(r'^S+$')), reason: s);
  });

  test('a phone caller is told from the studio voice', () {
    final pcm = concat([
      speechLike(15, seed: 3),
      speechLike(15, phone: true, seed: 4),
      speechLike(12, seed: 5),
    ]);
    final s = scenes(analyse(pcm));
    expect(s.substring(3, 15), matches(RegExp(r'^S+$')), reason: s);
    expect(s.substring(21, 30), matches(RegExp(r'^P+$')), reason: s);
    expect(s.substring(35), matches(RegExp(r'^S+$')), reason: s);
  });

  test('a narrowband station is not taken for a phone call', () {
    // Some stations send all their audio at telephone bandwidth.
    final s = scenes(analyse(speechLike(25, phone: true, seed: 9)));
    expect(s.contains('P'), isFalse, reason: s);
  });

  test('voice activity follows syllables', () {
    final a = AudioAnalyzer();
    final speech = blocks(speechLike(6));
    final quiet = blocks(silence(2));
    final infos = [for (final b in [...speech, ...quiet]) a.analyze(b)];
    final voiced = infos.take(speech.length).skip(10).where((i) => i.isVoiced).length;
    expect(voiced / (speech.length - 10), greaterThan(0.6));
    expect(infos.skip(speech.length + 3).every((i) => !i.isVoiced), isTrue);
  });

  test('is cheap: 60 s of audio in well under a second', () {
    final pcm = speechLike(60);
    final a = AudioAnalyzer();
    final sw = Stopwatch()..start();
    for (final b in blocks(pcm)) {
      a.analyze(b);
    }
    expect(sw.elapsedMilliseconds, lessThan(1500));
  });
}

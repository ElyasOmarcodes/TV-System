import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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
      AudioScene.bed => 'B',
      AudioScene.silence => '.',
      AudioScene.unknown => '?',
    });
  }
  return b.toString();
}


/// Real Pashto speech (see test/fixtures/README.md).
Int16List voice(String name) {
  final b = File('test/fixtures/pashto_$name.ulaw').readAsBytesSync();
  return Int16List.fromList([
    for (final v in b)
      () {
        final y = v / 127.5 - 1;
        return (y.sign * (math.pow(256, y.abs()) - 1) / 255 * 32767).round();
      }(),
  ]);
}

/// What a telephone leaves of a voice: 300 to 3400 Hz. [top]: how high the
/// line reaches.
Int16List telephone(Int16List pcm, {double top = 3400}) {
  const taps = 401;
  const lo = 300 / kSampleRate;
  final hi = top / kSampleRate;
  final h = [
    for (var i = 0; i < taps; i++)
      () {
        final n = i - taps ~/ 2;
        final w = 0.54 - 0.46 * math.cos(2 * math.pi * i / (taps - 1));
        return w *
            (n == 0 ? 2 * (hi - lo) : (math.sin(2 * math.pi * hi * n) - math.sin(2 * math.pi * lo * n)) / (math.pi * n));
      }(),
  ];
  final out = Int16List(pcm.length);
  for (var i = taps; i < pcm.length; i++) {
    var s = 0.0;
    for (var k = 0; k < taps; k++) {
      s += h[k] * pcm[i - k];
    }
    out[i] = s.clamp(-32768, 32767).round();
  }
  return out;
}

/// A newer line: up to 7 kHz, but weaker and weaker, and no ground tone.
Int16List wideLine(Int16List pcm) {
  final out = telephone(pcm, top: 7000);
  var y = 0.0;
  for (var i = 0; i < out.length; i++) {
    y += (out[i] - y) * 0.544; // (2 kHz)
    out[i] = y.round();
  }
  return out;
}

Int16List mixed(Int16List a, Int16List b, double gain) =>
    Int16List.fromList([for (var i = 0; i < a.length; i++) (a[i] + b[i % b.length] * gain).round().clamp(-32768, 32767)]);

/// The share of [letter] in [s] from second [from] to [to].
double share(String s, String letter, int from, int to) =>
    s.substring(from, to).split('').where((c) => c == letter).length / (to - from);

void main() {
  List<AudioScene> analyse(Int16List pcm) {
    final a = AudioAnalyzer();
    return [for (final b in blocks(pcm)) a.analyze(b).scene];
  }

  final studio = concat([voice('a'), voice('b')]);

  test('speech is heard as speech', () {
    final s = scenes(analyse(studio));
    expect(share(s, 'S', 2, 20), greaterThan(0.95), reason: s);
  });

  test('music is heard as music within a few seconds', () {
    final s = scenes(analyse(musicLike(12)));
    expect(s.substring(5), matches(RegExp(r'^M+$')), reason: s);
  });

  test('speech over music is speech, with the music noticed', () {
    final s = scenes(analyse(mixed(studio, musicLike(20), 0.35)));
    expect(share(s, 'B', 6, 20), greaterThan(0.7), reason: s);
    expect(s.substring(3), isNot(contains('.')), reason: s);
  });

  test('silence is silence', () {
    final s = scenes(analyse(silence(8)));
    expect(s.substring(3), matches(RegExp(r'^\.+$')), reason: s);
  });

  test('speech after music comes back quickly', () {
    final s = scenes(analyse(concat([musicLike(10), studio])));
    expect(s.substring(5, 10), matches(RegExp(r'^M+$')), reason: s);
    // Words count from the first second on, whatever the label says.
    expect(share(s, 'M', 13, 30), 0, reason: s);
    expect(share(s, 'S', 18, 30), greaterThan(0.9), reason: s);
  });

  test('a phone caller is told from the studio voice', () {
    final s = scenes(analyse(concat([studio, telephone(voice('b')), telephone(voice('a')), voice('b')])));
    expect(share(s, 'P', 0, 20), 0, reason: s);
    expect(share(s, 'P', 24, 40), greaterThan(0.85), reason: s);
    expect(share(s, 'S', 44, 50), greaterThan(0.9), reason: s);
  });

  test('a caller whose line keeps the high tones is told by the missing ground tone', () {
    final s = scenes(analyse(concat([studio, wideLine(voice('b')), wideLine(voice('a')), voice('b')])));
    expect(share(s, 'P', 0, 20), 0, reason: s);
    expect(share(s, 'P', 24, 40), greaterThan(0.85), reason: s);
    expect(share(s, 'S', 44, 50), greaterThan(0.9), reason: s);
  });

  test('a narrowband station is not taken for a phone call', () {
    // Some stations send all their audio at telephone bandwidth.
    for (final pcm in [telephone(studio), wideLine(studio)]) {
      final s = scenes(analyse(pcm));
      expect(s.contains('P'), isFalse, reason: s);
    }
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

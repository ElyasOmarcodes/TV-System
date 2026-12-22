import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/dsp/segmenter.dart';
import 'package:tv_system/captions/types.dart';

import 'signals.dart';

List<SpeechSegment> cut(Int16List pcm, {Segmenter? s}) {
  final a = AudioAnalyzer();
  final seg = s ?? Segmenter();
  final out = <SpeechSegment>[];
  var at = 0;
  for (final b in blocks(pcm)) {
    final r = seg.add(AudioBlock(pcm: b, startSample: at, info: a.analyze(b)));
    at += b.length;
    if (r != null) out.add(r);
  }
  final last = seg.flush();
  if (last != null) out.add(last);
  return out;
}

void main() {
  test('speech is cut into clips of 1.6-6.5 s at pauses', () {
    final segs = cut(speechLike(40));
    expect(segs.length, greaterThan(5));
    for (final s in segs.take(segs.length - 1)) {
      expect(s.duration.inMilliseconds, inInclusiveRange(1500, 6600));
    }
    // Clips cover most of the speech.
    final total = segs.fold<int>(0, (n, s) => n + s.pcm.length);
    expect(total / (40 * kSampleRate), greaterThan(0.7));
  });

  test('silence makes no clips', () {
    expect(cut(silence(10)), isEmpty);
  });

  test('music clips are marked as music', () {
    final segs = cut(concat([speechLike(8), musicLike(14)]));
    final musical = segs.where((s) => s.musicShare > 0.6);
    final speech = segs.where((s) => s.musicShare < 0.2);
    expect(speech, isNotEmpty);
    // Steady music has no "voiced" frames above its own floor, so it makes
    // few clips, and those are marked.
    for (final s in segs.skip(speech.length)) {
      expect(musical.contains(s) || s.voicedShare < 0.5, isTrue);
    }
  });

  test('wav header', () {
    final pcm = Int16List.fromList([0, 1000, -1000, 32767]);
    final w = wavBytes(pcm);
    final h = ByteData.sublistView(w);
    expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(w.sublist(8, 16)), 'WAVEfmt ');
    expect(h.getUint32(24, Endian.little), 16000);
    expect(h.getUint16(34, Endian.little), 16);
    expect(h.getUint32(40, Endian.little), 8);
    expect(h.getInt16(46, Endian.little), 1000);
    expect(w.length, 44 + 8);
  });
}

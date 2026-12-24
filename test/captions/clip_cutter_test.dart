import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/dsp/clip_cutter.dart';
import 'package:tv_system/captions/dsp/segmenter.dart';
import 'package:tv_system/captions/types.dart';

import 'signals.dart';

/// Tenths of a second by their loudness: 0 is silence, 9 is loud speech.
/// Each is heard [ahead] seconds after the cutter gets it.
List<SpeechSegment> cut(String loudness, {double? ahead, ClipCutter? cutter, bool end = true}) {
  final c = cutter ?? ClipCutter();
  return [
    for (final (i, l) in loudness.split('').map(int.parse).indexed)
      ?c.add(AudioBlock(
        pcm: Int16List(kBlockSamples),
        startSample: i * kBlockSamples,
        info: BlockInfo(db: -70.0 + l * 6, voiced: l > 2 ? 1 : 0, scene: AudioScene.speech, speechScore: 0.8),
      )..ahead = ahead),
    if (end) ?c.flush(),
  ];
}

double from(SpeechSegment s) => s.startSample / kSampleRate;
double seconds(SpeechSegment s) => s.duration.inMilliseconds / 1000;
double longest(List<SpeechSegment> clips) => clips.map(seconds).reduce((a, b) => a > b ? a : b);

void main() {
  test('a clip ends soon after the speaker does', () {
    final clips = cut('${'0' * 20}${'8' * 30}${'0' * 12}', end: false);
    expect(clips.length, 1);
    // A little of the quiet on both sides belongs to it.
    expect(from(clips.single), closeTo(1.7, 0.11));
    expect(seconds(clips.single), closeTo(3.6, 0.11));
  });

  test('fluent speech is cut in its quietest moment', () {
    final clips = cut('${'8' * 130}5${'8' * 100}', ahead: 33);
    expect(seconds(clips.first), closeTo(13, 0.11));
    expect(from(clips[1]), closeTo(13, 0.11));
  });

  test('a clip is as long as the reserve of the listener allows', () {
    final talk = '8' * 900;
    expect(longest(cut(talk, ahead: 33)), inInclusiveRange(15, 20));
    expect(longest(cut(talk, ahead: 14)), inInclusiveRange(8, 10));
    // Without one the text comes a little late, but it can be read.
    expect(longest(cut(talk, ahead: 2)), inInclusiveRange(4, 7));
    // Nobody listens: a channel that is only read.
    expect(longest(cut(talk)), inInclusiveRange(8, 12));
  });

  test('a slow server gets shorter clips', () {
    final slow = ClipCutter();
    for (var i = 0; i < 12; i++) {
      slow.learn(const Duration(seconds: 10), const Duration(seconds: 9));
    }
    expect(slow.cost, closeTo(0.9, 0.05));
    expect(longest(cut('8' * 900, ahead: 20)), inInclusiveRange(13, 14));
    expect(longest(cut('8' * 900, ahead: 20, cutter: slow)), inInclusiveRange(7, 9));
  });

  test('no sound of a fluent speaker is lost or sent twice', () {
    for (final ahead in [33.0, 14.0, 4.0, null]) {
      final clips = cut('${'8' * 300}0${'7' * 250}', ahead: ahead);
      expect(clips.first.startSample, 0);
      for (var i = 1; i < clips.length; i++) {
        expect(clips[i].startSample, clips[i - 1].startSample + clips[i - 1].pcm.length);
      }
      expect(clips.last.startSample + clips.last.pcm.length, 551 * kBlockSamples);
    }
  });

  test('silence and a click make no clips', () {
    expect(cut('0' * 100), isEmpty);
    expect(cut('${'0' * 20}99${'0' * 40}'), isEmpty);
  });

  test('speech with its own pauses', () {
    final a = AudioAnalyzer();
    final c = ClipCutter();
    final clips = <SpeechSegment>[];
    for (final (i, b) in blocks(speechLike(60)).indexed) {
      final s = c.add(AudioBlock(pcm: b, startSample: i * kBlockSamples, info: a.analyze(b))..ahead = 33);
      if (s != null) clips.add(s);
    }
    if (c.flush() case final s?) clips.add(s);
    expect(clips.length, inInclusiveRange(3, 8));
    expect(clips.fold(0.0, (n, s) => n + seconds(s)), greaterThan(55));
    expect(clips.every((s) => s.voicedShare > 0.4), isTrue);
  });
}

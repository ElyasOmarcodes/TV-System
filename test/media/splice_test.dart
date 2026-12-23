import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/media/frame_clock.dart';
import 'package:tv_system/media/splice.dart';

/// A 64 kbit/s, 44.1 kHz MP3 frame (208 or 209 bytes, 26.1 ms), like those
/// of the station Taleem-ul-Quran, with sound that no other frame has.
Uint8List frame(int n, {int seed = 0}) {
  final padded = n % 2 == 1;
  final f = Uint8List(208 + (padded ? 1 : 0));
  final r = Random(seed * 1000003 + n);
  for (var i = 4; i < f.length; i++) {
    f[i] = r.nextInt(255); // no 0xFF, so no false frame starts
  }
  f.setAll(0, [0xFF, 0xFB, 0x50 | (padded ? 2 : 0), 0xC0]);
  return f;
}

const perFrame = 1152 / 44100;

Uint8List frames(int from, int to, {int seed = 0}) {
  final b = BytesBuilder();
  for (var i = from; i < to; i++) {
    b.add(frame(i, seed: seed));
  }
  return b.takeBytes();
}

/// The bytes [data] in network-sized pieces.
Iterable<Uint8List> pieces(Uint8List data, [int size = 1400]) sync* {
  for (var i = 0; i < data.length; i += size) {
    yield Uint8List.sublistView(data, i, min(data.length, i + size));
  }
}

Uint8List give(Splicer s, Uint8List data, [int size = 1400]) {
  final out = BytesBuilder();
  for (final p in pieces(data, size)) {
    out.add(s.add(p));
  }
  return out.takeBytes();
}

void main() {
  final t0 = DateTime(2026, 12, 23, 7);
  DateTime at(num seconds) => t0.add(Duration(milliseconds: (seconds * 1000).round()));

  test('a frame reader finds every frame, in pieces of any size, also from the middle', () {
    final all = frames(0, 300);
    for (final size in [1, 7, 208, 1400, 100000]) {
      final r = FrameReader();
      var n = 0;
      for (final p in pieces(Uint8List.sublistView(all, 90), size)) {
        for (final f in r.add(p)) {
          n++;
          expect(f.bytes, frame(n));
        }
      }
      // The first one was cut; the last one has no follower and is whole.
      expect(n, 299);
    }
  });

  test('259 KB of the past: nothing twice, nothing lost, cut in the middle of a frame', () {
    // What Taleem-ul-Quran does: 33 s of the past at every connection.
    const burst = 1260; // frames: 262 KB
    final s = Splicer();
    s.opened(at(0));
    final whole = frames(0, 9000);
    int byteOf(int n) => (n ~/ 2) * 417 + (n % 2) * 208;
    // First connection: frames 0 … 3000 and 100 bytes.
    final out = BytesBuilder()..add(give(s, Uint8List.sublistView(whole, 0, byteOf(3000) + 100)));
    // 1.5 s later the second one starts 33 s in the past, in mid-frame.
    final live = 3000 + (1.5 / perFrame).round();
    s.opened(at(3000 * perFrame - burst * perFrame + 1.5));
    out.add(give(s, Uint8List.sublistView(whole, byteOf(live - burst) + 57, byteOf(6000) + 11)));
    expect(out.takeBytes(), Uint8List.sublistView(whole, 0, byteOf(6000) + 11));
    expect(s.gap, 0);
    expect(s.repeated, closeTo((burst - (live - 3000)) * perFrame, 0.1));
    expect(s.joints, 1);
  });

  test('the drop was longer than the past the server sends: the gap is known', () {
    final s = Splicer();
    s.opened(at(0));
    give(s, frames(0, 1000)); // 26.1 s
    s.opened(at(40)); // the first one began with frame 0, so this one begins 40 s later
    final from = (40 / perFrame).round();
    final out = give(s, frames(from, from + 500));
    expect(out, frames(from, from + 500));
    expect(s.gap, closeTo(40 - 1000 * perFrame, 0.1));
  });

  test('a server that encodes for every listener is joined by the clock', () {
    final s = Splicer();
    s.opened(at(0));
    give(s, frames(0, 2000)); // 52.2 s
    s.opened(at(30)); // begins 30 s after the first one's beginning
    final out = give(s, frames(0, 3000, seed: 7));
    final kept = out.length / 208.5;
    // 22.2 s of it are already here.
    expect(kept * perFrame, closeTo(3000 * perFrame - 22.2, 0.2));
    expect(s.repeated, closeTo(22.2, 0.2));
  });

  test('silence at the joint does not confuse it', () {
    final quiet = frame(4, seed: 99);
    Uint8List still(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) ...quiet]);
    final s = Splicer();
    s.opened(at(0));
    give(s, Uint8List.fromList([...frames(0, 400), ...still(60), ...frames(400, 800), ...still(50)]));
    s.opened(at(5));
    // The new one starts in the first silence and goes on after the last.
    final out = give(
        s, Uint8List.fromList([...still(20), ...frames(400, 800), ...still(80), ...frames(800, 1200)]));
    expect(out, Uint8List.fromList([...still(30), ...frames(800, 1200)]));
  });

  test('a broken frame is filled up when its other half is gone', () {
    final s = Splicer();
    s.opened(at(0));
    final first = Uint8List.fromList([...frames(0, 200), ...frame(200).sublist(0, 77)]);
    final out = BytesBuilder()..add(give(s, first));
    s.opened(at(60));
    out.add(give(s, frames(2300, 2600)));
    final clock = FrameClock()..add(out.takeBytes());
    // 200 whole, 1 filled up, 300 new.
    expect(clock.seconds, closeTo(501 * perFrame, 0.001));
  });
}

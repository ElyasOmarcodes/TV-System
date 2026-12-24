import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/media/mp4.dart';

Uint8List box(String type, List<int> body) {
  final n = 8 + body.length;
  return Uint8List.fromList([...u32(n), ...type.codeUnits, ...body]);
}

List<int> u32(int v) => [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];
List<int> zeros(int n) => List.filled(n, 0);

/// A movie with one track whose pieces are at [times] (track units).
Uint8List movie(int scale, List<int> times, int mark, {int flags = 0}) => Uint8List.fromList([
      ...box('ftyp', 'iso6'.codeUnits),
      ...box('moov', [
        ...box('mvhd', [...zeros(96), ...u32(2)]),
        ...box('trak', [
          ...box('tkhd', [...zeros(12), ...u32(1), ...zeros(64)]),
          ...box('mdia', box('mdhd', [...zeros(12), ...u32(scale), ...zeros(8)])),
        ]),
        ...box('mvex', box('trex', [...zeros(4), ...u32(1), ...zeros(16)])),
      ]),
      for (final t in times) ...[
        ...box('styp', 'msdh'.codeUnits),
        ...box('moof', [
          ...box('mfhd', zeros(8)),
          ...box('traf', [
            ...box('tfhd', [0, 0, 0, flags, ...u32(1)]),
            ...box('tfdt', [1, 0, 0, 0, ...u32(t ~/ 0x100000000), ...u32(t % 0x100000000)]),
          ]),
        ]),
        ...box('mdat', [mark, mark]),
      ],
    ]);

List<int> places(Uint8List d, String type) => [
      for (var i = 0; i + 4 <= d.length; i++)
        if (String.fromCharCodes(d, i, i + 4) == type) i + 4,
    ];

void main() {
  const day = 377906946;

  test('picture and sound become one movie that starts at zero', () {
    final v = movie(1000, [day * 1000, day * 1000 + 6000], 7);
    final a = movie(48000, [day * 48000 + 4800, day * 48000 + 48000 * 6], 9);
    final o = joinMp4(v, a)!;
    final view = ByteData.sublistView(o);
    expect(places(o, 'trak').length, 2);
    expect(places(o, 'trex').map((i) => view.getUint32(i + 4)), [1, 2]);
    expect(places(o, 'tfhd').map((i) => view.getUint32(i + 4)), [1, 2, 1, 2]);
    expect(places(o, 'tfdt').map((i) => view.getUint32(i + 8)), [0, 4800, 6000, 48000 * 6]);
    expect(places(o, 'mfhd').map((i) => view.getUint32(i + 4)), [1, 2, 3, 4]);
    expect(places(o, 'mdat').map((i) => o[i]), [7, 9, 7, 9]);
    // The boxes still fill the file exactly.
    var i = 0;
    while (i < o.length) {
      i += view.getUint32(i);
    }
    expect(i, o.length);
    // What the relay keeps in memory is not changed.
    expect(v, movie(1000, [day * 1000, day * 1000 + 6000], 7));
  });

  test('a picture alone; other files are refused', () {
    final o = joinMp4(movie(90000, [day * 90000], 1))!;
    expect(ByteData.sublistView(o).getUint32(places(o, 'tfdt').single + 8), 0);
    expect(joinMp4(Uint8List(100)), isNull);
    expect(joinMp4(movie(1, [1], 1, flags: 1)), isNull);
  });
}

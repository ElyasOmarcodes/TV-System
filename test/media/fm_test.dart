import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/media/fm_receiver.dart';
import 'package:tv_system/media/relay_api.dart';
import 'package:tv_system/media/relay_io.dart';

import '../../tool/fake_rtl_tcp.dart';

/// The share of the sound that is at [hz], 0–1.
double tone(Int16List s, double hz) {
  var a = 0.0, b = 0.0, all = 0.0;
  for (var i = 0; i < s.length; i++) {
    final p = 2 * math.pi * hz * i / 48000;
    a += s[i] * math.cos(p);
    b += s[i] * math.sin(p);
    all += s[i] * s[i];
  }
  return all == 0 ? 0 : 2 * (a * a + b * b) / (all * s.length);
}

void main() {
  late FakeStick stick;
  setUp(() async {
    stick = FakeStick({
      105700000: (t) => 0.6 * math.sin(2 * math.pi * 1000 * t),
      106100000: (t) => 0.6 * math.sin(2 * math.pi * 3000 * t),
      94000000: (t) => 0.4 * math.sin(2 * math.pi * 700 * t),
    });
    await stick.start();
  });
  tearDown(() => stick.stop());

  test('the wave 105.7 is heard, clean of its neighbour', () async {
    final where = '127.0.0.1:${stick.port}';
    expect(await FmReceiver.present(where), isTrue);
    final fm = await FmReceiver.open(105.7, where);
    final b = BytesBuilder();
    final q = fm.quality.first;
    await for (final d in fm.pcm) {
      b.add(d);
      if (b.length > 96000 * 1.2) break;
    }
    expect(await q, greaterThan(0.6));
    fm.close();
    final s = Int16List.sublistView(b.toBytes(), 24000);
    expect(tone(s, 1000), greaterThan(0.95));
    expect(tone(s, 3000), lessThan(0.01));
    final top = s.fold<int>(0, (m, v) => math.max(m, v.abs()));
    expect(top, inInclusiveRange(9000, 32000));
  });

  test('the scan finds what is in the air', () async {
    late List<FmFound> found;
    await for (final (_, l) in FmReceiver.scan('127.0.0.1:${stick.port}', from: 93.6, to: 94.6)) {
      found = l;
    }
    expect(found.map((f) => f.mhz), [94.0]);
  });

  test('the relay gives it to the player as sound', () async {
    final relay = IoRelay()..receiver = '127.0.0.1:${stick.port}';
    final link = (await relay.open('fm://105.7', role: RelayRole.player))!;
    final c = HttpClient();
    final res = await (await c.getUrl(Uri.parse(link.url))).close();
    expect(res.headers.contentType?.mimeType, 'audio/wav');
    final b = BytesBuilder();
    await for (final d in res) {
      b.add(d);
      if (b.length > 80000) break;
    }
    final all = b.toBytes();
    expect(String.fromCharCodes(all.take(4)), 'RIFF');
    expect(tone(Int16List.sublistView(Uint8List.fromList(all.sublist(44 + 20000, 44 + 70000))), 1000), greaterThan(0.95));
    expect(link.origin, isNotNull);
    final clip = await link.source.clip(0.2, 0.7);
    expect(clip!.extension, 'wav');
    link.close();
    c.close(force: true);
    await relay.close();
  });

  test('without a receiver it says so', () async {
    final relay = IoRelay()..receiver = '127.0.0.1:1';
    await expectLater(relay.open('fm://105.7', role: RelayRole.player), throwsA(isA<NoReceiver>()));
    await relay.close();
  });
}

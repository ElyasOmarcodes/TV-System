import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/app/play_clock.dart';
import 'package:tv_system/media/frame_clock.dart';
import 'package:tv_system/media/hls.dart';
import 'package:tv_system/media/relay_io.dart';
import 'package:tv_system/media/relay_api.dart';

import 'splice_test.dart' as splice show frame;
import 'package:tv_system/media/splice.dart' as splice show FrameReader;

/// A 128 kbit/s, 44.1 kHz MPEG-1 layer III frame (417 bytes, 26.1 ms).
Uint8List mp3Frame(int n) {
  final f = Uint8List(417);
  f.setAll(0, [0xFF, 0xFB, 0x90, 0x00]);
  f[10] = n & 0xFF;
  f[11] = n >> 8;
  return f;
}

void main() {
  group('playlists', () {
    const master = '''#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="a",DEFAULT=YES,URI="audio.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=600000,RESOLUTION=640x360,CODECS="avc1.4d401e,mp4a.40.2",AUDIO="aud"
low.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2",AUDIO="aud"
high.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1200000,RESOLUTION=854x480,CODECS="avc1.4d401e,mp4a.40.2",AUDIO="aud"
mid.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1200000,RESOLUTION=854x480,CODECS="avc1.4d401e,mp4a.40.2",AUDIO="aud"
backup.m3u8
''';
    final base = Uri.parse('http://x/live/m.m3u8');

    test('one quality is chosen by the bandwidth; the first of equals', () {
      final m = HlsMaster.parse(master, base);
      expect(m.pick(1300000)!.uri.path, '/live/mid.m3u8');
      expect(m.pick(0)!.uri.path, '/live/low.m3u8');
      expect(m.pick(1 << 40)!.uri.path, '/live/high.m3u8');
      expect(m.pick(1300000, broken: {base.resolve('mid.m3u8')})!.uri.path, '/live/backup.m3u8');
      expect(m.soundOnly(m.pick(0))!.path, '/live/audio.m3u8');
    });

    test('segments, keys, maps and byte ranges are read', () {
      final m = HlsMedia.parse('''#EXTM3U
#EXT-X-TARGETDURATION:6
#EXT-X-MEDIA-SEQUENCE:41
#EXT-X-MAP:URI="init.mp4",BYTERANGE="700@0"
#EXT-X-KEY:METHOD=AES-128,URI="k.bin"
#EXT-X-PROGRAM-DATE-TIME:2026-12-22T10:00:00Z
#EXTINF:6.006,
#EXT-X-BYTERANGE:1000@700
all.mp4
#EXTINF:5.5,
#EXT-X-BYTERANGE:900
all.mp4
''', base);
      expect(m.segments, hasLength(2));
      expect(m.segments.first.seq, 41);
      expect(m.segments.first.key, contains('http://x/live/k.bin'));
      expect(m.segments.first.dateTime, DateTime.utc(2026, 12, 22, 10));
      expect(m.segments.last.range!.start, 1700);
      expect(m.segments.last.mapRange!.length, 700);
      expect(m.ended, isFalse);
    });
  });

  test('the playing time of MP3 and AAC is counted from the frames, in any pieces', () {
    final c = FrameClock();
    final all = BytesBuilder()..add([1, 2, 0xFF, 3]); // the server cut in mid-frame
    for (var i = 0; i < 400; i++) {
      all.add(mp3Frame(i));
    }
    final b = all.takeBytes();
    for (var i = 0; i < b.length; i += 333) {
      c.add(b.sublist(i, i + 333 > b.length ? b.length : i + 333));
    }
    expect(c.locked, isTrue);
    expect(c.bytes, b.length);
    expect(c.seconds, closeTo(400 * 1152 / 44100, 0.001));
    final m = c.at(5)!;
    expect((m.$1 - 4) % 417, 0);
    expect(m.$2, closeTo(5, 0.3));
    // ADTS AAC-LC, 44.1 kHz, 200 bytes.
    final a = Uint8List(7)..setAll(0, [0xFF, 0xF1, 0x50, 0x80, 200 >> 3, (200 & 7) << 5, 0xFC]);
    expect(FrameClock.frame(a), (200, 1024 / 44100));
  });

  test('a jump of the timestamps does not move the heard moment', () {
    var now = DateTime(2026);
    final c = PlayClock(() => now)..running = true;
    c.report(Duration.zero);
    now = now.add(const Duration(milliseconds: 500));
    expect(c.seconds, closeTo(0.5, 0.001));
    c.report(const Duration(milliseconds: 500));
    now = now.add(const Duration(milliseconds: 100));
    c.report(const Duration(hours: 3)); // the encoder started over
    expect(c.seconds, closeTo(0.6, 0.02));
    now = now.add(const Duration(seconds: 9)); // no report: a stall
    expect(c.seconds, closeTo(1.3, 0.02));
  });

  group('relay', () {
    late HttpServer up;
    late IoRelay relay;
    final hits = <String, int>{};
    var newest = 5;

    setUp(() async {
      HttpOverrides.global = null;
      hits.clear();
      newest = 5;
      up = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      relay = IoRelay();
      up.listen((r) async {
        final p = r.uri.path;
        hits[p] = (hits[p] ?? 0) + 1;
        final res = r.response;
        if (p == '/m.m3u8') {
          res.write('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=500000\nlow/i.m3u8\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=3000000\nhigh/i.m3u8\n');
        } else if (p.endsWith('i.m3u8')) {
          res.write('#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:${newest - 4}\n');
          for (var i = newest - 4; i <= newest; i++) {
            res.write('#EXTINF:2.0,\ns$i.ts\n');
          }
        } else if (p.endsWith('.ts')) {
          res.add(utf8.encode('data of $p'));
        } else if (p == '/radio') {
          res.headers.contentType = ContentType('audio', 'mpeg');
          res.bufferOutput = false;
          try {
            for (var i = 0; i < 600; i++) {
              res.add(mp3Frame(i));
              if (i % 100 == 99) await res.flush();
            }
            await Future<void>.delayed(const Duration(seconds: 5));
          } catch (_) {}
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });
    });

    tearDown(() async {
      await relay.close();
      await up.close(force: true);
    });

    Future<String> read(String url) async {
      final c = HttpClient();
      final res = await (await c.getUrl(Uri.parse(url))).close();
      final s = await res.transform(utf8.decoder).join();
      c.close();
      return res.statusCode == 200 ? s : '${res.statusCode}';
    }

    String lastUrl(String playlist) => playlist.trim().split('\n').last;

    test('mpv sees one quality; both readers share one download and one clock', () async {
      final url = 'http://127.0.0.1:${up.port}/m.m3u8';
      final player = (await relay.open(url, role: RelayRole.player, maxBitrate: 1000000))!;
      final open = await read(player.url);
      expect('#EXT-X-STREAM-INF'.allMatches(open), hasLength(1));
      expect(hits['/high/i.m3u8'], isNull);
      final list = await read(lastUrl(open));
      expect(list, contains('#EXT-X-MEDIA-SEQUENCE:1'));
      expect(await read(lastUrl(list)), 'data of /low/s5.ts');
      expect(player.origin, 0);

      final capture = (await relay.open(url, role: RelayRole.capture, maxBitrate: 1000000, from: () => 4.5))!;
      final list2 = await read(lastUrl(await read(capture.url)));
      expect(list2, contains('#EXT-X-MEDIA-SEQUENCE:3')); // the piece that has 4.5 s
      expect(capture.origin, 4);
      expect(capture.source, same(player.source));
      expect(await read(lastUrl(list2)), 'data of /low/s5.ts');
      expect(hits['/low/s5.ts'], 1);

      final clip = (await player.source.clip(2.5, 5))!;
      expect(utf8.decode(clip.bytes), 'data of /low/s2.tsdata of /low/s3.ts');
      expect(clip.start, 2);
      expect(clip.end, 6);
    });

    test('a reader begins as far behind the newest sound as it wants', () async {
      final url = 'http://127.0.0.1:${up.port}/low/i.m3u8';
      Future<String> first(double behind) async {
        final l = (await relay.open(url, role: RelayRole.capture, behind: behind))!;
        final list = await read(lastUrl(await read(l.url)));
        l.close();
        return RegExp(r'SEQUENCE:(\d+)').firstMatch(list)![1]!;
      }

      expect(await first(5), '3'); // (three pieces at least)
      expect(await first(7.5), '2');
      expect(await first(34), '1'); // all there is
    });

    test('pieces the server has dropped are still served', () async {
      final url = 'http://127.0.0.1:${up.port}/low/i.m3u8';
      final l = (await relay.open(url, role: RelayRole.player))!;
      final media = lastUrl(await read(l.url));
      await read(media);
      newest = 9;
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      final list = await read(media);
      expect(list, contains('/1.ts'));
      expect(list, contains('/9.ts'));
      expect(l.source.edge, 18);
    });

    test('a refusal is said at once; other pages are not relayed', () async {
      await expectLater(relay.open('http://127.0.0.1:${up.port}/none', role: RelayRole.player),
          throwsA(isA<RelayRefused>()));
      expect(await relay.open('rtmp://x/y', role: RelayRole.player), isNull);
      final l = (await relay.open('http://127.0.0.1:${up.port}/m.m3u8', role: RelayRole.player))!;
      final u = Uri.parse(l.url);
      expect(await read(u.replace(pathSegments: ['guess', ...u.pathSegments.skip(1)]).toString()), '404');
    });

    test('a radio stream: the second reader starts at the wanted moment', () async {
      final url = 'http://127.0.0.1:${up.port}/radio';
      Future<Uint8List> some(String u, int n) async {
        final c = HttpClient();
        final res = await (await c.getUrl(Uri.parse(u))).close();
        final b = BytesBuilder();
        await for (final d in res) {
          b.add(d);
          if (b.length >= n) break;
        }
        c.close(force: true);
        return b.takeBytes();
      }

      final player = (await relay.open(url, role: RelayRole.player))!;
      await some(player.url, 5000);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final capture = (await relay.open(url, role: RelayRole.capture, from: () => 6.0))!;
      final b = await some(capture.url, 5000);
      expect(capture.origin, closeTo(6, 0.3));
      final frame = (capture.origin! / (1152 / 44100)).round();
      expect(b.sublist(0, 2), [0xFF, 0xFB]);
      expect(b[10] | b[11] << 8, frame);
      expect(hits['/radio'], 1);
      final clip = (await capture.source.clip(2, 4))!;
      expect(clip.extension, 'mp3');
      expect(clip.bytes.length, closeTo(2 * 16000, 5000));
    });

    test('a station that breaks off, stalls and repeats itself is heard whole and once', () async {
      // 64 kbit/s like Taleem-ul-Quran, 20 times as fast: every connection
      // starts 259 KB (33 s) in the past.
      final t0 = DateTime.now();
      int live() => 1300 + (DateTime.now().difference(t0).inMilliseconds * 20 / 1000 * 44100 / 1152).floor();
      var connection = 0;
      up.close(force: true);
      up = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      up.listen((r) async {
        final n = ++connection;
        final res = r.response
          ..headers.contentType = ContentType('audio', 'mpeg')
          ..bufferOutput = false;
        try {
          final from = live() - 1300 + 60 * (n - 1);
          var i = from;
          res.add(splice.frame(i++).sublist(33)); // in mid-frame
          while (true) {
            for (; i < live(); i++) {
              res.add(splice.frame(i));
            }
            await res.flush();
            await Future<void>.delayed(const Duration(milliseconds: 20));
            if (n == 1 && i > from + 2200) {
              // Broken off inside a frame.
              final s = await res.detachSocket(writeHeaders: false);
              s.add(utf8.encode('64\r\n')); // 100 bytes of the next one
              s.add(splice.frame(i).sublist(0, 100));
              await s.flush();
              s.destroy();
              return;
            }
            if (n == 2 && i > from + 2200) await Future<void>.delayed(const Duration(seconds: 9)); // silent
          }
        } catch (_) {}
      });
      await relay.close();
      relay = IoRelay(silentAfter: const Duration(milliseconds: 400));
      final link = (await relay.open('http://127.0.0.1:${up.port}/radio', role: RelayRole.player, from: () => 0))!;
      final c = HttpClient();
      final res = await (await c.getUrl(Uri.parse(link.url))).close();
      final reader = splice.FrameReader();
      final heard = <Uint8List>[];
      await for (final d in res) {
        heard.addAll([for (final f in reader.add(Uint8List.fromList(d))) f.bytes]);
        if (heard.length > 6000) break;
      }
      c.close(force: true);
      expect(connection, 3);
      // Which frame is the first one? Every one after it is the next one.
      var n = 0;
      while (!_same(heard.first, splice.frame(n))) {
        n++;
      }
      for (var i = 0; i < heard.length; i++) {
        if (!_same(heard[i], splice.frame(n + i))) fail('frame $i of ${heard.length} is not the next one');
      }
    }, timeout: const Timeout(Duration(seconds: 40)));
  });
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

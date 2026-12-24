import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/app/station_search.dart';

void main() {
  test('a Pashto name in Latin letters', () {
    expect(StationSearch.spellings('زینت'), containsAll(['zinat', 'zeenat', 'zenat']));
    expect(StationSearch.skeleton('Zeenat'), StationSearch.skeleton('زینت'));
    expect(StationSearch.skeleton('لوګر'), StationSearch.skeleton('Logar'));
  });

  test('looks under every spelling, Afghan stations first', () async {
    final asked = <String>[];
    final s = StationSearch(client: MockClient((r) async {
      final n = r.url.queryParameters['name']!;
      asked.add(n);
      return http.Response(
          jsonEncode([
            if (n == 'zeenat') ...[
              {'name': 'Zeenat FM India', 'url': 'http://a/1', 'countrycode': 'IN', 'lastcheckok': 1},
              {'name': 'Radio Zeenat Logar', 'url': 'http://b/2', 'countrycode': 'AF', 'lastcheckok': 1, 'codec': 'MP3', 'bitrate': 64},
              {'name': 'Something else', 'url': 'http://c/3', 'countrycode': 'US'},
            ],
          ]),
          200);
    }));
    final found = await s.byName('زینت راډیو', mhz: 105.7);
    expect(asked, containsAll(['زینت', 'zinat', 'zeenat', '105.7']));
    expect(found.map((f) => f.url), ['http://b/2', 'http://a/1']);
    expect(found.first.detail, 'MP3 · 64 kbps');
  });

  test('streams named in a web page', () async {
    final s = StationSearch(client: MockClient((r) async => http.Response(
        r'<title>Radio X</title><script src="https://x.af/live.js"></script><audio src="https://x.af:8000/live"></audio>'
        r'{"u":"https:\/\/cdn.x.af\/hls\/x.m3u8?a=1"} <a href="https://stream.zeno.fm/abc123">',
        200,
        headers: {'content-type': 'text/html'})));
    final found = await s.inPage('x.af');
    expect(found.map((f) => f.url),
        unorderedEquals(['https://x.af:8000/live', 'https://cdn.x.af/hls/x.m3u8?a=1', 'https://stream.zeno.fm/abc123']));
  });

  test('a stream address is itself', () async {
    final s = StationSearch(
        client: MockClient((r) async => http.Response('', 200, headers: {'content-type': 'audio/mpeg', 'icy-name': 'Zeenat'})));
    final f = (await s.inPage('http://z.af/;')).single;
    expect((f.name, f.url), ('Zeenat', 'http://z.af/;'));
  });
}

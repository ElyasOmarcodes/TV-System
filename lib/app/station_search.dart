import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'channel.dart';

/// A stream found on the internet.
class FoundStream {
  const FoundStream({required this.name, required this.url, this.country = '', this.detail = '', this.works = true, this.score = 0});
  final String name;
  final String url;
  final String country;
  final String detail;
  final bool works;
  final double score;
}

/// Looks for the online stream of a station: in the open directory
/// radio-browser.info (60,000 stations), or in a page or playlist whose
/// address the user knows.
class StationSearch {
  StationSearch({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _hosts = ['all.api.radio-browser.info', 'de1.api.radio-browser.info', 'de2.api.radio-browser.info'];

  Future<List<Object?>> _ask(Map<String, String> q) async {
    for (final h in _hosts) {
      try {
        final r = await _client.get(Uri.https(h, '/json/stations/search', {...q, 'limit': '30', 'hidebroken': 'false'}),
            headers: {'accept': 'application/json'}).timeout(const Duration(seconds: 8));
        if (r.statusCode == 200) return jsonDecode(utf8.decode(r.bodyBytes)) as List<Object?>;
      } catch (_) {}
    }
    throw const SearchFailed();
  }

  /// Streams whose name is like [name] or has the wave [mhz] in it.
  Future<List<FoundStream>> byName(String name, {String latin = '', double? mhz}) async {
    final words = {
      if (_words(name) case final n when n.isNotEmpty) n,
      if (_words(latin) case final n when n.isNotEmpty) n,
      ...spellings(_words(name)),
    }.take(9).toList();
    final answers = await Future.wait([
      for (final w in words) _ask({'name': w}).then<List<Object?>?>((v) => v, onError: (_) => null),
      if (mhz != null) _ask({'name': mhz.toStringAsFixed(1), 'countrycode': 'AF'}).then<List<Object?>?>((v) => v, onError: (_) => null),
    ]);
    if (answers.every((a) => a == null)) throw const SearchFailed();
    final want = {for (final w in words) skeleton(w)}..remove('');
    final out = <String, FoundStream>{};
    for (final j in answers.whereType<List<Object?>>().expand((a) => a).whereType<Map<String, dynamic>>()) {
      final url = '${j['url_resolved'] ?? ''}'.trim().isEmpty ? '${j['url'] ?? ''}'.trim() : '${j['url_resolved']}'.trim();
      if (!url.startsWith('http') || out.containsKey(url)) continue;
      final title = '${j['name'] ?? ''}'.trim();
      final country = '${j['countrycode'] ?? ''}'.toUpperCase();
      final lang = '${j['language'] ?? ''}'.toLowerCase();
      final have = {for (final w in title.split(RegExp(r'[\s\-_.,()|]+'))) skeleton(w)};
      var score = 0.0;
      if (want.any((w) => w.length >= 2 && have.contains(w))) score += 2;
      if (mhz != null && title.contains(mhz.toStringAsFixed(1))) score += country == 'AF' ? 2 : 0.5;
      if (country == 'AF') score += 3;
      if (lang.contains('pashto') || lang.contains('dari')) score += 2;
      if (j['lastcheckok'] == 1) score += 0.5;
      if (score < 2) continue;
      final kbps = (j['bitrate'] as num?)?.toInt() ?? 0;
      out[url] = FoundStream(
        name: title,
        url: url,
        country: '${j['country'] ?? ''}',
        detail: ['${j['codec'] ?? ''}', if (kbps > 0) '$kbps kbps'].where((s) => s.isNotEmpty && s != 'UNKNOWN').join(' · '),
        works: j['lastcheckok'] == 1,
        score: score,
      );
    }
    return (out.values.toList()..sort((a, b) => b.score.compareTo(a.score))).take(12).toList();
  }

  static final _generic = RegExp(r'(^|\s)(راډیو|رادیو|radio|fm|اف\s*ام|غږ راډیو)(?=\s|$)', caseSensitive: false);

  static String _words(String s) =>
      foldForSearch(s).replaceAll(_generic, ' ').replaceAll(RegExp(r'\d+(\.\d+)?'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  static const _letters = {
    'ا': 'a', 'آ': 'a', 'ب': 'b', 'پ': 'p', 'ت': 't', 'ټ': 't', 'ث': 's', 'ج': 'j', 'چ': 'ch', 'ح': 'h', 'خ': 'kh', 'ځ': 'z', 'څ': 's', //
    'د': 'd', 'ډ': 'd', 'ذ': 'z', 'ر': 'r', 'ړ': 'r', 'ز': 'z', 'ژ': 'zh', 'ږ': 'zh', 'س': 's', 'ش': 'sh', 'ښ': 'sh', 'ص': 's', 'ض': 'z',
    'ط': 't', 'ظ': 'z', 'ع': 'a', 'غ': 'gh', 'ف': 'f', 'ق': 'q', 'ک': 'k', 'ګ': 'g', 'گ': 'g', 'ل': 'l', 'م': 'm', 'ن': 'n', 'ڼ': 'n',
    'و': 'o', 'ه': 'h', 'ی': 'i', 'ې': 'e', 'ۍ': 'ai', 'ئ': 'i',
  };

  /// Ways a Pashto or Dari name is written in Latin letters: «زینت» →
  /// zinat, zeenat, zenat, zynat.
  static List<String> spellings(String name) {
    if (!name.runes.any((r) => r >= 0x600 && r <= 0x6FF)) return const [];
    var all = [''];
    const vowels = 'aeiou';
    for (final w in name.split(' ').take(2)) {
      var forms = [''];
      final l = [for (var i = 0; i < w.length; i++) _letters[w[i]] ?? ''].where((e) => e.isNotEmpty).toList();
      for (var i = 0; i < l.length; i++) {
        final ways = switch (l[i]) {
          'i' when i > 0 && i + 1 < l.length => const ['i', 'ee', 'e'],
          'i' => const ['i', 'y'],
          'o' => i == 0 ? const ['w'] : const ['o', 'u', 'oo'],
          final x => [x],
        };
        final next = <String>[];
        for (final f in forms) {
          for (final x in ways) {
            // Two consonants meet: a short «a» stands between them.
            final gap = f.isNotEmpty && !vowels.contains(f[f.length - 1]) && !vowels.contains(x[0]);
            next.add('$f${gap ? 'a' : ''}$x');
          }
        }
        forms = next.take(6).toList();
      }
      all = [for (final a in all) for (final f in forms) a.isEmpty ? f : '$a $f'].take(6).toList();
    }
    return all.where((s) => s.length > 2).toList();
  }

  /// The consonants of a word in either writing: «زینت», «Zeenat» → znt.
  static String skeleton(String w) {
    final b = StringBuffer();
    for (final c in foldForSearch(w).split('')) {
      b.write(_letters[c] ?? c);
    }
    final s = b.toString().replaceAll(RegExp('[^a-z]'), '');
    if (s.isEmpty) return '';
    return s.replaceAll(RegExp('[aeiouyw]'), '').replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
  }

  static final _stream = RegExp(
      r'''https?:\\?/\\?/[^\s"'<>\\]+(?:\\/[^\s"'<>\\]+)*?(?:\.m3u8|\.mp3|\.aac|\.pls|\.m3u|/stream|/live|/listen|;stream(?:\.nsv)?|/radio)(?:\?[^\s"'<>\\]*)?(?=["'\s<>\\]|$)''',
      caseSensitive: false);
  static final _known = RegExp(
      r'''https?://(?:stream\.zeno\.fm|stream\.radiojar\.com|streams?\.radio\.co|s\d+\.radio\.co|[\w.-]*caster\.fm|[\w.-]*radioca\.st|[\w.-]*shoutca\.st|cast\.[\w.-]+)[^\s"'<>\\]*''',
      caseSensitive: false);

  /// The streams at [address]: itself when it is one, those in a playlist,
  /// or those a web page (a station's site, a player page) names.
  Future<List<FoundStream>> inPage(String address) async {
    var a = address.trim();
    if (!a.contains('://')) a = 'https://$a';
    final uri = Uri.tryParse(a);
    if (uri == null || !uri.scheme.startsWith('http') || uri.host.isEmpty) return const [];
    http.StreamedResponse res;
    try {
      res = await _client.send(http.Request('GET', uri)).timeout(const Duration(seconds: 12));
    } catch (_) {
      throw const SearchFailed();
    }
    final type = (res.headers['content-type'] ?? '').toLowerCase();
    final path = uri.path.toLowerCase();
    void drop() => unawaited(res.stream.listen((_) {}).cancel());
    if (res.statusCode >= 400) {
      drop();
      throw SearchFailed(res.statusCode);
    }
    final list = type.contains('scpls') || path.endsWith('.pls') || (path.endsWith('.m3u') || type.contains('mpegurl')) && !path.endsWith('.m3u8');
    if (!list && (type.startsWith('audio/') || type.startsWith('video/') || type.contains('mpegurl') || type.contains('ogg'))) {
      drop();
      return [FoundStream(name: res.headers['icy-name'] ?? uri.host, url: a, detail: type.split(';').first)];
    }
    // At most half a megabyte: a page, not a broadcast.
    final bytes = <int>[];
    try {
      await for (final d in res.stream.timeout(const Duration(seconds: 8))) {
        bytes.addAll(d);
        if (bytes.length > 512 * 1024) break;
      }
    } catch (_) {}
    final text = utf8.decode(bytes, allowMalformed: true);
    if (text.contains('#EXT-X-')) return [FoundStream(name: uri.host, url: a, detail: 'HLS')];
    if (list) {
      return [
        for (final m in RegExp(r'https?://\S+').allMatches(text)) FoundStream(name: uri.host, url: m[0]!),
      ];
    }
    final title = RegExp('<title[^>]*>([^<]*)', caseSensitive: false).firstMatch(text)?[1]?.trim() ?? uri.host;
    final found = <String>{};
    for (final m in [..._stream.allMatches(text), ..._known.allMatches(text)]) {
      final u = m[0]!.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
      if (!RegExp(r'\.(js|css|png|jpe?g|svg|html?)(\?|$)').hasMatch(u)) found.add(u);
    }
    return [for (final u in found.take(12)) FoundStream(name: title, url: u)];
  }

  void close() => _client.close();
}

class SearchFailed implements Exception {
  const SearchFailed([this.status]);
  final int? status;
}

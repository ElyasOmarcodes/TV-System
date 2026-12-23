import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'channel.dart';
import 'station_search.dart';

/// The channel directory.
///
/// Ships inside the app (assets/catalog.json) so it works offline at once,
/// and refreshes itself from `catalog/channels.json` in the project's
/// GitHub repository: when a channel moves to a new stream address, the
/// file is fixed once and every installed app picks it up, without a new
/// release. (This is how community TV apps keep their links alive.)
class Catalog extends ChangeNotifier {
  Catalog({this.remote});

  /// Where newer directories are published.
  final Uri? remote;

  static const _cacheKey = 'catalog.cache';

  List<Channel> _builtIn = const [];
  List<Channel> _custom = const [];
  List<Channel> channels = const [];
  List<FmEntry> fm = const [];
  Map<String, String> provinces = const {};
  Map<String, Channel> _byId = const {};
  String updated = '';

  Channel? byId(String id) => _byId[id];

  Future<void> load({SharedPreferences? prefs, String? assetJson}) async {
    final asset = assetJson ?? await rootBundle.loadString('assets/catalog.json');
    _apply(asset);
    final cached = prefs?.getString(_cacheKey);
    if (cached != null) _apply(cached, onlyIfNewer: true);
  }

  /// Fetches the published directory; keeps the current one on any error.
  Future<bool> refresh(SharedPreferences prefs, {http.Client? client}) async {
    final uri = remote;
    if (uri == null) return false;
    try {
      final c = client ?? http.Client();
      final res = await c.get(uri).timeout(const Duration(seconds: 10));
      if (client == null) c.close();
      if (res.statusCode != 200) return false;
      final body = utf8.decode(res.bodyBytes);
      if (_apply(body, onlyIfNewer: true)) {
        await prefs.setString(_cacheKey, body);
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Uses [json] when it is valid (and newer, if asked). Returns whether
  /// it was used.
  bool _apply(String json, {bool onlyIfNewer = false}) {
    try {
      final j = jsonDecode(json) as Map<String, dynamic>;
      if (j['format'] != 1) return false;
      final up = j['updated'] as String? ?? '';
      if (onlyIfNewer && up.compareTo(updated) <= 0) return false;
      final list = [
        for (final c in (j['channels'] as List).cast<Map<String, dynamic>>()) Channel.fromJson(c),
      ];
      if (list.where((c) => c.playable).length < 5) return false; // a broken file
      _builtIn = list;
      fm = [for (final f in ((j['fm'] as List?) ?? const []).cast<Map<String, dynamic>>()) FmEntry.fromJson(f)];
      provinces = {
        for (final p in ((j['provinces'] as List?) ?? const []).cast<Map<String, dynamic>>())
          p['id'] as String: p['name'] as String,
      };
      updated = up;
      _rebuild();
      return true;
    } catch (_) {
      return false;
    }
  }

  void setCustom(List<Channel> custom) {
    _custom = custom;
    _rebuild();
  }

  void _rebuild() {
    // Channels without a direct stream are not shown.
    channels = [..._custom, ..._builtIn.where((c) => c.playable)];
    _byId = {for (final c in [..._builtIn, ..._custom]) c.id: c};
    notifyListeners();
  }

  /// Channels matching [query] by name, Latin name or FM frequency, and
  /// the FM entries for a typed frequency ("105.2", "۱۰۵٫۲").
  /// Stations known by their wave only, by name or province in either
  /// writing: «زینت» finds "Radio Zinat".
  Iterable<FmEntry> fmNamed(String query) {
    final words = [for (final w in foldForSearch(query).split(' ')) if (w.length > 1 && w != 'راډیو' && w != 'radio') w];
    if (words.isEmpty) return const [];
    return fm.where((f) {
      if (f.channelId != null) return false;
      final name = foldForSearch('${f.name} ${f.latin}'), place = foldForSearch(provinces[f.place] ?? f.place);
      return words.every((w) {
        if (name.contains(w) || place.contains(w) || f.place.contains(w)) return true;
        final k = StationSearch.skeleton(w);
        return k.length >= 2 && name.split(' ').any((n) => StationSearch.skeleton(n) == k);
      });
    });
  }

  SearchResult search(String query, {ChannelKind? kind, Set<String> favourites = const {}}) {
    final q = foldForSearch(query);
    final mhz = double.tryParse(q.replaceAll('fm', '').replaceAll('mhz', '').trim());
    final fmHits = <FmEntry>[];
    final viaFm = <String>{};
    if (mhz != null && mhz >= 76 && mhz <= 108.5) {
      final whole = !q.contains('.');
      for (final f in fm) {
        final hit = whole ? f.mhz.floor() == mhz.floor() : (f.mhz - mhz).abs() < 0.05;
        if (hit) {
          fmHits.add(f);
          if (f.channelId != null) viaFm.add(f.channelId!);
        }
      }
    }
    if (mhz == null && q.length >= 2) fmHits.addAll(fmNamed(q));
    final list = channels.where((c) {
      if (kind != null && c.kind != kind) return false;
      if (q.isEmpty) return true;
      return c.search.contains(q) || viaFm.contains(c.id);
    }).toList();
    if (favourites.isNotEmpty) {
      // Favourites first, otherwise the directory order.
      final fav = list.where((c) => favourites.contains(c.id)).toList();
      final rest = list.where((c) => !favourites.contains(c.id));
      return SearchResult([...fav, ...rest], fmHits);
    }
    return SearchResult(list, fmHits);
  }
}

class SearchResult {
  const SearchResult(this.channels, this.fm);
  final List<Channel> channels;
  final List<FmEntry> fm;
}

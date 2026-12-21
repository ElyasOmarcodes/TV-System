import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/channels.dart';
import 'models.dart';

enum PlaybackStatus { idle, loading, playing, paused, error }

/// App-wide state: playback (one shared player), favorites, recents,
/// settings and per-day watch/listen time. Saved on the device.
class AppState extends ChangeNotifier {
  AppState({this.enablePlayback = true});

  /// False in widget tests, where no native player exists.
  final bool enablePlayback;

  Player? _player;
  VideoController? _video;
  final List<StreamSubscription<Object?>> _subs = [];
  SharedPreferences? _prefs;
  Timer? _ticker;
  Timer? _timeout;

  // ---- playback ----
  Channel? current;
  PlaybackStatus status = PlaybackStatus.idle;
  String? errorText;
  double volume = 100;

  VideoController? get videoController => _video;
  bool get isPlaying => status == PlaybackStatus.playing;
  bool get isActive => current != null;

  // ---- library ----
  final Set<String> _favorites = {};
  final List<String> recent = [];
  final List<String> recentSearches = [];

  // ---- settings ----
  bool darkMode = false;
  Color accent = const Color(0xFFA70D67);

  /// 'yyyy-mm-dd' -> [tv seconds, radio seconds].
  final Map<String, List<int>> usage = {};

  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return; // storage unavailable (e.g. sandboxed web frame): run in memory
    }
    final p = _prefs!;
    _favorites.addAll(p.getStringList('favorites') ?? const []);
    recent.addAll(p.getStringList('recent') ?? const []);
    recentSearches.addAll(p.getStringList('searches') ?? const []);
    darkMode = p.getBool('dark') ?? false;
    final a = p.getInt('accent');
    if (a != null) accent = Color(a);
    final raw = p.getString('usage');
    if (raw != null) {
      try {
        (jsonDecode(raw) as Map<String, dynamic>).forEach((k, v) {
          final l = (v as List).cast<int>();
          usage[k] = [l[0], l[1]];
        });
      } catch (_) {}
    }
    notifyListeners();
  }

  void _save() {
    final p = _prefs;
    if (p == null) return;
    p.setStringList('favorites', _favorites.toList());
    p.setStringList('recent', recent);
    p.setStringList('searches', recentSearches);
    p.setBool('dark', darkMode);
    p.setInt('accent', accent.toARGB32());
    p.setString('usage', jsonEncode(usage));
  }

  Player _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = Player();
    _player = player;
    _video = VideoController(player);
    _subs.addAll([
      player.stream.playing.listen((playing) {
        if (current == null) return;
        if (playing) {
          status = PlaybackStatus.playing;
          errorText = null;
        } else if (status == PlaybackStatus.playing) {
          status = PlaybackStatus.paused;
        }
        notifyListeners();
      }),
      player.stream.buffering.listen((buffering) {
        if (current == null || status == PlaybackStatus.error) return;
        if (buffering && status != PlaybackStatus.paused) {
          status = PlaybackStatus.loading;
        } else if (!buffering && player.state.playing) {
          status = PlaybackStatus.playing;
        }
        notifyListeners();
      }),
      player.stream.error.listen((message) {
        if (current == null) return;
        status = PlaybackStatus.error;
        errorText = message;
        notifyListeners();
      }),
    ]);
    return player;
  }

  Future<void> play(Channel channel) async {
    current = channel;
    status = PlaybackStatus.loading;
    errorText = null;
    recent
      ..remove(channel.id)
      ..insert(0, channel.id);
    if (recent.length > 12) recent.removeRange(12, recent.length);
    _save();
    _startTicker();
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 25), () {
      if (current?.id == channel.id && status == PlaybackStatus.loading) {
        status = PlaybackStatus.error;
        errorText = 'timeout';
        notifyListeners();
      }
    });
    notifyListeners();
    if (!enablePlayback) {
      _timeout?.cancel();
      status = PlaybackStatus.playing;
      notifyListeners();
      return;
    }
    try {
      final player = _ensurePlayer();
      await player.setVolume(volume);
      await player.open(Media(channel.streamUrl));
    } catch (e) {
      status = PlaybackStatus.error;
      errorText = '$e';
      notifyListeners();
    }
  }

  Future<void> togglePlayPause() async {
    if (current == null) return;
    if (status == PlaybackStatus.error) return play(current!);
    if (!enablePlayback) {
      status = isPlaying ? PlaybackStatus.paused : PlaybackStatus.playing;
      notifyListeners();
      return;
    }
    await _player?.playOrPause();
  }

  /// Play/pause for a list item: starts it when it is not current.
  void toggle(Channel channel) {
    if (current?.id == channel.id) {
      togglePlayPause();
    } else {
      play(channel);
    }
  }

  Future<void> stop() async {
    current = null;
    status = PlaybackStatus.idle;
    errorText = null;
    _ticker?.cancel();
    _timeout?.cancel();
    notifyListeners();
    await _player?.stop();
  }

  void setVolume(double v) {
    volume = v;
    _player?.setVolume(v);
    notifyListeners();
  }

  bool isCurrent(Channel c) => current?.id == c.id;

  // ---- usage tracking ----
  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _startTicker() {
    _ticker?.cancel();
    var unsaved = 0;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final c = current;
      if (c == null || status != PlaybackStatus.playing) return;
      final day = usage.putIfAbsent(dayKey(DateTime.now()), () => [0, 0]);
      day[c.isTv ? 0 : 1]++;
      if (++unsaved >= 30) {
        unsaved = 0;
        _pruneUsage();
        _save();
      }
      if ((day[0] + day[1]) % 60 == 0) {
        notifyListeners(); // refresh dashboard once a minute
      }
    });
  }

  void _pruneUsage() {
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    usage.removeWhere((k, _) => k.compareTo(dayKey(cutoff)) < 0);
  }

  /// Seconds watched (tv) and listened (radio) on [day].
  (int tv, int radio) usageOn(DateTime day) {
    final u = usage[dayKey(day)];
    return u == null ? (0, 0) : (u[0], u[1]);
  }

  // ---- favorites / searches ----
  bool isFavorite(Channel c) => _favorites.contains(c.id);

  List<Channel> get favorites =>
      allChannels.where((c) => _favorites.contains(c.id)).toList();

  List<Channel> get recentChannels =>
      [for (final id in recent) ?channelById(id)];

  void toggleFavorite(Channel c) {
    if (!_favorites.remove(c.id)) _favorites.add(c.id);
    _save();
    notifyListeners();
  }

  void addRecentSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    recentSearches
      ..remove(q)
      ..insert(0, q);
    if (recentSearches.length > 6) {
      recentSearches.removeRange(6, recentSearches.length);
    }
    _save();
    notifyListeners();
  }

  void clearSearches() {
    recentSearches.clear();
    _save();
    notifyListeners();
  }

  void setDarkMode(bool v) {
    darkMode = v;
    _save();
    notifyListeners();
  }

  void setAccent(Color c) {
    accent = c;
    _save();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _timeout?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }
}

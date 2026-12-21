import 'package:material_ui/material_ui.dart';

enum MediaKind { tv, radio }

/// Opens the full player for a channel/station id.
typedef OpenPlayer = void Function(MediaKind kind, String id);

class Channel {
  const Channel({
    required this.id,
    required this.name,
    required this.category,
    required this.program,
    required this.nextProgram,
    required this.viewers,
    required this.colorIndex,
  });

  final String id;
  final String name;
  final String category;
  final String program;
  final String nextProgram;

  /// Mock viewer count label, e.g. "۱۲.۴ زره".
  final String viewers;
  final int colorIndex;

  String get letter => name.characters.first;
}

class Station {
  const Station({
    required this.id,
    required this.name,
    required this.frequency,
    required this.category,
    required this.program,
    required this.listeners,
    required this.colorIndex,
  });

  final String id;
  final String name;

  /// Mock FM frequency label, e.g. "98.5 FM".
  final String frequency;
  final String category;
  final String program;
  final String listeners;
  final int colorIndex;

  String get letter => name.characters.first;
}

class GuideEntry {
  const GuideEntry({
    required this.time,
    required this.channelName,
    required this.program,
    required this.live,
  });

  final String time;
  final String channelName;
  final String program;
  final bool live;
}

class ContinueItem {
  const ContinueItem({required this.channelId, required this.progress});

  final String channelId;

  /// 0..1 watched fraction (mock).
  final double progress;
}

/// App-wide UI state for phase 1. Everything here is in-memory mock state;
/// real playback/persistence arrive in later phases.
class AppState extends ChangeNotifier {
  final Set<String> _favorites = {'tv-tolo', 'radio-hindukush'};

  String? playingId;
  MediaKind? playingKind;
  bool isPlaying = false;

  bool darkMode = false;

  /// Deep magenta accent (default). Changeable in Settings.
  Color accent = const Color(0xFFA70D67);

  String language = 'ps';

  final List<String> recentSearches = ['طلوع', 'خبرونه', 'هندوکش غږ'];

  bool isFavorite(String id) => _favorites.contains(id);

  int get favoritesCount => _favorites.length;

  void toggleFavorite(String id) {
    if (!_favorites.remove(id)) {
      _favorites.add(id);
    }
    notifyListeners();
  }

  bool isCurrent(String id) => playingId == id;

  /// Start (or resume) mock playback of [id].
  void play(MediaKind kind, String id) {
    playingKind = kind;
    playingId = id;
    isPlaying = true;
    notifyListeners();
  }

  void togglePlayPause() {
    if (playingId == null) return;
    isPlaying = !isPlaying;
    notifyListeners();
  }

  /// Play/pause toggle for a specific item: starts it if it is not current.
  void toggleItem(MediaKind kind, String id) {
    if (playingId == id) {
      togglePlayPause();
    } else {
      play(kind, id);
    }
  }

  void stop() {
    playingId = null;
    playingKind = null;
    isPlaying = false;
    notifyListeners();
  }

  void setDarkMode(bool value) {
    darkMode = value;
    notifyListeners();
  }

  void setAccent(Color color) {
    accent = color;
    notifyListeners();
  }

  void addRecentSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    recentSearches.remove(q);
    recentSearches.insert(0, q);
    if (recentSearches.length > 6) {
      recentSearches.removeRange(6, recentSearches.length);
    }
    notifyListeners();
  }
}

/// Core data types for TV channels and radio stations.
library;

enum MediaKind { tv, radio }

/// Where a broadcaster works from: inside Afghanistan or abroad
/// (diaspora and international services in Afghan languages).
enum Region { inside, abroad }

enum Category { news, general, entertainment, music, religious, education, movies }

extension CategoryLabel on Category {
  String get label => switch (this) {
        Category.news => 'خبرونه',
        Category.general => 'عمومي',
        Category.entertainment => 'تفریح',
        Category.music => 'موسیقي',
        Category.religious => 'دیني',
        Category.education => 'ښوونه',
        Category.movies => 'فلمونه',
      };
}

extension RegionLabel on Region {
  String get label => switch (this) {
        Region.inside => 'د هېواد دننه',
        Region.abroad => 'له بهر',
      };
}

/// One live TV channel or radio station.
class Channel {
  const Channel({
    required this.id,
    required this.kind,
    required this.name,
    required this.latinName,
    required this.region,
    required this.category,
    required this.languages,
    this.streamUrl,
    this.youtubeChannelId,
    this.logoUrl,
    this.frequency,
    this.verified = true,
    this.custom = false,
    this.colorIndex = 0,
  });

  final String id;
  final MediaKind kind;

  /// Name in Pashto/Dari script, shown in the UI.
  final String name;

  /// Latin name, used for search and as a subtitle.
  final String latinName;
  final Region region;
  final Category category;

  /// Broadcast languages, e.g. ['پښتو', 'دري'].
  final List<String> languages;

  /// Direct live stream: HLS (.m3u8) for TV, MP3/AAC/HLS for radio.
  /// Played in the app's own player and recordable.
  final String? streamUrl;

  /// YouTube channel that broadcasts live: played in YouTube's embedded
  /// player (used alone, or as the fallback when [streamUrl] fails).
  final String? youtubeChannelId;

  /// Logo image (network); a letter tile is shown when absent or broken.
  final String? logoUrl;

  /// FM frequency label when known, e.g. "93.5 FM".
  final String? frequency;

  /// False when the stream could not be reached during the last check
  /// (it may still work from other networks or at other hours).
  final bool verified;

  /// Added by the user (Settings → Add channel / import M3U).
  final bool custom;
  final int colorIndex;

  bool get isTv => kind == MediaKind.tv;
  bool get hasDirect => streamUrl != null && streamUrl!.isNotEmpty;
  bool get hasYoutube => youtubeChannelId != null;
  bool get youtubeOnly => !hasDirect && hasYoutube;

  /// Only direct streams can be recorded.
  bool get recordable => hasDirect;

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'name': name,
        'latinName': latinName,
        'region': region.name,
        'category': category.name,
        'languages': languages,
        'streamUrl': streamUrl,
        'youtubeChannelId': youtubeChannelId,
        'logoUrl': logoUrl,
        'frequency': frequency,
        'colorIndex': colorIndex,
      };

  static Channel fromJson(Map<String, dynamic> j) => Channel(
        id: j['id'] as String,
        kind: MediaKind.values.byName(j['kind'] as String),
        name: j['name'] as String,
        latinName: (j['latinName'] as String?) ?? '',
        region: Region.values.byName((j['region'] as String?) ?? 'abroad'),
        category:
            Category.values.byName((j['category'] as String?) ?? 'general'),
        languages: [...((j['languages'] as List?) ?? const []).cast<String>()],
        streamUrl: j['streamUrl'] as String?,
        youtubeChannelId: j['youtubeChannelId'] as String?,
        logoUrl: j['logoUrl'] as String?,
        frequency: j['frequency'] as String?,
        colorIndex: (j['colorIndex'] as int?) ?? 0,
        custom: true,
      );

  String get letter {
    final t = name.trim();
    return t.isEmpty ? '?' : String.fromCharCode(t.runes.first);
  }

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return name.toLowerCase().contains(q) ||
        latinName.toLowerCase().contains(q) ||
        category.label.contains(q) ||
        (frequency?.toLowerCase().contains(q) ?? false);
  }
}

/// A scheduled or finished recording of a direct stream.
class Recording {
  Recording({
    required this.id,
    required this.channelId,
    required this.channelName,
    required this.start,
    required this.duration,
    this.path,
    this.status = RecordingStatus.scheduled,
  });

  final String id;
  final String channelId;
  final String channelName;
  DateTime start;
  Duration duration;
  String? path;
  RecordingStatus status;

  DateTime get end => start.add(duration);

  Map<String, Object?> toJson() => {
        'id': id,
        'channelId': channelId,
        'channelName': channelName,
        'start': start.toIso8601String(),
        'duration': duration.inSeconds,
        'path': path,
        'status': status.name,
      };

  static Recording fromJson(Map<String, dynamic> j) => Recording(
        id: j['id'] as String,
        channelId: j['channelId'] as String,
        channelName: j['channelName'] as String,
        start: DateTime.parse(j['start'] as String),
        duration: Duration(seconds: j['duration'] as int),
        path: j['path'] as String?,
        status: RecordingStatus.values.byName(j['status'] as String),
      );
}

enum RecordingStatus { scheduled, recording, done, failed }

/// Health of a direct stream after an in-app check.
enum StreamHealth { unknown, checking, online, offline }

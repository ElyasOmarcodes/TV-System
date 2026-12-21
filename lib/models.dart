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
    required this.streamUrl,
    this.frequency,
    this.verified = true,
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

  /// Live stream: HLS (.m3u8) for TV, MP3/AAC/HLS for radio.
  final String streamUrl;

  /// FM frequency label when known, e.g. "93.5 FM".
  final String? frequency;

  /// False when the stream could not be reached during the last check
  /// (it may still work from other networks or at other hours).
  final bool verified;
  final int colorIndex;

  bool get isTv => kind == MediaKind.tv;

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

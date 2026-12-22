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

// ---- broadcast frequencies (tuner) ----

enum Band { fm, satellite }

/// A province (FM) of Afghanistan.
class Province {
  const Province(this.id, this.name, this.latin);

  final String id;
  final String name;
  final String latin;
}

/// A TV satellite position.
class Satellite {
  const Satellite(this.id, this.name, this.position);

  final String id;
  final String name;

  /// Orbital position, e.g. "52.5°E".
  final String position;
}

/// Where a station is found on air: an FM frequency in a province, or a
/// satellite transponder. A phone or PC cannot receive these signals
/// itself (no FM or DVB-S tuner), so the app links each frequency to the
/// station's internet stream: tuning to 105.2 plays that station online.
class Frequency {
  const Frequency({
    required this.id,
    required this.band,
    required this.mhz,
    required this.name,
    required this.place,
    this.latin = '',
    this.channelId,
    this.pol,
    this.symbolRate,
    this.system,
    this.source = '',
    this.confirmed = true,
    this.custom = false,
  });

  final String id;
  final Band band;

  /// FM: MHz (e.g. 105.2). Satellite: downlink frequency in MHz (10762).
  final double mhz;

  /// Station or channel name as broadcast.
  final String name;

  /// Latin spelling, used to find the stream online.
  final String latin;

  /// FM: province id. Satellite: satellite id.
  final String place;

  /// Linked channel in the catalogue (built-in or user-added).
  final String? channelId;

  /// Satellite polarisation: 'H' or 'V'.
  final String? pol;

  /// Satellite symbol rate (kS/s), e.g. 27500.
  final int? symbolRate;

  /// Satellite system: 'DVB-S' or 'DVB-S2'.
  final String? system;

  /// Where the entry comes from, with its year.
  final String source;

  /// False when sources disagree or the entry is old.
  final bool confirmed;

  /// Registered by the user.
  final bool custom;

  bool get isFm => band == Band.fm;

  String get mhzText => isFm
      ? mhz.toStringAsFixed(1)
      : (mhz == mhz.roundToDouble()
          ? mhz.toStringAsFixed(0)
          : mhz.toStringAsFixed(1));

  /// "105.2 FM" or "10762 H 30000".
  String get label => isFm
      ? '$mhzText FM'
      : [mhzText, ?pol, if (symbolRate != null) '$symbolRate'].join(' ');

  bool sameTuning(Frequency o) =>
      band == o.band &&
      place == o.place &&
      (mhz - o.mhz).abs() < 0.05 &&
      (isFm || pol == o.pol);

  Frequency copyWith({String? channelId, String? name}) => Frequency(
        id: id,
        band: band,
        mhz: mhz,
        name: name ?? this.name,
        latin: latin,
        place: place,
        channelId: channelId ?? this.channelId,
        pol: pol,
        symbolRate: symbolRate,
        system: system,
        source: source,
        confirmed: confirmed,
        custom: custom,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'band': band.name,
        'mhz': mhz,
        'name': name,
        'latin': latin,
        'place': place,
        'channelId': channelId,
        'pol': pol,
        'symbolRate': symbolRate,
        'system': system,
        'source': source,
      };

  static Frequency fromJson(Map<String, dynamic> j) => Frequency(
        id: j['id'] as String,
        band: Band.values.byName(j['band'] as String),
        mhz: (j['mhz'] as num).toDouble(),
        name: j['name'] as String,
        latin: (j['latin'] as String?) ?? '',
        place: j['place'] as String,
        channelId: j['channelId'] as String?,
        pol: j['pol'] as String?,
        symbolRate: j['symbolRate'] as int?,
        system: j['system'] as String?,
        source: (j['source'] as String?) ?? '',
        custom: true,
      );
}

/// Western digits for Pashto/Dari (۰-۹) and Arabic (٠-٩) ones, and '.'
/// for the Arabic decimal sign and comma.
String westernDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + r - 0x06F0);
    } else if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + r - 0x0660);
    } else if (r == 0x066B || r == 0x060C || r == 0x2C) {
      b.write('.');
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// Reads an FM frequency from free text: "105.2", "105,2 FM", "۱۰۵٫۲",
/// "FM105.2", "1052" (as 105.2). Null when it is not in 87.5–108.0 MHz.
double? parseFm(String text) {
  final m = RegExp(r'(\d{2,4})(?:\.(\d))?').firstMatch(westernDigits(text));
  if (m == null) return null;
  var v = double.parse(m.group(2) == null
      ? m.group(1)!
      : '${m.group(1)}.${m.group(2)}');
  if (m.group(2) == null && v >= 875 && v <= 1080) v /= 10;
  if (v < 87.5 || v > 108.0) return null;
  return (v * 10).round() / 10;
}

/// A satellite transponder typed by the user: "10762 H", "11220V 27500".
class SatQuery {
  const SatQuery(this.mhz, this.pol, this.symbolRate);

  final double mhz;
  final String? pol;
  final int? symbolRate;
}

SatQuery? parseSat(String text) {
  final t = westernDigits(text).toUpperCase();
  final m = RegExp(r'(\d{4,5}(?:\.\d+)?)\s*([HVLR])?(?:\D+(\d{3,5}))?')
      .firstMatch(t);
  if (m == null) return null;
  final mhz = double.parse(m.group(1)!);
  if (mhz < 3000 || mhz > 13000) return null;
  return SatQuery(
    mhz,
    m.group(2),
    m.group(3) == null ? null : int.parse(m.group(3)!),
  );
}

/// Station name reduced for comparison: lower case, one spelling for
/// Arabic/Persian/Pashto letter variants, and no generic words such as
/// "radio", "FM", "TV" or frequencies.
String normalizeName(String s) {
  var t = westernDigits(s).toLowerCase();
  const letters = {
    'ي': 'ی', 'ى': 'ی', 'ې': 'ی', 'ۍ': 'ی', 'ئ': 'ی', 'ك': 'ک', 'ګ': 'گ',
    'ة': 'ه', 'ۀ': 'ه', 'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ډ': 'د', 'ټ': 'ت',
    'ړ': 'ر', 'ښ': 'ش', 'ځ': 'ز', 'ږ': 'ژ', 'څ': 'چ', 'ڼ': 'ن',
    '\u200c': ' ',
  };
  letters.forEach((k, v) => t = t.replaceAll(k, v));
  const generic = [
    'radio', 'radyo', 'fm', 'tv', 'television', 'channel', 'network',
    'رادیو', 'رادیوی', 'تلویزیون', 'تلویزون', 'اف ام', 'ایف ایم', 'شبکه',
    'live', 'online', 'hd', 'afghanistan', 'afghan',
  ];
  t = t.replaceAll(RegExp(r'[0-9.]+'), ' ');
  for (final g in generic) {
    t = t.replaceAll(RegExp('(^|\\s)$g(?=\\s|\$)'), ' ');
  }
  return t.replaceAll(RegExp(r'[^\p{L}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// True when two station names very probably mean the same station.
bool sameStation(String a, String b) {
  final x = normalizeName(a);
  final y = normalizeName(b);
  if (x.length < 3 || y.length < 3) return false;
  return x == y || x.contains(y) || y.contains(x);
}

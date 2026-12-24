/// Reading and writing HLS playlists, as far as the relay needs it.
///
/// Plain Dart, no I/O.
library;

/// One quality of a master playlist.
class HlsVariant {
  const HlsVariant({
    required this.uri,
    required this.bandwidth,
    this.height,
    this.codecs,
    this.audioGroup,
  });

  final Uri uri;
  final int bandwidth;
  final int? height;
  final String? codecs;
  final String? audioGroup;

  /// Known to hold sound only.
  bool get audioOnly {
    final c = codecs;
    if (c == null || c.isEmpty || height != null) return false;
    return c.split(',').every((e) => e.trim().startsWith('mp4a') || e.trim().startsWith('ac-3') || e.trim() == 'mp3');
  }
}

/// A separate sound track of a master playlist.
class HlsAudio {
  const HlsAudio({required this.group, required this.uri, required this.isDefault});

  final String group;
  final Uri uri;
  final bool isDefault;
}

class HlsMaster {
  const HlsMaster(this.variants, this.audio);

  final List<HlsVariant> variants;
  final List<HlsAudio> audio;

  static bool matches(String text) => text.contains('#EXT-X-STREAM-INF');

  static HlsMaster parse(String text, Uri base) {
    final variants = <HlsVariant>[];
    final audio = <HlsAudio>[];
    Map<String, String>? inf;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        inf = attributes(line.substring(18));
      } else if (line.startsWith('#EXT-X-MEDIA:')) {
        final a = attributes(line.substring(13));
        final uri = a['URI'];
        if (a['TYPE'] == 'AUDIO' && uri != null && a['GROUP-ID'] != null) {
          audio.add(HlsAudio(group: a['GROUP-ID']!, uri: base.resolve(uri), isDefault: a['DEFAULT'] == 'YES'));
        }
      } else if (!line.startsWith('#') && inf != null) {
        variants.add(HlsVariant(
          uri: base.resolve(line),
          bandwidth: int.tryParse(inf['BANDWIDTH'] ?? '') ?? int.tryParse(inf['AVERAGE-BANDWIDTH'] ?? '') ?? 0,
          height: int.tryParse((inf['RESOLUTION'] ?? '').split('x').last),
          codecs: inf['CODECS'],
          audioGroup: inf['AUDIO'],
        ));
        inf = null;
      }
    }
    return HlsMaster(variants, audio);
  }

  /// The best quality within [maxBandwidth]; without one that small, the
  /// smallest. Sound-only variants are not a picture.
  ///
  /// Of several with the same size the first one listed wins: the others
  /// are backups from another encoder ([broken] ones are passed over).
  HlsVariant? pick(int maxBandwidth, {Set<Uri> broken = const {}}) {
    final all = [for (final v in variants) if (!broken.contains(v.uri)) v];
    final video = [for (final v in all) if (!v.audioOnly) v];
    HlsVariant? best;
    HlsVariant? smallest;
    for (final v in video.isEmpty ? all : video) {
      if (smallest == null || v.bandwidth < smallest.bandwidth) smallest = v;
      if (v.bandwidth <= maxBandwidth && (best == null || v.bandwidth > best.bandwidth)) best = v;
    }
    return best ?? smallest;
  }

  /// The sound track that belongs to [v], when it is a playlist of its own.
  HlsAudio? audioOf(HlsVariant v) {
    final g = [for (final a in audio) if (a.group == v.audioGroup) a];
    if (g.isEmpty) return null;
    return g.firstWhere((a) => a.isDefault, orElse: () => g.first);
  }

  /// The smallest playlist that has the sound: a sound-only variant, the
  /// sound track, or null (the sound is only in the picture's segments).
  Uri? soundOnly(HlsVariant? beside) {
    if (beside != null) {
      if (beside.audioOnly) return beside.uri;
      final a = audioOf(beside);
      if (a != null) return a.uri;
    }
    final only = [for (final v in variants) if (v.audioOnly) v]..sort((a, b) => a.bandwidth.compareTo(b.bandwidth));
    if (only.isNotEmpty) return only.first.uri;
    if (beside == null && audio.isNotEmpty) return audio.first.uri;
    return null;
  }

  static final _attr = RegExp(r'([A-Z0-9-]+)=("([^"]*)"|[^,]*)');

  static Map<String, String> attributes(String s) => {
        for (final m in _attr.allMatches(s)) m[1]!: m[3] ?? m[2]!,
      };
}

/// A part of a file: `#EXT-X-BYTERANGE`.
class HlsRange {
  const HlsRange(this.start, this.length);
  final int start;
  final int length;
  String get header => 'bytes=$start-${start + length - 1}';
}

class HlsSegment {
  const HlsSegment({
    required this.seq,
    required this.uri,
    required this.duration,
    this.range,
    this.discontinuity = false,
    this.dateTime,
    this.key,
    this.map,
    this.mapRange,
  });

  final int seq;
  final Uri uri;
  final double duration;
  final HlsRange? range;
  final bool discontinuity;
  final DateTime? dateTime;

  /// The `#EXT-X-KEY` line in force, its URI made absolute.
  final String? key;

  /// The `#EXT-X-MAP` file in force (fragmented MP4).
  final Uri? map;
  final HlsRange? mapRange;
}

class HlsMedia {
  const HlsMedia({
    required this.segments,
    required this.target,
    required this.version,
    required this.ended,
  });

  final List<HlsSegment> segments;
  final double target;
  final int version;
  final bool ended;

  static HlsMedia parse(String text, Uri base) {
    var seq = 0;
    var target = 6.0;
    var version = 3;
    var ended = false;
    double? dur;
    HlsRange? range;
    var disc = false;
    DateTime? pdt;
    String? key;
    Uri? map;
    HlsRange? mapRange;
    var rangeEnd = 0;
    final out = <HlsSegment>[];
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        dur = double.tryParse(line.substring(8).split(',').first.trim()) ?? target;
      } else if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        seq = int.tryParse(line.substring(22).trim()) ?? 0;
      } else if (line.startsWith('#EXT-X-TARGETDURATION:')) {
        target = double.tryParse(line.substring(22).trim()) ?? target;
      } else if (line.startsWith('#EXT-X-VERSION:')) {
        version = int.tryParse(line.substring(15).trim()) ?? version;
      } else if (line == '#EXT-X-DISCONTINUITY') {
        disc = true;
      } else if (line == '#EXT-X-ENDLIST') {
        ended = true;
      } else if (line.startsWith('#EXT-X-PROGRAM-DATE-TIME:')) {
        pdt = DateTime.tryParse(line.substring(25).trim())?.toUtc();
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        range = _range(line.substring(17), rangeEnd);
        rangeEnd = range == null ? 0 : range.start + range.length;
      } else if (line.startsWith('#EXT-X-KEY:')) {
        final a = HlsMaster.attributes(line.substring(11));
        if (a['METHOD'] == 'NONE') {
          key = null;
        } else {
          final u = a['URI'];
          key = u == null ? line : line.replaceFirst('"$u"', '"${base.resolve(u)}"');
        }
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final a = HlsMaster.attributes(line.substring(11));
        final u = a['URI'];
        map = u == null ? null : base.resolve(u);
        mapRange = a['BYTERANGE'] == null ? null : _range(a['BYTERANGE']!, 0);
      } else if (!line.startsWith('#')) {
        out.add(HlsSegment(
          seq: seq++,
          uri: base.resolve(line),
          duration: dur ?? target,
          range: range,
          discontinuity: disc,
          dateTime: pdt,
          key: key,
          map: map,
          mapRange: mapRange,
        ));
        dur = null;
        range = null;
        disc = false;
        pdt = null;
      }
    }
    return HlsMedia(segments: out, target: target, version: version, ended: ended);
  }

  static HlsRange? _range(String s, int next) {
    final p = s.trim().split('@');
    final n = int.tryParse(p.first);
    if (n == null) return null;
    return HlsRange(p.length > 1 ? int.tryParse(p[1]) ?? next : next, n);
  }
}

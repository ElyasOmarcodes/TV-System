import '../captions/policy.dart';

enum ChannelKind { tv, radio }

/// A TV channel or radio station with its stream addresses.
class Channel {
  Channel({
    required this.id,
    required this.kind,
    required this.name,
    this.latin = '',
    this.region = '',
    this.category = '',
    this.langs = const [],
    this.sources = const [],
    this.logo,
    this.fm,
    this.custom = false,
  }) : search = _fold('$name $latin $id ${fm ?? ''}');

  factory Channel.fromJson(Map<String, dynamic> j, {bool custom = false}) => Channel(
        id: j['id'] as String,
        kind: j['kind'] == 'radio' ? ChannelKind.radio : ChannelKind.tv,
        name: j['name'] as String,
        latin: j['latin'] as String? ?? '',
        region: j['region'] as String? ?? '',
        category: j['category'] as String? ?? '',
        langs: (j['langs'] as List?)?.cast<String>() ?? const [],
        sources: [
          for (final s in (j['sources'] as List?) ?? const [])
            if (s is Map && s['url'] is String) s['url'] as String
            else if (s is String) s,
        ],
        logo: j['logo'] as String?,
        fm: j['fm'] as String?,
        custom: custom,
      );

  final String id;
  final ChannelKind kind;
  final String name;
  final String latin;

  /// inside / abroad
  final String region;
  final String category;

  /// ISO 639-1 codes of the languages spoken ("ps", "fa").
  final List<String> langs;

  /// Stream addresses, best first.
  final List<String> sources;
  final String? logo;

  /// "105.2 FM" when the station is also on air in Afghanistan.
  final String? fm;

  /// Added by the user in Settings.
  final bool custom;

  /// Lower-case name, Latin name and frequency, for search.
  final String search;

  bool get isRadio => kind == ChannelKind.radio;
  bool get playable => sources.isNotEmpty;

  CaptionTarget get captionTarget =>
      CaptionTarget(id: id, name: name, urls: sources, langs: langs, isRadio: isRadio);

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': isRadio ? 'radio' : 'tv',
        'name': name,
        if (latin.isNotEmpty) 'latin': latin,
        'langs': langs,
        'sources': [for (final s in sources) {'url': s}],
        if (fm != null) 'fm': fm,
      };

  String get langLabel => langs.map(langName).join(' · ');
}

/// An FM frequency heard somewhere in Afghanistan.
class FmEntry {
  FmEntry({required this.mhz, required this.place, required this.name, this.channelId, this.unconfirmed = false});

  factory FmEntry.fromJson(Map<String, dynamic> j) => FmEntry(
        mhz: (j['mhz'] as num).toDouble(),
        place: j['place'] as String? ?? '',
        name: j['name'] as String? ?? '',
        channelId: j['channel'] as String?,
        unconfirmed: j['unconfirmed'] == true,
      );

  final double mhz;

  /// Province id ("kabul", "logar").
  final String place;
  final String name;

  /// The channel with an online stream, when there is one.
  final String? channelId;
  final bool unconfirmed;

  String get label => '${mhz.toStringAsFixed(1)} FM';
}

String langName(String code) => switch (code) {
      'ps' => 'پښتو',
      'fa' => 'دري',
      'en' => 'انګلیسي',
      'ar' => 'عربي',
      'ur' => 'اردو',
      'uz' => 'ازبکي',
      'tk' => 'ترکمني',
      _ => code,
    };

/// Lower case, Persian digits as Latin, Arabic letter forms unified.
String _fold(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    var c = r;
    if (c >= 0x06F0 && c <= 0x06F9) c = c - 0x06F0 + 0x30; // ۰-۹
    if (c >= 0x0660 && c <= 0x0669) c = c - 0x0660 + 0x30; // ٠-٩
    if (c == 0x064A || c == 0x0649) c = 0x06CC;
    if (c == 0x0643) c = 0x06A9;
    if (c == 0x066B) c = 0x2E; // Arabic decimal separator
    b.writeCharCode(c);
  }
  return b.toString();
}

String foldForSearch(String s) => _fold(s.trim());

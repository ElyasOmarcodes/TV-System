/// What to watch for on the channels, and what to do when it happens.
///
/// Everything under `lib/rules/` is plain Dart (no Flutter import), like
/// the caption engine it listens to.
library;

/// The mood of the people talking.
enum Mood { angry, happy, sad, afraid, insulting, threatening, mocking, excited }

/// Things heard without understanding a word.
enum SoundEvent {
  /// A song or music alone.
  music,

  /// Talking over music (news beds, reports, advertisements).
  bed,

  /// A caller on a telephone line.
  phone,

  /// Nothing on air.
  silence,
}

/// How serious a match is.
enum Severity { info, warning, urgent }

/// Whether one condition is enough or all must hold in the same passage.
enum JoinMode { any, all }

/// What is saved with a match, besides the text.
enum Evidence { text, audio, video }

/// One condition the user has set.
class Rule {
  const Rule({
    required this.id,
    required this.name,
    this.icon = 'rule',
    this.enabled = true,
    this.severity = Severity.warning,
    this.join = JoinMode.any,
    this.words = const [],
    this.exclude = const [],
    this.topic = '',
    this.moods = const {},
    this.sounds = const {},
    this.soundSeconds = 5,
    this.channels = const {},
    this.fromMinute,
    this.toMinute,
    this.evidence = Evidence.audio,
    this.before = 10,
    this.after = 10,
    this.quiet = 60,
    this.notify = true,
    this.template,
  });

  factory Rule.fromJson(Map<String, dynamic> j) {
    Set<T> set<T extends Enum>(String key, List<T> values) => {
          for (final n in (j[key] as List?) ?? const [])
            for (final v in values)
              if (v.name == n) v,
        };
    T one<T extends Enum>(String key, List<T> values, T or) => values.asNameMap()[j[key]] ?? or;
    return Rule(
      id: j['id'] as String,
      name: j['name'] as String,
      icon: j['icon'] as String? ?? 'rule',
      enabled: j['enabled'] as bool? ?? true,
      severity: one('severity', Severity.values, Severity.warning),
      join: one('join', JoinMode.values, JoinMode.any),
      words: [...((j['words'] as List?) ?? const []).cast<String>()],
      exclude: [...((j['exclude'] as List?) ?? const []).cast<String>()],
      topic: j['topic'] as String? ?? '',
      moods: set('moods', Mood.values),
      sounds: set('sounds', SoundEvent.values),
      soundSeconds: j['soundSeconds'] as int? ?? 5,
      channels: {...((j['channels'] as List?) ?? const []).cast<String>()},
      fromMinute: j['fromMinute'] as int?,
      toMinute: j['toMinute'] as int?,
      evidence: one('evidence', Evidence.values, Evidence.audio),
      before: j['before'] as int? ?? 10,
      after: j['after'] as int? ?? 10,
      quiet: j['quiet'] as int? ?? 60,
      notify: j['notify'] as bool? ?? true,
      template: j['template'] as String?,
    );
  }

  final String id;
  final String name;

  /// Name of the picture shown with it (see `ui/icons.dart`).
  final String icon;
  final bool enabled;
  final Severity severity;
  final JoinMode join;

  /// Any of these words or phrases is said. Endings are allowed for:
  /// «کابل» also finds «کابله».
  final List<String> words;

  /// Not when one of these is said in the same passage.
  final List<String> exclude;

  /// What the talk is about, in the user's own words (judged by Gemini).
  final String topic;
  final Set<Mood> moods;
  final Set<SoundEvent> sounds;

  /// A sound counts after it has lasted this long.
  final int soundSeconds;

  /// Channel ids; empty: every captioned channel.
  final Set<String> channels;

  /// Only between these minutes of the day (may pass midnight).
  final int? fromMinute;
  final int? toMinute;

  final Evidence evidence;

  /// Seconds saved around the passage.
  final int before;
  final int after;

  /// Seconds in which more matches join the same warning.
  final int quiet;
  final bool notify;

  /// The template it was made from.
  final String? template;

  /// Needs Gemini to judge the passage.
  bool get judged => topic.trim().isNotEmpty || moods.isNotEmpty;
  bool get empty => words.isEmpty && !judged && sounds.isEmpty;

  bool watches(String channelId, DateTime t) {
    if (!enabled || empty) return false;
    if (channels.isNotEmpty && !channels.contains(channelId)) return false;
    final from = fromMinute, to = toMinute;
    if (from == null || to == null || from == to) return true;
    final m = t.hour * 60 + t.minute;
    return from < to ? m >= from && m < to : m >= from || m < to;
  }

  Rule copyWith({
    String? id,
    String? name,
    String? icon,
    bool? enabled,
    Severity? severity,
    JoinMode? join,
    List<String>? words,
    List<String>? exclude,
    String? topic,
    Set<Mood>? moods,
    Set<SoundEvent>? sounds,
    int? soundSeconds,
    Set<String>? channels,
    (int, int)? Function()? hours,
    Evidence? evidence,
    int? before,
    int? after,
    int? quiet,
    bool? notify,
    String? template,
  }) {
    final h = hours == null ? null : hours();
    return Rule(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      enabled: enabled ?? this.enabled,
      severity: severity ?? this.severity,
      join: join ?? this.join,
      words: words ?? this.words,
      exclude: exclude ?? this.exclude,
      topic: topic ?? this.topic,
      moods: moods ?? this.moods,
      sounds: sounds ?? this.sounds,
      soundSeconds: soundSeconds ?? this.soundSeconds,
      channels: channels ?? this.channels,
      fromMinute: hours == null ? fromMinute : h?.$1,
      toMinute: hours == null ? toMinute : h?.$2,
      evidence: evidence ?? this.evidence,
      before: before ?? this.before,
      after: after ?? this.after,
      quiet: quiet ?? this.quiet,
      notify: notify ?? this.notify,
      template: template ?? this.template,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'icon': icon,
        'enabled': enabled,
        'severity': severity.name,
        'join': join.name,
        'words': words,
        'exclude': exclude,
        'topic': topic,
        'moods': [for (final m in moods) m.name],
        'sounds': [for (final s in sounds) s.name],
        'soundSeconds': soundSeconds,
        'channels': [...channels],
        'fromMinute': fromMinute,
        'toMinute': toMinute,
        'evidence': evidence.name,
        'before': before,
        'after': after,
        'quiet': quiet,
        'notify': notify,
        'template': template,
      };
}

String moodName(Mood m) => switch (m) {
      Mood.angry => 'قهرجن',
      Mood.happy => 'خوشحاله',
      Mood.sad => 'غمجن',
      Mood.afraid => 'وېرېدلی',
      Mood.insulting => 'سپکاوی',
      Mood.threatening => 'ګواښ',
      Mood.mocking => 'ملنډې',
      Mood.excited => 'هیجاني',
    };

String soundName(SoundEvent s) => switch (s) {
      SoundEvent.music => 'موسیقي یا سندره',
      SoundEvent.bed => 'خبرې د موسیقۍ سره',
      SoundEvent.phone => 'ټلیفوني اړیکه',
      SoundEvent.silence => 'چوپتیا',
    };

String severityName(Severity s) => switch (s) {
      Severity.info => 'معلومات',
      Severity.warning => 'خبرداری',
      Severity.urgent => 'بېړنی',
    };

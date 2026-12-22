import 'rule.dart';

/// Something a rule was waiting for.
class Alert {
  Alert({
    required this.id,
    required this.ruleId,
    required this.ruleName,
    required this.icon,
    required this.severity,
    required this.channelId,
    required this.channelName,
    required this.at,
    required this.text,
    this.found = const [],
    this.why = '',
    this.mood,
    this.sound,
    this.count = 1,
    this.seen = false,
    this.kept = false,
    this.audio,
    this.video,
    this.seconds = 0,
    this.saving = false,
  });

  factory Alert.fromJson(Map<String, dynamic> j) => Alert(
        id: j['id'] as String,
        ruleId: j['rule'] as String,
        ruleName: j['name'] as String? ?? '',
        icon: j['icon'] as String? ?? 'rule',
        severity: Severity.values.asNameMap()[j['severity']] ?? Severity.warning,
        channelId: j['channel'] as String,
        channelName: j['channelName'] as String? ?? '',
        at: DateTime.parse(j['at'] as String),
        text: j['text'] as String? ?? '',
        found: [...((j['found'] as List?) ?? const []).cast<String>()],
        why: j['why'] as String? ?? '',
        mood: Mood.values.asNameMap()[j['mood']],
        sound: SoundEvent.values.asNameMap()[j['sound']],
        count: j['count'] as int? ?? 1,
        seen: j['seen'] == true,
        kept: j['kept'] == true,
        audio: j['audio'] as String?,
        video: j['video'] as String?,
        seconds: (j['seconds'] as num?)?.toDouble() ?? 0,
      );

  final String id;
  final String ruleId;
  final String ruleName;
  final String icon;
  final Severity severity;
  final String channelId;
  final String channelName;
  final DateTime at;

  /// What was said (for a sound: empty).
  String text;

  /// The words that matched, as they were said.
  List<String> found;

  /// Why Gemini says it fits, in one short Pashto sentence.
  String why;
  Mood? mood;
  final SoundEvent? sound;

  /// How many matches joined this one.
  int count;
  bool seen;

  /// The user wants to keep it: never deleted by itself.
  bool kept;

  /// File names in the alerts folder.
  String? audio;
  String? video;
  double seconds;

  /// The recording is still being made.
  bool saving;

  Map<String, Object?> toJson() => {
        'id': id,
        'rule': ruleId,
        'name': ruleName,
        'icon': icon,
        'severity': severity.name,
        'channel': channelId,
        'channelName': channelName,
        'at': at.toIso8601String(),
        'text': text,
        'found': found,
        'why': why,
        'mood': mood?.name,
        'sound': sound?.name,
        'count': count,
        'seen': seen,
        'kept': kept,
        'audio': audio,
        'video': video,
        'seconds': seconds,
      };
}

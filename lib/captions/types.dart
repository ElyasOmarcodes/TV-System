/// Shared types of the live-caption engine.
///
/// Everything under `lib/captions/` is plain Dart (no Flutter import), so
/// the same engine can later run headless as a caption server
/// (`dart compile exe`) that captions each channel once for all users.
library;

import 'dart:typed_data';

/// Audio format used everywhere in the engine: 16 kHz, mono, 16-bit PCM.
const int kSampleRate = 16000;

/// The engine moves audio in 100 ms blocks.
const int kBlockSamples = 1600;
const Duration kBlockDuration = Duration(milliseconds: 100);

/// What is on air, as the audio analyser hears it.
enum AudioScene {
  /// Not decided yet (first seconds).
  unknown,

  /// Nothing, or too quiet to transcribe.
  silence,

  /// Somebody talking, without music.
  speech,

  /// Music, songs, jingles: not sent for transcription in chunk mode.
  music,

  /// Speech with telephone bandwidth: a caller on the phone.
  phone,

  /// Somebody talking while music plays under it.
  bed;

  /// Somebody is talking.
  bool get hasSpeech => this == speech || this == phone || this == bed;
}

/// Analysis of one 100 ms block.
class BlockInfo {
  const BlockInfo({
    required this.db,
    required this.voiced,
    required this.scene,
    required this.speechScore,
  });

  /// Loudness in dBFS (about -90 for silence, -20 for normal speech).
  final double db;

  /// Share of the block's 20 ms frames that carry voice-like energy (0-1).
  final double voiced;

  /// The current (smoothed) scene.
  final AudioScene scene;

  /// 0 = clearly music, 1 = clearly speech (last 3 s).
  final double speechScore;

  bool get isVoiced => voiced >= 0.3;
}

/// One block of audio with its analysis.
class AudioBlock {
  AudioBlock({
    required this.pcm,
    required this.startSample,
    required this.info,
  });

  /// [kBlockSamples] samples (fewer only at the very end of a stream).
  final Int16List pcm;

  /// Position of the first sample on the session's audio clock.
  final int startSample;
  final BlockInfo info;

  /// What is heard in it. (A later decision may set it right.)
  late AudioScene scene = info.scene;

  /// The broadcast time of the first sample on the relay's clock.
  double? streamTime;

  /// When the block was handed to the engine (set by the pacer).
  DateTime? releasedAt;

  int get endSample => startSample + pcm.length;
}

/// Kinds of caption lines.
enum LineKind { speech, music, phone, info }

/// Where a speech line's text stands.
enum TextState {
  /// The streaming model's text; not going to be checked.
  live,

  /// The streaming model's text, being checked by a stronger model.
  checking,

  /// Checked: the text is the stronger model's.
  verified,

  /// Checking failed or every model was resting: the streaming text stays.
  kept,
}

/// One caption line: a finished sentence or segment, or a marker such as
/// "music" or "caller on the phone".
class CaptionLine {
  CaptionLine({
    required this.id,
    required this.text,
    required this.at,
    this.kind = LineKind.speech,
    this.lang,
    this.latency,
    this.phone = false,
    this.state = TextState.live,
    this.segments = const [],
    this.model,
    this.liveText,
    this.from,
    this.to,
  });

  final int id;

  /// The speech of this line on the session's audio clock, in samples.
  final int? from;
  final int? to;
  final String text;
  final TextState state;

  /// The engine's pieces of text (finals) this line is made of.
  final List<int> segments;

  /// The model that checked the text ([TextState.verified]).
  final String? model;

  /// The streaming text before it was checked (when it differed).
  final String? liveText;

  CaptionLine copyWith({String? text, TextState? state, String? model, String? liveText}) => CaptionLine(
        id: id,
        text: text ?? this.text,
        at: at,
        kind: kind,
        lang: lang,
        latency: latency,
        phone: phone,
        state: state ?? this.state,
        segments: segments,
        model: model ?? this.model,
        liveText: liveText ?? this.liveText,
        from: from,
        to: to,
      );

  /// Wall-clock time the line was finished.
  final DateTime at;
  final LineKind kind;

  /// BCP-47 language code when the engine reports one ("fa-IR").
  final String? lang;

  /// From the end of the speech to the text appearing.
  final Duration? latency;

  /// Spoken while the analyser heard telephone-band audio.
  final bool phone;
}

/// State of a caption session, for the UI.
enum SessionState {
  idle,
  starting,
  listening,
  reconnecting,
  error,
  stopped,
}

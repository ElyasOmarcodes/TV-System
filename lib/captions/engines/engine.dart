import 'dart:typed_data';

import '../types.dart';

/// Something that turns audio blocks into caption text.
///
/// Engines run in two styles:
/// - streaming: audio goes up continuously and text comes back while the
///   person is still talking (interim) and when they pause (final)
///   — [GeminiLiveEngine];
/// - clip by clip: speech is cut at pauses and each clip is transcribed
///   — [GeminiChunkEngine], and [SammaaEngine] with our own model; slower
///   (clip length + request time), but works with any audio model, which
///   matters for Pashto.
abstract class CaptionEngine {
  /// Short name for the UI ("Gemini Live", "Gemini clips").
  String get label;

  Stream<EngineEvent> get events;

  Future<void> start();

  /// How long after a word its text comes, as measured so far (null: not
  /// known yet). The session hands audio over this much before it is heard.
  Duration? get textDelay;

  /// Audio in real time, in order. Must not block.
  void add(AudioBlock block);

  Future<void> stop();
}

/// An engine that can leave out sound whose text is there already.
abstract interface class SkipsAhead {
  /// Everything before [sample] is written.
  void skipTo(int sample);
}

sealed class EngineEvent {
  const EngineEvent();
}

/// Text heard so far in the current utterance; replaced by the next
/// interim or by the final.
class InterimText extends EngineEvent {
  const InterimText(this.text, {this.from, this.to});
  final String text;

  /// The speech it covers so far, in samples of the session's clock.
  final int? from;
  final int? to;
}

/// A finished piece of caption text.
class FinalText extends EngineEvent {
  const FinalText(this.text, {this.lang, this.latency, this.phone = false, this.audio, this.from, this.to, this.times, this.model, this.unsure = const {}});
  final String text;
  final String? lang;
  final Duration? latency;
  final bool phone;

  /// The speech this text was heard in (16 kHz mono), so the correction
  /// pass can transcribe it again with a stronger model.
  final Int16List? audio;

  /// The place of that speech on the session's audio clock, in samples.
  final int? from;
  final int? to;

  /// Where each of its words begins, when the engine knows.
  final List<int>? times;

  /// The model that wrote the text.
  final String? model;

  /// Words the model was not certain of, as [foldWord] writes them.
  final Set<String> unsure;
}

/// Connection state, for the UI and for error messages.
class EngineStatus extends EngineEvent {
  const EngineStatus(this.state, [this.message]);
  final EngineState state;
  final String? message;
}

/// Clips waiting for an answer (clip engines), shown as "…".
class EnginePending extends EngineEvent {
  const EnginePending(this.count);
  final int count;
}

/// Raw server traffic for the settings test screen.
class EngineDebug extends EngineEvent {
  const EngineDebug(this.text);
  final String text;
}

enum EngineState {
  connecting,
  ready,
  reconnecting,

  /// Will not recover by itself (bad key, unknown model, no quota).
  failed,
  stopped,
}

/// A Gemini error a retry will not fix.
bool isFatalGeminiError(int? httpStatus, String message) {
  final m = message.toLowerCase();
  if (httpStatus == 400 && m.contains('api key')) return true;
  if (httpStatus == 401 || httpStatus == 403 || httpStatus == 404) return true;
  return m.contains('api key not valid') ||
      m.contains('api_key_invalid') ||
      m.contains('reported as leaked') ||
      m.contains('permission denied') ||
      m.contains('not found for api version') ||
      m.contains('is not found') ||
      m.contains('not supported for');
}

/// Turns a Gemini error body or WebSocket close reason into one line of
/// Pashto with the original English kept for searching.
String explainGeminiError(String raw, {int? httpStatus}) {
  final m = raw.toLowerCase();
  String ps;
  if (m.contains('leaked')) {
    ps = 'Google دا کیلي بنده کړې، ځکه چې په عامه ځای کې خپره شوې وه؛ نوې کیلي جوړه کړئ';
  } else if (m.contains('api key not valid') || m.contains('api_key_invalid') ||
      (httpStatus == 400 && m.contains('api key'))) {
    ps = 'API کیلي سمه نه ده';
  } else if (httpStatus == 429 || m.contains('quota') || m.contains('rate') ||
      m.contains('resource_exhausted') || m.contains('resource has been exhausted')) {
    ps = 'د Gemini حد پوره شو (quota) — لږ وروسته بیا هڅه کېږي';
  } else if (httpStatus == 404 || m.contains('not found') || m.contains('not supported')) {
    ps = 'دا ماډل نشته یا دا کار نه کوي';
  } else if (httpStatus == 403 || m.contains('permission')) {
    ps = 'اجازه نشته (کیلي یا سیمه)';
  } else if (m.contains('location') || m.contains('region')) {
    ps = 'Gemini په دې سیمه کې نه چلېږي';
  } else {
    ps = 'د Gemini تېروتنه';
  }
  final short = raw.length > 160 ? '${raw.substring(0, 160)}…' : raw;
  return short.isEmpty ? ps : '$ps — $short';
}

import 'capture/capture.dart';
import 'observable.dart';
import 'policy.dart';
import 'session.dart';

/// All running caption sessions: the channel being watched plus the
/// others read beside it: eight in all, which is what one free Gemini key
/// carried in tests (nine of sixteen tries started, eight ran on).
///
/// Only one session is "audible": the one whose player is heard. Its
/// audio is paced in step with the player; the others run as fast as
/// their audio arrives.
class CaptionHub with Observable {
  CaptionHub({required this.settings, this.transcriptDir});

  static const maxSessions = 8;

  /// Read when a session starts (so a new key applies to new sessions).
  EngineSettings Function() settings;
  String? transcriptDir;

  /// Shares the player's download with the captions.
  AudioRouter? router;

  final Map<String, CaptionSession> _sessions = {};

  List<CaptionSession> get sessions => _sessions.values.toList(growable: false);

  CaptionSession? sessionOf(String channelId) => _sessions[channelId];

  bool isOn(String channelId) => _sessions.containsKey(channelId);

  bool get full => _sessions.length >= maxSessions;

  /// Starts captions for [target]. Returns null when [maxSessions] run.
  CaptionSession? start(CaptionTarget target, {bool audible = false}) {
    final existing = _sessions[target.id];
    if (existing != null) {
      if (audible) setAudible(target.id);
      return existing;
    }
    if (full) return null;
    final s = settings();
    final kind = engineFor(target, s);
    final session = CaptionSession(
      target: target,
      engine: () => buildEngine(target, s),
      refiner: (onResult) => buildRefiner(target, s, onResult, heard: audible),
      passage: (audio, onResult) => buildPassage(target, s, audio, onResult),
      ear: (session) => buildSecondEar(target, s, session.recent,
          onHeard: session.onHeard, onMissed: session.onMissed, first: session.firstEar, heard: audible),
      checkWhenNotHeard: s.check == CheckScope.all,
      audible: audible,
      // Clip captions need a whole clip plus a request: feed them a little
      // ahead of the player so the text lands while the words are heard.
      lead: kind == EngineMode.clips ? const Duration(seconds: 2) : const Duration(milliseconds: 1300),
      transcriptDir: transcriptDir,
      router: router,
    );
    _sessions[target.id] = session;
    if (audible) setAudible(target.id);
    session.start();
    notify();
    return session;
  }

  Future<void> stop(String channelId) async {
    final s = _sessions.remove(channelId);
    notify();
    await s?.stop();
  }

  /// Starts every session anew, with the settings of now.
  Future<void> restart() async {
    final old = [for (final s in sessions) (s.target, s.audible)];
    await stopAll();
    for (final (target, audible) in old) {
      start(target, audible: audible);
    }
  }

  Future<void> stopAll() async {
    final all = sessions;
    _sessions.clear();
    notify();
    for (final s in all) {
      await s.stop();
    }
  }

  /// Marks the session whose player is heard (null: none).
  void setAudible(String? channelId) {
    for (final e in _sessions.entries) {
      e.value.audible = e.key == channelId;
    }
    notify();
  }

  /// The heard player paused or is buffering.
  void setPlaybackPaused(String channelId, bool paused) {
    _sessions[channelId]?.playbackPaused = paused;
  }
}

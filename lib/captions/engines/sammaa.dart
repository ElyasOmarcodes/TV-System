import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../dsp/clip_cutter.dart';
import '../dsp/flac.dart';
import '../dsp/segmenter.dart';
import '../offload.dart';
import '../text_fix.dart';
import '../types.dart';
import 'engine.dart';
import 'sammaa_server.dart';

/// Captions of our own speech model, clip by clip.
///
/// Speech is cut at pauses ([ClipCutter]) and every clip goes to the
/// [SammaaServer]. The more a clip holds, the better its words are
/// understood, so the player stays [ClipCutter.lead] behind the broadcast:
/// the text of a long clip is there before its first word is heard.
class SammaaEngine implements CaptionEngine {
  SammaaEngine(this.server, {this.langs = const [], this.afghan = false, this.skipSongs = false, DateTime Function()? clock})
      : _now = clock ?? DateTime.now;

  final SammaaServer server;

  /// The languages the server may write (all it knows when empty).
  final List<String> langs;

  /// Pashto or Dari channel: letters of other scripts are fixed.
  final bool afghan;

  /// Music without speech is not sent.
  final bool skipSongs;
  final DateTime Function() _now;

  @override
  String get label => 'سمّاع';

  /// A clip has to end before it can be sent.
  @override
  Duration? get textDelay => null;

  final _events = StreamController<EngineEvent>.broadcast();
  final _cutter = ClipCutter();

  @override
  Stream<EngineEvent> get events => _events.stream;

  /// Clips that wait, in the order they were spoken.
  final _queue = <(int, SpeechSegment)>[];

  /// More sound than this does not wait for a server that is away (19 MB).
  static const _patience = Duration(minutes: 10);

  /// So often a clip is sent before the ones behind it stop waiting for it.
  static const _tries = 8;
  final _tried = <int, int>{};

  /// Clips under way at one time: while one is written, the next goes up.
  static const _atOnce = 2;

  final _done = <int, List<FinalText>>{};
  int _seq = 0;
  int _nextToEmit = 0;
  int _inFlight = 0;
  bool _ready = false;
  bool _asking = false;
  bool _over = false;
  Timer? _again;

  @override
  Future<void> start() async {
    _emit(const EngineStatus(EngineState.connecting));
    unawaited(_reach());
  }

  @override
  void add(AudioBlock block) {
    if (_over) return;
    final s = _cutter.add(block);
    // A second of speech is a sentence, however long the quiet around it.
    if (s == null || s.voicedShare < 0.25 && s.voicedShare * s.duration.inMilliseconds < 1000) return;
    if (skipSongs && (s.speechScore < 0.1 || s.musicShare > 0.6 && s.speechScore < 0.35)) return;
    _queue.add((_seq++, s));
    var waiting = _queue.fold(Duration.zero, (sum, c) => sum + c.$2.duration);
    while (waiting > _patience) {
      final (n, old) = _queue.removeAt(0);
      waiting -= old.duration;
      _done[n] = const [];
    }
    _pump();
  }

  /// Asks the server until it answers: a Space that sleeps wakes up.
  Future<void> _reach([int tries = 0]) async {
    if (_asking || _over) return;
    _asking = true;
    try {
      await server.about();
      _asking = false;
      if (_over) return;
      _ready = true;
      _emit(const EngineStatus(EngineState.ready));
      _pump();
    } on SammaaError catch (e) {
      _asking = false;
      _away(e, tries);
    }
  }

  void _away(SammaaError e, [int tries = 0]) {
    _ready = false;
    if (_over) return;
    if (e.fatal) {
      _over = true;
      _queue.clear();
      _emit(EngineStatus(EngineState.failed, e.message));
      return;
    }
    _emit(EngineStatus(EngineState.reconnecting, e.message));
    _again?.cancel();
    _again = Timer(Duration(seconds: math.min(1 << tries, 15)), () => _reach(math.min(tries + 1, 4)));
  }

  void _pump() {
    while (_ready && !_over && _inFlight < _atOnce && _queue.isNotEmpty) {
      _inFlight++;
      final (n, clip) = _queue.removeAt(0);
      unawaited(_write(n, clip));
    }
    _emit(EnginePending(_inFlight + _queue.length));
  }

  Future<void> _write(int n, SpeechSegment clip) async {
    final sent = _now();
    try {
      final words = await server.caption(await _pack(clip.pcm), langs: langs);
      _cutter.learn(clip.duration, _now().difference(sent));
      _done[n] = _texts(words, clip);
    } on SammaaError catch (e) {
      if (e.badSound || (_tried[n] = (_tried[n] ?? 0) + 1) >= _tries) {
        _emit(EngineDebug(e.message));
        _done[n] = const [];
      } else {
        // The clip waits in its place until the server is back.
        final at = _queue.indexWhere((c) => c.$1 > n);
        _queue.insert(at < 0 ? _queue.length : at, (n, clip));
        if (_ready) _away(e);
      }
    }
    if (_done.containsKey(n)) _tried.remove(n);
    _inFlight--;
    // In the order the clips were spoken.
    while (_done.containsKey(_nextToEmit)) {
      _done.remove(_nextToEmit++)!.forEach(_emit);
    }
    _pump();
  }

  /// About 55 kbit/s; with 48 dB (80 kbit/s) the model made as many mistakes.
  static Future<Uint8List> _pack(Int16List pcm) => Offload.run(() => flacBytes(pcm, keep: 36));

  /// The words of a clip as pieces of a line's length, cut at the longest
  /// pauses.
  List<FinalText> _texts(List<SammaaWord> words, SpeechSegment clip) {
    int place(double seconds) => clip.startSample + (seconds * kSampleRate).round();
    final latency = _now().difference(clip.endedAt);
    return [
      for (final p in pieces(words))
        FinalText(
          afghan ? fixAfghanScript(p.map((w) => w.text).join(' ')) : p.map((w) => w.text).join(' '),
          latency: latency,
          phone: clip.phone,
          model: label,
          from: place(p.first.start),
          to: place(p.last.end),
          times: [for (final w in p) place(w.start)],
          unsure: {for (final w in p) if (w.sure < unsureBelow) foldWord(w.text)},
        ),
    ];
  }

  /// Below this a word may be another one that sounds alike: about half of
  /// them were wrong, against one in six of the others.
  static const unsureBelow = 0.9;

  static List<List<SammaaWord>> pieces(List<SammaaWord> words, {int longest = 90}) {
    if (words.isEmpty) return const [];
    final all = words.fold(0, (n, w) => n + w.text.length + 1);
    if (all <= longest) return [words];
    var at = 0, before = 0;
    var widest = -1.0;
    for (var i = 1; i < words.length; i++) {
      before += words[i - 1].text.length + 1;
      if (before * 4 < all || (all - before) * 4 < all) continue;
      final pause = words[i].start - words[i - 1].end;
      if (pause > widest) (widest, at) = (pause, i);
    }
    if (at == 0) return [words];
    return [...pieces(words.sublist(0, at), longest: longest), ...pieces(words.sublist(at), longest: longest)];
  }

  @override
  Future<void> stop() async {
    _over = true;
    _again?.cancel();
    _queue.clear();
    _emit(const EngineStatus(EngineState.stopped));
    await _events.close();
    server.close();
  }

  void _emit(EngineEvent e) {
    if (!_events.isClosed) _events.add(e);
  }
}

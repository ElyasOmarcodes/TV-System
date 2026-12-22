import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'assembler.dart';
import 'capture/capture.dart';
import 'dsp/analyzer.dart';
import 'engines/engine.dart';
import 'engines/refiner.dart';
import 'observable.dart';
import 'policy.dart';
import 'transcript.dart';
import 'types.dart';

/// Live captions for one channel:
///
///   stream URL → capture (headless libmpv, own isolate) → jitter buffer
///   → analyser (speech / music / phone, voice activity) → engine
///   (Gemini Live or clips) → assembler → UI and transcript file;
///   each finished line with its audio → correction pass ([Refiner]) →
///   the line's checked text.
///
/// The channel you are listening to is released at real-time speed, in
/// step with the player, so text appears with the words. Channels you only
/// read (the monitor) are released as fast as audio arrives.
class CaptionSession with Observable {
  CaptionSession({
    required this.target,
    required CaptionEngine Function() engine,
    Refiner? Function(RefineResult onResult)? refiner,
    this.checkWhenNotHeard = true,
    bool audible = false,
    this.lead = Duration.zero,
    CaptureFactory? capture,
    String? transcriptDir,
    DateTime Function()? clock,
  })  : _engineFactory = engine,
        _refinerFactory = refiner,
        // ignore: prefer_initializing_formals
        _audible = audible,
        _capture = capture ?? captureAudio,
        _now = clock ?? DateTime.now {
    _writer = TranscriptWriter(transcriptDir, target.id, target.name);
    captions = CaptionAssembler(onLine: _writer.add, clock: _now);
  }

  final CaptionTarget target;
  final CaptionEngine Function() _engineFactory;
  final Refiner? Function(RefineResult onResult)? _refinerFactory;

  /// Lines of a channel nobody is listening to are checked too.
  final bool checkWhenNotHeard;
  Refiner? _refiner;

  /// The audio of engine pieces not yet in a closed line, by piece id.
  final _pieces = <int, Int16List>{};
  int _pieceId = 0;
  final CaptureFactory _capture;
  final DateTime Function() _now;

  /// Audio is given to the engine this much ahead of the player, to make
  /// up for the engine's own delay (the capture decoder runs ahead of
  /// playback, so this audio exists already).
  final Duration lead;

  late final CaptionAssembler captions;
  late final TranscriptWriter _writer;
  CaptionEngine? _engine;
  StreamSubscription<CaptureEvent>? _captureSub;
  StreamSubscription<EngineEvent>? _engineSub;
  Timer? _ticker;

  SessionState state = SessionState.idle;

  /// Short status or error text for the UI (Pashto).
  String? message;

  /// Level and scene, a few times a second: a separate notifier, so the
  /// text does not rebuild for the level meter.
  final meter = SessionMeter();

  /// Loudness of the last block, dBFS.
  double level = -90;
  AudioScene scene = AudioScene.unknown;
  String engineLabel = '';
  int _urlIndex = 0;
  int _captureFailures = 0;
  bool _captureRunning = false;
  bool _engineFailed = false;

  /// Raw engine and capture messages, newest last (settings test screen).
  final debug = ListQueue<String>();

  // Jitter buffer.
  final _queue = ListQueue<Int16List>();
  static const _maxQueue = 300; // 30 s
  final _analyzer = AudioAnalyzer();
  DateTime? _due;
  int _samples = 0;
  bool _audible;
  bool _paused = false;
  int _levelTicks = 0;

  bool get audible => _audible;

  /// The player of this channel is the one being heard.
  set audible(bool v) {
    if (v == _audible) return;
    _audible = v;
    _refiner?.watched = v;
    _due = _now();
    notifySoon();
  }

  /// Lines waiting for their checked text.
  int get checking => captions.checking;

  /// Lines replaced by the correction pass, and kept as they were.
  int get checked => _refiner?.replaced ?? 0;

  /// The player is paused or buffering: hold the audio so text stays in
  /// step with what is heard.
  set playbackPaused(bool v) {
    if (v == _paused) return;
    _paused = v;
    if (!v) _due = _now();
  }

  String get url => target.urls[_urlIndex.clamp(0, target.urls.length - 1)];

  String? get transcriptPath => _writer.path;

  Future<void> start() async {
    if (state != SessionState.idle && state != SessionState.stopped && state != SessionState.error) return;
    _engineFailed = false;
    _set(SessionState.starting, 'غږ پرانیستل کېږي…');
    final engine = _engineFactory();
    _engine = engine;
    engineLabel = engine.label;
    final refiner = _refinerFactory?.call(_onChecked);
    _refiner = refiner;
    refiner?.watched = _audible;
    captions
      ..refine = refiner != null
      ..onClosed = _onLineClosed;
    _engineSub = engine.events.listen(_onEngine);
    await engine.start();
    _startCapture();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) => _tick());
  }

  void _startCapture() {
    _captureSub?.cancel();
    _captureRunning = false;
    _captureSub = _capture(url).listen(_onCapture);
  }

  void _onCapture(CaptureEvent e) {
    switch (e) {
      case CapturePcm(:final pcm):
        _queue.add(pcm);
        while (_queue.length > _maxQueue) {
          _queue.removeFirst();
        }
        if (!_captureRunning) {
          _captureRunning = true;
          _captureFailures = 0;
          _due ??= _now().subtract(lead);
          if (!_engineFailed) _set(SessionState.listening, null);
        }
      case CaptureStatus(:final state, :final message):
        _log('capture ${state.name}${message == null ? '' : ': $message'}');
        if (state == CaptureState.retrying) {
          _captureRunning = false;
          _captureFailures++;
          if (_captureFailures >= 3 && target.urls.length > 1) {
            // This source does not answer: try the next one.
            _urlIndex = (_urlIndex + 1) % target.urls.length;
            _captureFailures = 0;
            _log('trying source ${_urlIndex + 1}: $url');
            _startCapture();
          }
          if (!_engineFailed) _set(SessionState.reconnecting, 'د چینل غږ بیا نښلول کېږي…');
        } else if (state == CaptureState.failed) {
          _set(SessionState.error, message ?? 'غږ نه شو اخیستل کېدای');
        }
      }
  }

  void _onEngine(EngineEvent e) {
    switch (e) {
      case InterimText(:final text):
        captions.setInterim(text);
        notifySoon();
      case FinalText(:final text, :final lang, :final latency, :final phone, :final audio):
        int? piece;
        if (audio != null && _refiner != null) {
          piece = _pieceId++;
          _pieces[piece] = audio;
          // Pieces that never made it into a line (dropped as repeats).
          if (_pieces.length > 40) _pieces.remove(_pieces.keys.first);
        }
        final added = captions.addFinal(text,
            lang: lang, latency: latency, phone: phone || scene == AudioScene.phone, segment: piece);
        if (!added && piece != null) _pieces.remove(piece);
        notifySoon();
      case EnginePending(:final count):
        captions.setPending(count);
        notifySoon();
      case EngineStatus(:final state, :final message):
        _log('engine ${state.name}${message == null ? '' : ': $message'}');
        switch (state) {
          case EngineState.failed:
            _engineFailed = true;
            _set(SessionState.error, message ?? 'د متن انجن ودرېد');
          case EngineState.reconnecting:
            if (!_engineFailed) _set(SessionState.reconnecting, message ?? 'Gemini ته بیا نښلول کېږي…');
          case EngineState.ready:
            if (_captureRunning && !_engineFailed) _set(SessionState.listening, null);
          case EngineState.connecting:
          case EngineState.stopped:
            break;
        }
      case EngineDebug(:final text):
        _log(text);
    }
  }

  /// A line is closed: its audio goes to the correction pass.
  void _onLineClosed(CaptionLine line) {
    final refiner = _refiner;
    final parts = [for (final id in line.segments) _pieces.remove(id)];
    if (refiner == null || parts.any((p) => p == null) || (!_audible && !checkWhenNotHeard)) {
      captions.keep(line.id);
      return;
    }
    final n = parts.fold<int>(0, (s, p) => s + p!.length);
    final pcm = Int16List(n);
    var o = 0;
    for (final p in parts) {
      pcm.setRange(o, o + p!.length, p);
      o += p.length;
    }
    final i = captions.lines.indexWhere((l) => l.id == line.id);
    final before = i > 0 && captions.lines[i - 1].kind == LineKind.speech ? captions.lines[i - 1].text : '';
    refiner.add(RefineJob(lineId: line.id, pcm: pcm, liveText: line.text, before: before, phone: line.phone, queuedAt: _now()));
  }

  void _onChecked(int lineId, String? text, String? model) {
    if (text == null) {
      captions.keep(lineId);
    } else {
      captions.revise(lineId, text, model: model);
    }
    notifySoon();
  }

  void _tick() {
    final now = _now();
    final engine = _engine;
    if (engine != null && _queue.isNotEmpty) {
      if (!_audible) {
        while (_queue.isNotEmpty) {
          _release(engine, now);
        }
        _due = now;
      } else if (!_paused) {
        var due = _due ?? now;
        while (_queue.isNotEmpty && !now.isBefore(due)) {
          _release(engine, now);
          due = due.add(kBlockDuration);
        }
        // Starved for a while (slow network): restart the clock so the
        // next audio does not rush out.
        if (_queue.isEmpty && now.difference(due) > const Duration(milliseconds: 600)) {
          due = now;
        }
        _due = due;
      }
    }
    final rev = captions.revision;
    captions.tick();
    if (captions.revision != rev) notifySoon(); // a pause closed the line
    if (++_levelTicks % 4 == 0) meter.notifySoon(); // level meter at 5 Hz
  }

  void _release(CaptionEngine engine, DateTime now) {
    final pcm = _queue.removeFirst();
    final info = _analyzer.analyze(pcm);
    final block = AudioBlock(pcm: pcm, startSample: _samples, info: info)..releasedAt = now;
    _samples += pcm.length;
    level = info.db;
    if (info.scene != scene) {
      scene = info.scene;
      final rev = captions.revision;
      captions.setScene(scene);
      if (captions.revision != rev) notifySoon(); // a music or phone marker
    }
    engine.add(block);
  }

  void _set(SessionState s, String? msg) {
    if (state == s && message == msg) return;
    state = s;
    message = msg;
    notifySoon();
  }

  void _log(String s) {
    final t = _now();
    debug.add('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')} $s');
    while (debug.length > 80) {
      debug.removeFirst();
    }
  }

  /// Stops capture and engine; the captions stay readable.
  Future<void> stop() async {
    _ticker?.cancel();
    _ticker = null;
    // The capture worker shuts down by itself; no need to wait for it.
    unawaited(_captureSub?.cancel());
    _captureSub = null;
    final engine = _engine;
    _engine = null;
    unawaited(_engineSub?.cancel());
    _engineSub = null;
    await engine?.stop();
    captions.flush();
    _refiner?.stop();
    _refiner = null;
    captions.keepAll();
    _pieces.clear();
    await _writer.close();
    _queue.clear();
    _due = null;
    _set(SessionState.stopped, null);
  }
}

/// Notifies when the level or the scene of a session changes.
class SessionMeter with Observable {}

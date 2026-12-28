import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'arabic.dart';
import 'assembler.dart';
import 'capture/capture.dart';
import 'dsp/analyzer.dart';
import 'engines/engine.dart';
import 'engines/model_router.dart';
import 'engines/passage.dart';
import 'engines/refiner.dart';
import 'engines/second_ear.dart';
import 'observable.dart';
import 'policy.dart';
import 'presenter.dart';
import 'quran.dart';
import 'recent_audio.dart';
import 'scribe.dart';
import 'spelling.dart';
import 'text_fix.dart';
import 'transcript.dart';
import 'types.dart';
import 'word_times.dart';

/// Live captions for one channel:
///
///   stream URL → capture (headless libmpv, own isolate) → jitter buffer
///   → analyser (speech / music / phone, voice activity) → engine
///   (Gemini Live or clips: the first ear) → assembler → UI;
///   the same sound, half a minute at a time with what is around it →
///   second ear ([SecondEar]) → who speaks, telephone, song or recitation,
///   the place of every word ([Scribe]) → in place of the first ear's
///   lines → transcript file.
///   When the second ear's requests of the day are used up, the first
///   ear's lines are checked instead ([PassageChecker], [Refiner]).
///
/// The channel you are listening to is released in step with the player:
/// both read the same download ([AudioRoute]), so the session knows which
/// moment of the broadcast is heard, and hands each block to the engine
/// up to [lookAhead] early: the text is written, and heard a second time,
/// before the listener hears it, and [view] lights it up with the voice.
/// Without a shared download (web, unusual streams) a real-time clock is
/// used. Channels you only read (the monitor) are released as fast as audio
/// arrives.
class CaptionSession with Observable {
  CaptionSession({
    required this.target,
    required CaptionEngine Function() engine,
    Refiner? Function(RefineResult onResult)? refiner,
    PassageChecker? Function(PassageAudio audio, PassageResult onResult)? passage,
    SecondEar? Function(CaptionSession session)? ear,
    this.checkWhenNotHeard = true,
    bool audible = false,
    this.lead = Duration.zero,
    this.router,
    CaptureFactory? capture,
    String? transcriptDir,
    DateTime Function()? clock,
  })  : _engineFactory = engine,
        _refinerFactory = refiner,
        _passageFactory = passage,
        _earFactory = ear,
        // ignore: prefer_initializing_formals
        _audible = audible,
        _capture = capture ?? captureAudio,
        _now = clock ?? DateTime.now {
    _writer = TranscriptWriter(transcriptDir, target.id, target.name);
    captions = CaptionAssembler(onLine: _writer.add, shape: _shape, clock: _now);
  }

  final CaptionTarget target;
  final CaptionEngine Function() _engineFactory;
  final Refiner? Function(RefineResult onResult)? _refinerFactory;

  final PassageChecker? Function(PassageAudio audio, PassageResult onResult)? _passageFactory;
  PassageChecker? _passage;

  final SecondEar? Function(CaptionSession session)? _earFactory;
  SecondEar? _ear;
  late final _scribe = Scribe(recent, spell: _spell, quran: () => target.afghan || target.langs.contains('ar') ? Quran.shared : null);

  /// The second ear listens to this channel now.
  bool get hearsTwice => _twice;

  /// Lines of a channel nobody is listening to are checked too.
  final bool checkWhenNotHeard;
  Refiner? _refiner;

  /// The audio of engine pieces not yet in a closed line, by piece id.
  final _pieces = <int, Int16List>{};

  /// The uncertain words of each piece.
  final _unsure = <int, Set<String>>{};
  int _pieceId = 0;
  final CaptureFactory _capture;
  final DateTime Function() _now;

  /// Audio is given to the engine this much ahead of the player, to make
  /// up for the engine's own delay (the capture decoder runs ahead of
  /// playback, so this audio exists already). Used until the engine has
  /// measured its delay.
  final Duration lead;

  /// Shares one download with the player.
  final AudioRouter? router;
  AudioRoute? _route;
  int _routing = 0;

  /// The stream time of the next sample the capture will give, and of the
  /// last one it gave before it was opened again.
  double? _next;
  bool _reopened = true;

  /// How far ahead of the ear the engine may work: all that the player
  /// holds ready.
  static const lookAhead = Duration(seconds: 40);

  final _presenter = CaptionPresenter();
  CaptionView _view = CaptionView.empty;

  /// What is on screen now: finished lines, and the words of the line that
  /// is being spoken.
  CaptionView get view => _view;

  /// The sample that is heard now; null when nobody listens or the place
  /// is not known.
  int? get heardSample {
    if (!_audible) return null;
    final h = _route?.heard;
    return h == null ? null : recent.sampleAt(h);
  }

  /// How long before it is heard the newest text was ready.
  Duration? get ahead {
    final at = heardSample, to = captions.openTo ?? captions.lines.lastOrNull?.to;
    if (at == null || to == null || to <= at) return at == null ? null : Duration.zero;
    return Duration(milliseconds: (to - at) * 1000 ~/ kSampleRate);
  }

  void _show() {
    final v = _presenter.show(captions.lines,
        open: captions.openText, openFrom: captions.openFrom, openTo: captions.openTo, openTimes: captions.openTimes, at: heardSample);
    if (v == _view) return;
    _view = v;
    notifySoon();
  }

  /// The last minutes of sound: evidence for alerts.
  final recent = RecentAudio();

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

  /// The scene of the last block given to the engine.
  AudioScene _fed = AudioScene.unknown;
  AudioScene get newestScene => _fed;

  /// The broadcast with its picture between two samples, when the relay
  /// still has it.
  Future<(Uint8List, String)?> picture(int from, int to) async {
    final a = recent.streamTime(from), b = recent.streamTime(to);
    if (a == null || b == null) return null;
    try {
      return await _route?.clip(a, b);
    } catch (e) {
      _log('clip: $e');
      return null;
    }
  }
  String engineLabel = '';
  int _urlIndex = 0;
  int _captureFailures = 0;
  bool _captureRunning = false;
  bool _engineFailed = false;

  /// Raw engine and capture messages, newest last (settings test screen).
  final debug = ListQueue<String>();

  // Jitter buffer.
  final _queue = ListQueue<(Int16List, double?)>();
  static const _maxQueue = 1200; // 2 minutes: the player was paused
  final _analyzer = AudioAnalyzer();
  DateTime? _due;
  int _samples = 0;
  bool _audible;
  bool _paused = false;
  int _ticks = 0;

  /// Blocks that came lately: many at once while sound that was there
  /// already is read.
  int _came = 0;
  bool _reading = false;
  bool _twice = false;

  bool get audible => _audible;

  /// The player of this channel is the one being heard.
  set audible(bool v) {
    if (v == _audible) return;
    _audible = v;
    _refiner?.watched = v;
    _passage?.watched = v;
    _ear?.watched = v;
    _due = _now();
    notifySoon();
  }

  /// Lines waiting for their checked text.
  int get checking => captions.checking;

  /// Lines replaced by the correction pass, and kept as they were.
  int get checked => _passage == null && _ear == null ? _refiner?.replaced ?? 0 : _checkedLines;
  int _checkedLines = 0;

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
    final passage = _passageFactory?.call(recent.slice, _onPassage);
    _passage = passage;
    passage
      ?..watched = _audible
      ..nextVerse = _nextVerse;
    final ear = _earFactory?.call(this);
    _ear = ear;
    ear
      ?..watched = _audible
      ..log = _log;
    captions
      ..refine = refiner != null || passage != null || ear != null
      ..byTime = _twice = ear != null && (_audible || checkWhenNotHeard) && ear.able
      ..clockAt = _clockAt
      ..onClosed = _onLineClosed;
    _engineSub = engine.events.listen(_onEngine);
    await engine.start();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) => _tick());
    _startCapture();
  }

  void _startCapture() {
    _captureSub?.cancel();
    _captureSub = null;
    _captureRunning = false;
    _reopened = true;
    final router = this.router;
    final to = url;
    if (router == null) {
      _captureSub = _capture(to).listen(_onCapture);
      return;
    }
    final n = ++_routing;
    unawaited(() async {
      AudioRoute? route;
      try {
        route = await router(to, from: _wanted);
      } catch (e) {
        _log('relay: $e');
      }
      if (n != _routing || _ticker == null) {
        route?.close();
        return;
      }
      _route?.close();
      _route = route;
      _next = null;
      _captureSub = _capture(route?.url ?? to).listen(_onCapture);
    }());
  }

  /// Where in the broadcast the capture should begin: after the last sound
  /// it gave, or with what is heard now.
  double? _wanted() {
    final heard = _audible ? _route?.heard : null;
    final next = _next;
    if (next == null) return heard;
    return heard != null && heard - next > 30 ? heard : next;
  }

  /// The stream time of a new block; null when it was given already.
  (double?, bool) _place(int samples) {
    final route = _route;
    if (_reopened) {
      _reopened = false;
      final origin = route?.origin;
      if (origin == null) {
        _next = null;
        return (null, true);
      }
      _skipTo = _next ?? (_audible ? route?.heard : null) ?? origin;
      _next = origin;
    }
    final at = _next;
    if (at == null) return (null, true);
    _next = at + samples / kSampleRate;
    return (at, _next! > _skipTo + 0.02);
  }

  double _skipTo = 0;

  void _onCapture(CaptureEvent e) {
    switch (e) {
      case CapturePcm(:final pcm):
        final (at, fresh) = _place(pcm.length);
        if (fresh) _queue.add((pcm, at));
        _came++;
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
        if (state == CaptureState.retrying || state == CaptureState.opening) _reopened = true;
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
      case InterimText(:final text, :final from, :final to):
        captions.setInterim(_spell(text, sure: false), from: from, to: to);
        _show();
      case FinalText(:final text, :final lang, :final latency, :final phone, :final audio, :final from, :final to, :final times, :final unsure):
        int? piece;
        // The text model needs no sound: an empty piece marks its lines.
        final sound = audio ?? (_refiner?.textOnly ?? false ? Int16List(0) : null);
        if (sound != null && (_refiner != null || _passage != null)) {
          piece = _pieceId++;
          if (_refiner != null) _pieces[piece] = sound;
          if (unsure.isNotEmpty) _unsure[piece] = unsure;
          if (_unsure.length > 40) _unsure.remove(_unsure.keys.first);
          // Pieces that never made it into a line (dropped as repeats).
          if (_pieces.length > 40) _pieces.remove(_pieces.keys.first);
        }
        final spelled = _spell(text);
        final added = captions.addFinal(spelled,
            lang: lang,
            latency: latency,
            phone: phone || (from == null || to == null ? _fed == AudioScene.phone : recent.mostly(AudioScene.phone, from, to)),
            segment: piece,
            from: from,
            to: to,
            times: times == null || to == null ? null : retime(text.split(' '), times, spelled.split(' '), end: to));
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
            if (!_engineFailed) _set(SessionState.reconnecting, message ?? '$engineLabel ته بیا نښلول کېږي…');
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

  /// The time of day at which [sample] is heard (or was on air, when nobody
  /// listens).
  DateTime _clockAt(int sample) {
    final now = heardSample ?? recent.end;
    return _now().add(Duration(milliseconds: (sample - now) * 1000 ~/ kSampleRate));
  }

  /// What the first ear wrote between two places.
  List<({String text, int from, int to})> firstEar(int from, int to) => [
        for (final l in captions.lines)
          if (l.kind == LineKind.speech && l.state != TextState.verified && l.from != null && l.to != null && l.to! > from && l.from! < to)
            (text: l.text, from: l.from!, to: l.to!),
      ];

  /// The second ear has heard a passage: its lines take the place of the
  /// first ear's.
  void onHeard(Hearing h) {
    final first = [
      for (final l in captions.lines)
        if (l.kind == LineKind.speech && l.from != null && l.to != null && l.to! > h.from && l.from! < h.to) l,
    ];
    final made = _scribe.write(h, first);
    captions.replace(h.from, h.to, made, sure: h.doubt ?? h.sure);
    for (final (a, b) in _scribe.joined) {
      captions.sameSpeaker(a, b);
    }
    for (final n in _scribe.callers) {
      captions.overPhone(n, h.from - 600 * kSampleRate);
    }
    if (_engine case final SkipsAhead e) e.skipTo(h.to);
    _checkedLines += made.length;
    _show();
    notifySoon();
  }

  /// The second ear will not hear this part: the lines there go the way
  /// they went without it.
  void onMissed(int from, int to) {
    final waiting = [
      for (final l in captions.lines)
        if (l.kind == LineKind.speech && l.state == TextState.checking && (l.from ?? 0) < to) l,
    ];
    waiting.forEach(_check);
    if (_passage == null && _refiner == null) captions.release(to);
  }

  void _onLineClosed(CaptionLine line) {
    if (hearsTwice) return; // the second ear answers for it
    _check(line);
  }

  /// The line's audio goes to the correction pass.
  void _check(CaptionLine line) {
    final refiner = _refiner;
    final passage = _passage;
    final from = line.from, to = line.to;
    final byPassage = passage != null && from != null && to != null && to > from && (_audible || checkWhenNotHeard);
    if (byPassage) {
      passage.add(PassageLine(id: line.id, text: line.text, from: from, to: to, manner: line.manner, phone: line.phone));
      // Line by line only for the ear, and only while requests are plenty.
      if (refiner == null || !_audible || refiner.router.usedToday(ModelUse.clip) > 120 || line.manner != Manner.talk) {
        line.segments.forEach(_pieces.remove);
        return;
      }
    }
    final parts = [for (final id in line.segments) _pieces.remove(id)];
    final unsure = {for (final id in line.segments) ...?_unsure.remove(id)};
    if (refiner == null || parts.any((p) => p == null) || (!_audible && !checkWhenNotHeard)) {
      if (!byPassage) captions.keep(line.id);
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
    refiner.add(RefineJob(lineId: line.id, pcm: pcm, liveText: line.text, before: before, phone: line.phone, unsure: unsure, queuedAt: _now()));
  }

  void _onChecked(int lineId, String? text, String? model) {
    if (_passage != null) {
      // Not the last word: the passage check follows.
      if (text != null && text.isNotEmpty) captions.improve(lineId, _spell(text), model: model);
    } else if (text == null) {
      captions.keep(lineId);
    } else {
      captions.revise(lineId, _spell(text), model: model);
    }
    _show();
    notifySoon();
  }

  void _onPassage(List<PassageLine> lines, List<CheckedLine>? checked, String? model) {
    if (checked == null) {
      for (final l in lines) {
        captions.keep(l.id);
      }
    } else {
      for (final l in lines) {
        _checkedLines++;
        captions.settle(
          l.id,
          [
            for (final c in checked)
              if (c.id == l.id) (text: _spell(c.text), manner: c.manner, speaker: c.speaker, who: c.who),
          ],
          model: model,
        );
      }
    }
    _show();
    notifySoon();
  }

  /// The words of the Quran a reciter comes to next.
  String? _nextVerse() {
    for (final l in captions.lines.reversed.where((l) => l.kind == LineKind.speech).take(8)) {
      final v = l.verse;
      if (v != null && l.manner == Manner.quran) return Quran.shared?.following(v);
    }
    return null;
  }

  /// Verses written as they stand in the Quran; songs told from talk.
  LineShape? _shape(CaptionLine line, List<CaptionLine> before, {required bool last}) {
    final spoken = [for (final l in before.reversed) if (l.kind == LineKind.speech) l];
    final after = spoken.firstOrNull?.verse;
    final around = after ?? [for (final l in spoken) ?l.verse].firstOrNull;
    final quran = target.afghan || target.langs.contains('ar') ? Quran.shared : null;
    final q = quran?.write(line.text, after: after, around: around);
    var text = q?.text ?? line.text;
    if (quran != null) text = Arabic.of(quran).write(text.split(' ')).join(' ');
    if (q != null) {
      final recited = q.share >= 0.7;
      return LineShape(text, recited ? (line.manner == Manner.talk && line.speaker != null ? Manner.talk : Manner.quran) : (line.manner == Manner.quran ? Manner.talk : line.manner),
          place: q.place, verse: q.end);
    }
    var manner = line.manner;
    final from = line.from, to = line.to;
    if (line.state != TextState.verified && manner == Manner.talk && from != null && to != null && recent.mostly(AudioScene.music, from, to)) {
      manner = Manner.nasheed;
    }
    // Scraps heard in a song or a recitation that nobody could check.
    if (last && line.state != TextState.verified && manner == Manner.nasheed && wordsOf(line.text).length <= 3) return null;
    return LineShape(text, manner);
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
      } else if (_route?.heard case final double heard) {
        // What the player holds ready is written before it is heard.
        final until = heard + lookAhead.inMilliseconds / 1000;
        while (_queue.isNotEmpty && (_queue.first.$2 ?? 0) <= until) {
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
    final quiet = recent.last;
    _passage?.tick(pause: quiet != null && !quiet.info.isVoiced && captions.open.isEmpty);
    if (_ticks % 10 == 0) {
      _reading = _came > 15;
      _came = 0;
      _twice = _ear != null && (_audible || checkWhenNotHeard) && _ear!.able;
      captions.byTime = _twice;
    }
    if (_audible || checkWhenNotHeard) _ear?.tick(heard: heardSample, more: _reading);
    if (captions.revision != rev) notifySoon(); // a pause closed the line
    _show();
    _hear();
    if (++_ticks % 4 == 0) meter.notifySoon(); // level meter at 5 Hz
  }

  void _release(CaptionEngine engine, DateTime now) {
    final (pcm, at) = _queue.removeFirst();
    final info = _analyzer.analyze(pcm);
    final heard = _audible ? _route?.heard : null;
    final block = AudioBlock(pcm: pcm, startSample: _samples, info: info)
      ..releasedAt = now
      ..streamTime = at
      ..ahead = heard == null || at == null ? null : at - heard;
    recent.add(block);
    _presenter.voice.add(block);
    _samples += pcm.length;
    if (info.scene != _fed) {
      _fed = info.scene;
      final rev = captions.revision;
      final from = block.startSample - AudioAnalyzer.lag;
      recent.relabel(_fed, from);
      captions.setScene(_fed, at: from < 0 ? 0 : from);
      if (captions.revision != rev) notifySoon(); // a music or phone marker
    }
    engine.add(block);
  }

  /// Pashto written right, from the word list on the device.
  String _spell(String text, {bool sure = true, String? tongue}) =>
      target.afghan ? PashtoSpeller.shared?.fix(text, soundAlike: sure, tongue: tongue) ?? text : text;

  /// Level and scene of what is heard now (or of the newest sound).
  void _hear() {
    final at = heardSample;
    final b = (at == null ? null : recent.at(at)) ?? recent.last;
    if (b == null) return;
    level = b.info.db;
    scene = b.scene;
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
    _routing++;
    _route?.close();
    _route = null;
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
    _passage?.stop();
    _passage = null;
    _ear?.stop();
    _ear = null;
    captions.keepAll();
    _view = CaptionView(lines: captions.lines.length);
    _pieces.clear();
    _unsure.clear();
    await _writer.close();
    _queue.clear();
    _due = null;
    _set(SessionState.stopped, null);
  }
}

/// Notifies when the level or the scene of a session changes.
class SessionMeter with Observable {}

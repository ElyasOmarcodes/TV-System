import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../net/live_socket.dart';
import '../types.dart';
import 'engine.dart';

/// Settings for [GeminiLiveEngine].
class GeminiLiveConfig {
  const GeminiLiveConfig({
    required this.apiKey,
    this.model = 'gemini-transcribe-live-1',
    this.languageCodes = const [],
    this.vocabulary = const [],
    this.rotateAfter = const Duration(minutes: 8, seconds: 30),
    this.maxSession = const Duration(minutes: 9, seconds: 40),
    this.manualTurns = true,
    this.minTurn = const Duration(seconds: 3),
    this.maxTurn = const Duration(seconds: 9),
    this.hardMaxTurn = const Duration(seconds: 14),
    this.cutPause = const Duration(milliseconds: 250),
    this.endPause = const Duration(milliseconds: 1000),
    this.keepAlive = const Duration(seconds: 15),
    this.transcribeMusic = false,
    this.host = 'generativelanguage.googleapis.com',
    this.endpoint,
  });

  final String apiKey;

  /// Another WebSocket address (tests, or a caption server later).
  final Uri? endpoint;

  /// Gemini's streaming speech-to-text model (Live API).
  final String model;

  /// BCP-47 codes; empty lets the model detect the language, which the app
  /// does for Pashto and Dari (it detected both correctly in every test).
  final List<String> languageCodes;

  /// Names and terms the model should prefer. Careful: past a small size
  /// (55 terms, 340 characters in a test) the server silently stops
  /// sending final text, so the app leaves this empty.
  final List<String> vocabulary;

  /// A Live session lasts at most 10 minutes. A new one is opened before
  /// that and the audio is switched over at a pause, so no word is cut.
  final Duration rotateAfter;
  final Duration maxSession;

  /// The app decides where a turn of speech ends (`activityStart` /
  /// `activityEnd`), instead of the server's own pause detection.
  ///
  /// Measured on Pashto radio: a fluent speaker hardly pauses, so with the
  /// server's detection 40 s of speech came back as one final text. With
  /// turns cut by the app at short pauses, every 3-9 s of speech comes back
  /// as its own final 0.3-0.5 s after the cut, and nothing is lost, because
  /// the audio is held while the server finishes a turn and sent after the
  /// next `activityStart`.
  final bool manualTurns;

  /// A turn is cut at a pause of [cutPause] once it is [minTurn] long, at
  /// any dip in the voice after [maxTurn], and in any case at [hardMaxTurn].
  final Duration minTurn;
  final Duration maxTurn;
  final Duration hardMaxTurn;
  final Duration cutPause;

  /// Silence this long ends the turn (the sentence is over).
  final Duration endPause;

  /// Between turns, one block of audio this often keeps the session open
  /// (the server closes one that gets nothing for about a minute).
  final Duration keepAlive;

  /// Open turns during music too (songs' words). Off: music is not sent.
  final bool transcribeMusic;
  final String host;

  Uri get uri => (endpoint ??
          Uri(
            scheme: 'wss',
            host: host,
            path: '/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent',
          ))
      .replace(queryParameters: {'key': apiKey});

  Map<String, Object?> get setup => {
        'setup': {
          'model': model.startsWith('models/') ? model : 'models/$model',
          'generationConfig': {
            'responseModalities': ['TEXT'],
          },
          'inputAudioTranscription': {
            if (languageCodes.isNotEmpty) 'languageCodes': languageCodes,
            if (vocabulary.isNotEmpty) 'customVocabulary': vocabulary.take(1000).toList(),
            // Each final is the new segment only (appended by the assembler).
            'mode': 'VERBATIM',
          },
          'realtimeInputConfig': {
            'automaticActivityDetection': manualTurns
                ? {'disabled': true}
                // The server's detection, tuned to end a turn at short pauses.
                : {'endOfSpeechSensitivity': 'END_SENSITIVITY_HIGH', 'silenceDurationMs': 300},
          },
        },
      };
}

/// Streaming captions with Gemini Transcribe Live over the Live API
/// (WebSocket `BidiGenerateContent`): audio goes up in 100 ms blocks of
/// 16 kHz PCM; the server sends interim text while someone speaks and
/// final text for each turn.
///
/// Built for 24/7 broadcast audio:
/// - turns cut by the app at short pauses ([GeminiLiveConfig.manualTurns]),
///   so continuous speech comes back in short finals within half a second;
/// - no turns during music unless asked, so songs cost nothing;
/// - make-before-break session rotation every ~8.5 min (sessions end at
///   10 min), switched between turns;
/// - automatic reconnects with back-off, keeping up to 15 s of audio
///   meanwhile (the unfinished turn included), so nothing said during a
///   reconnect is lost;
/// - errors a retry cannot fix (bad key, unknown model) stop it with a
///   clear message instead of retrying forever.
class GeminiLiveEngine implements CaptionEngine {
  GeminiLiveEngine(this.config,
      {LiveConnector? connect, DateTime Function()? clock, Future<http.Response> Function(Uri)? httpGet})
      : _connect = connect ?? connectLiveSocket,
        _now = clock ?? DateTime.now,
        _get = httpGet ?? http.get,
        _manual = config.manualTurns;

  final GeminiLiveConfig config;
  final LiveConnector _connect;
  final DateTime Function() _now;
  final Future<http.Response> Function(Uri) _get;
  bool _diagnosed = false;

  /// Turns are cut by the app; false once the server refused that.
  bool _manual;

  @override
  String get label => 'Gemini Live';

  final _events = StreamController<EngineEvent>.broadcast();

  @override
  Stream<EngineEvent> get events => _events.stream;

  _Link? _active;
  _Link? _next;
  final _backlog = ListQueue<AudioBlock>();
  static const _maxBacklog = 150; // 15 s
  final _preRoll = ListQueue<AudioBlock>();
  static const _preRollBlocks = 3; // the start of the first word
  bool _stopped = false;

  /// A retry cannot help (bad key, unknown model, malformed request).
  bool _failed = false;
  int _failures = 0;
  Timer? _retry;
  DateTime? _lastAudio;
  DateTime? _speechEndedAt;
  bool _wasVoiced = false;
  int _links = 0;

  /// Audio blocks sent (for tests and the usage counter).
  int sentBlocks = 0;

  /// Turns ended by the app.
  int turns = 0;

  @override
  Future<void> start() async {
    _stopped = false;
    _failed = false;
    // The link opens with the first audio: the server closes a session
    // that gets no audio for about a minute.
    _emit(const EngineStatus(EngineState.connecting));
  }

  @override
  void add(AudioBlock block) {
    if (_stopped || _failed) return;
    final at = block.releasedAt ?? _now();
    _lastAudio = at;
    if (_active == null && _retry == null) _active = _open();
    // Latency is measured from the end of speech (voice → pause) to the
    // final text, the usual measure for live captions.
    final voiced = block.info.isVoiced;
    if (_wasVoiced && !voiced) _speechEndedAt = at;
    _wasVoiced = voiced;
    final active = _active;
    if (active != null && active.ready) {
      final age = at.difference(active.openedAt);
      if (_next == null && age > config.rotateAfter - const Duration(seconds: 20)) {
        _next = _open(); // pre-connect so the switch is instant
      }
      final next = _next;
      // Switch where no word is cut: between turns (the held audio moves
      // to the new session), or with the server's turns at a pause.
      final atBreak = _manual ? active.turn != _Turn.open : !voiced;
      if (next != null && next.ready &&
          ((age > config.rotateAfter && atBreak) || age > config.maxSession || active.goingAway)) {
        _switchTo(next);
      }
    }
    final target = _active;
    if (target != null && target.ready) {
      _feed(target, block);
    } else {
      _backlog.add(block);
      while (_backlog.length > _maxBacklog) {
        _backlog.removeFirst();
      }
    }
  }

  /// Gives one block to a ready link, opening and cutting turns.
  void _feed(_Link link, AudioBlock b) {
    link.quiet = b.info.isVoiced ? 0 : link.quiet + 1;
    if (!_manual) {
      _send(link, b);
      return;
    }
    switch (link.turn) {
      case _Turn.idle:
        if (b.info.isVoiced && (config.transcribeMusic || b.info.scene != AudioScene.music)) {
          _startTurn(link);
          _sendInTurn(link, b);
        } else {
          _preRoll.add(b);
          while (_preRoll.length > _preRollBlocks) {
            _preRoll.removeFirst();
          }
          final last = link.lastSent;
          if (last == null || _now().difference(last) >= config.keepAlive) _send(link, b);
        }
      case _Turn.open:
        _sendInTurn(link, b);
        final age = kBlockDuration * link.turnAudio.length;
        final quiet = kBlockDuration * link.quiet;
        final music = !config.transcribeMusic && b.info.scene == AudioScene.music;
        if (music || quiet >= config.endPause ||
            (age >= config.minTurn && quiet >= config.cutPause) ||
            (age >= config.maxTurn && link.quiet > 0) ||
            age >= config.hardMaxTurn) {
          _endTurn(link);
        }
      case _Turn.closing:
        link.held.add(b);
        if (link.held.length > 50) _turnDone(link); // the timer is late: do not wait more
    }
  }

  void _startTurn(_Link link) {
    _sendJson(link, {'realtimeInput': {'activityStart': <String, Object?>{}}});
    link.turn = _Turn.open;
    link.turnAudio.clear();
    link.gotFinal = false;
    for (final p in _preRoll) {
      _sendInTurn(link, p);
    }
    _preRoll.clear();
  }

  void _sendInTurn(_Link link, AudioBlock b) {
    _send(link, b);
    link.turnAudio.add(b);
  }

  void _endTurn(_Link link) {
    _sendJson(link, {'realtimeInput': {'activityEnd': <String, Object?>{}}});
    link.turn = _Turn.closing;
    // The speech ended at the first quiet block of the pause.
    link.speechEndAt = _now().subtract(kBlockDuration * (link.quiet > 0 ? link.quiet - 1 : 0));
    turns++;
    link.turnTimer?.cancel();
    // The server answers in about half a second; without an answer (a turn
    // with nothing to say) carry on anyway.
    link.turnTimer = Timer(const Duration(milliseconds: 2500), () => _turnDone(link));
  }

  /// The server finished the turn: carry on with the audio held meanwhile.
  void _turnDone(_Link link) {
    if (link.turn != _Turn.closing) return;
    link.turnTimer?.cancel();
    link.turn = _Turn.idle;
    link.turnAudio.clear();
    final held = [...link.held];
    link.held.clear();
    final target = _active;
    if (target == null || !target.ready) {
      for (final b in held) {
        _backlog.add(b);
      }
      return;
    }
    for (final b in held) {
      _feed(target, b); // starts the next turn at the first voice
    }
  }

  void _send(_Link link, AudioBlock b) {
    final bytes = b.pcm.buffer.asUint8List(b.pcm.offsetInBytes, b.pcm.length * 2);
    _sendJson(link, {
      'realtimeInput': {
        'audio': {'data': base64Encode(bytes), 'mimeType': 'audio/pcm;rate=$kSampleRate'},
      },
    });
    sentBlocks++;
  }

  void _sendJson(_Link link, Map<String, Object?> message) {
    link.socket?.send(jsonEncode(message));
    link.lastSent = _now();
  }

  void _switchTo(_Link next) {
    final old = _active;
    _active = next;
    _next = null;
    if (old != null) {
      final held = [...old.held];
      old.held.clear();
      _drain(old);
      for (final b in held) {
        _feed(next, b);
      }
    }
    _emit(EngineDebug('session ${next.id} took over from ${old?.id}'));
  }

  /// Ends the audio on [link] and closes it once its last text arrived.
  void _drain(_Link link) {
    if (link.draining) return;
    link.draining = true;
    if (!_manual) {
      _sendJson(link, {'realtimeInput': {'audioStreamEnd': true}});
    } else if (link.turn == _Turn.open) {
      _sendJson(link, {'realtimeInput': {'activityEnd': <String, Object?>{}}});
    }
    Timer(const Duration(seconds: 5), () => link.close());
  }

  _Link _open() {
    final link = _Link(++_links, _now());
    () async {
      try {
        final socket = await _connect(config.uri);
        if (_stopped || link.closed) {
          await socket.close();
          return;
        }
        link.socket = socket;
        link.sub = socket.messages.listen(
          (m) => _onMessage(link, m),
          onDone: () => _onClosed(link, socket.closeCode, socket.closeReason),
          onError: (Object e) => _onClosed(link, null, '$e'),
        );
        final setup = _setupFor();
        _emit(EngineDebug('→ setup ${_redact(setup)}'));
        socket.send(setup);
        link.setupTimer = Timer(const Duration(seconds: 12), () {
          if (!link.ready) {
            _emit(const EngineDebug('no setupComplete in 12 s'));
            link.close();
          }
        });
      } catch (e) {
        _onClosed(link, null, '$e');
      }
    }();
    return link;
  }

  String _setupFor() {
    final setup = config.setup;
    if (_manual != config.manualTurns) {
      ((setup['setup'] as Map<String, Object?>)['realtimeInputConfig'] as Map<String, Object?>)
          ['automaticActivityDetection'] = {'endOfSpeechSensitivity': 'END_SENSITIVITY_HIGH', 'silenceDurationMs': 300};
    }
    return jsonEncode(setup);
  }

  void _onMessage(_Link link, String raw) {
    if (link.debugCount++ < 6) _emit(EngineDebug('← ${_short(raw)}'));
    Map<String, dynamic> j;
    try {
      j = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (j.containsKey('setupComplete')) {
      link.ready = true;
      link.lastSent = _now(); // the first keep-alive is due in 15 s
      link.setupTimer?.cancel();
      _failures = 0;
      if (link == _active) {
        _emit(const EngineStatus(EngineState.ready));
        while (_backlog.isNotEmpty) {
          _feed(link, _backlog.removeFirst());
        }
      }
      return;
    }
    final content = j['serverContent'];
    if (content is Map<String, dynamic>) {
      final fin = content['inputTranscription'];
      if (fin is Map<String, dynamic>) {
        final text = ((fin['text'] as String?) ?? '').trim();
        if (text.isNotEmpty) {
          if (link.turn == _Turn.closing) link.gotFinal = true;
          final ended = link.turn == _Turn.closing ? link.speechEndAt : _speechEndedAt;
          final lag = ended == null ? null : _now().difference(ended);
          _emit(FinalText(
            text,
            lang: fin['languageCode'] as String?,
            latency: lag != null && !lag.isNegative && lag < const Duration(seconds: 15) ? lag : null,
          ));
        }
      }
      final interim = content['interimInputTranscription'];
      if (interim is Map<String, dynamic> && !link.draining && fin == null) {
        _emit(InterimText(((interim['text'] as String?) ?? '').trim()));
      }
      if (content['generationComplete'] == true || content['turnComplete'] == true) _turnDone(link);
    }
    if (j['goAway'] != null) {
      link.goingAway = true;
      _emit(EngineDebug('goAway ${jsonEncode(j['goAway'])}'));
      if (link == _active && _next == null) _next = _open();
    }
    final error = j['error'];
    if (error is Map<String, dynamic>) {
      final msg = _redact('${error['message'] ?? error}');
      _emit(EngineStatus(
        isFatalGeminiError(error['code'] as int?, msg) ? EngineState.failed : EngineState.reconnecting,
        explainGeminiError(msg, httpStatus: error['code'] as int?),
      ));
    }
  }

  void _onClosed(_Link link, int? code, String? reason) {
    link.closed = true;
    link.setupTimer?.cancel();
    link.turnTimer?.cancel();
    link.sub?.cancel();
    reason = reason == null ? null : _redact(reason);
    _emit(EngineDebug('session ${link.id} closed: ${code ?? '-'} ${reason ?? ''}'));
    if (_stopped) return;
    if (link == _next) {
      _next = null; // the spare failed; the active one keeps going
      return;
    }
    if (link != _active) return; // a drained one

    // The turn the server did not answer is sent again on the next link.
    final lost = [
      if (link.turn != _Turn.idle && !link.gotFinal) ...link.turnAudio,
      ...link.held,
    ];
    link.turnAudio.clear();
    link.held.clear();
    _preRoll.clear(); // it may be old by the time a new session is up
    for (final b in lost.reversed) {
      _backlog.addFirst(b);
    }
    while (_backlog.length > _maxBacklog) {
      _backlog.removeFirst();
    }

    final why = (reason ?? '').trim();
    final lower = why.toLowerCase();
    if (_manual && code == 1007 && (lower.contains('activity') || lower.contains('realtime'))) {
      // This model does not take turns from the app: use the server's.
      _manual = false;
      _emit(const EngineDebug('turns from the app refused; using the server\'s pause detection'));
    } else if (code == 1007 || isFatalGeminiError(null, why)) {
      // A retry cannot fix a malformed request (1007) or a bad key or model.
      // Everything else is retried: 1008 "The operation was aborted." after
      // about a minute without audio, 1011 quota or time limit, lost network.
      _active = null;
      _failed = true;
      _emit(EngineStatus(EngineState.failed, explainGeminiError(why)));
      return;
    }
    // The spare is ready: switch to it at once.
    final next = _next;
    if (next != null && next.ready) {
      _active = next;
      _next = null;
      while (_backlog.isNotEmpty) {
        _feed(next, _backlog.removeFirst());
      }
      return;
    }
    _active = null;
    final delay = Duration(seconds: const [1, 2, 4, 8, 15, 30][_failures.clamp(0, 5)]);
    _failures++;
    // A refused handshake does not say why. Ask the REST API once: a bad
    // key or an unknown model must stop with a clear message.
    if (_failures == 2 && !link.ready && !_diagnosed) _diagnose();
    _emit(EngineStatus(
      EngineState.reconnecting,
      why.isEmpty ? null : explainGeminiError(why, httpStatus: code == 1011 ? 429 : null),
    ));
    _retry?.cancel();
    _retry = Timer(delay, () {
      _retry = null;
      if (_stopped || _failed || _active != null) return;
      // Reconnect while audio flows; otherwise the next audio block does.
      final last = _lastAudio;
      if (last != null && _now().difference(last) < const Duration(seconds: 5)) _active = _open();
    });
  }

  Future<void> _diagnose() async {
    _diagnosed = true;
    if (config.endpoint != null) return;
    try {
      final model = config.model.startsWith('models/') ? config.model : 'models/${config.model}';
      final res = await _get(Uri.https(config.host, '/v1beta/$model', {'key': config.apiKey}))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 || _stopped) return;
      var msg = res.body;
      try {
        msg = '${((jsonDecode(res.body) as Map<String, dynamic>)['error'] as Map<String, dynamic>)['message']}';
      } catch (_) {}
      if (isFatalGeminiError(res.statusCode, msg)) {
        _failed = true;
        _retry?.cancel();
        _emit(EngineStatus(EngineState.failed, explainGeminiError(_redact(msg), httpStatus: res.statusCode)));
      }
    } catch (_) {
      // Offline: keep retrying.
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _retry?.cancel();
    for (final l in [_active, _next]) {
      await l?.close();
    }
    _active = null;
    _next = null;
    _backlog.clear();
    _preRoll.clear();
    _emit(const EngineStatus(EngineState.stopped));
    await _events.close();
  }

  void _emit(EngineEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  String _redact(String s) => config.apiKey.isEmpty ? s : s.replaceAll(config.apiKey, '***');

  static String _short(String s) => s.length > 300 ? '${s.substring(0, 300)}…' : s;
}

enum _Turn {
  /// No turn: audio is not sent (but for a keep-alive block now and then).
  idle,

  /// Speech is going up.
  open,

  /// `activityEnd` sent; audio is held until the server finished the turn.
  closing,
}

class _Link {
  _Link(this.id, this.openedAt);

  final int id;
  final DateTime openedAt;
  LiveSocket? socket;
  StreamSubscription<String>? sub;
  Timer? setupTimer;
  bool ready = false;
  bool draining = false;
  bool goingAway = false;
  bool closed = false;
  int debugCount = 0;
  DateTime? lastSent;

  _Turn turn = _Turn.idle;

  /// The open turn's audio, sent again if the link drops before its text.
  final turnAudio = <AudioBlock>[];

  /// Audio that came while the server finished a turn.
  final held = <AudioBlock>[];

  /// Unvoiced blocks in a row.
  int quiet = 0;
  bool gotFinal = false;
  DateTime? speechEndAt;
  Timer? turnTimer;

  Future<void> close() async {
    closed = true;
    setupTimer?.cancel();
    turnTimer?.cancel();
    try {
      await socket?.close();
    } catch (_) {}
  }
}

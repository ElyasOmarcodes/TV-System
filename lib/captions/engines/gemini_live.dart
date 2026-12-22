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
    this.host = 'generativelanguage.googleapis.com',
    this.endpoint,
  });

  final String apiKey;

  /// Another WebSocket address (tests, or a caption server later).
  final Uri? endpoint;

  /// Gemini's streaming speech-to-text model (Live API).
  final String model;

  /// BCP-47 codes; empty lets the model detect the language (needed for
  /// Pashto, which is not in the model's published list).
  final List<String> languageCodes;

  /// Names and terms the model should prefer (up to 1,000).
  final List<String> vocabulary;

  /// A Live session lasts at most 10 minutes. A new one is opened before
  /// that and the audio is switched over at a pause, so no word is cut.
  final Duration rotateAfter;
  final Duration maxSession;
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
        },
      };
}

/// Streaming captions with Gemini Transcribe Live over the Live API
/// (WebSocket `BidiGenerateContent`): audio goes up in 100 ms blocks of
/// 16 kHz PCM; the server sends interim text while someone speaks and
/// final text at each pause.
///
/// Built for 24/7 broadcast audio:
/// - make-before-break session rotation every ~8.5 min (sessions end at
///   10 min), switched at a pause;
/// - automatic reconnects with back-off, keeping up to 15 s of audio
///   meanwhile so nothing said during a reconnect is lost;
/// - errors a retry cannot fix (bad key, unknown model) stop it with a
///   clear message instead of retrying forever.
class GeminiLiveEngine implements CaptionEngine {
  GeminiLiveEngine(this.config,
      {LiveConnector? connect, DateTime Function()? clock, Future<http.Response> Function(Uri)? httpGet})
      : _connect = connect ?? connectLiveSocket,
        _now = clock ?? DateTime.now,
        _get = httpGet ?? http.get;

  final GeminiLiveConfig config;
  final LiveConnector _connect;
  final DateTime Function() _now;
  final Future<http.Response> Function(Uri) _get;
  bool _diagnosed = false;

  @override
  String get label => 'Gemini Live';

  final _events = StreamController<EngineEvent>.broadcast();

  @override
  Stream<EngineEvent> get events => _events.stream;

  _Link? _active;
  _Link? _next;
  final _backlog = ListQueue<AudioBlock>();
  static const _maxBacklog = 150; // 15 s
  bool _stopped = false;
  int _failures = 0;
  Timer? _retry;
  DateTime? _speechEndedAt;
  bool _wasVoiced = false;
  int _links = 0;

  /// Audio blocks sent (for tests and the usage counter).
  int sentBlocks = 0;

  @override
  Future<void> start() async {
    _stopped = false;
    _emit(const EngineStatus(EngineState.connecting));
    _active = _open();
  }

  @override
  void add(AudioBlock block) {
    if (_stopped) return;
    final at = block.releasedAt ?? _now();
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
      final quiet = !block.info.isVoiced;
      if (next != null && next.ready &&
          ((age > config.rotateAfter && quiet) || age > config.maxSession || active.goingAway)) {
        _switchTo(next);
      }
    }
    final target = _active;
    if (target != null && target.ready) {
      _send(target, block);
    } else {
      _backlog.add(block);
      while (_backlog.length > _maxBacklog) {
        _backlog.removeFirst();
      }
    }
  }

  void _send(_Link link, AudioBlock b) {
    final bytes = b.pcm.buffer.asUint8List(b.pcm.offsetInBytes, b.pcm.length * 2);
    link.socket?.send(jsonEncode({
      'realtimeInput': {
        'audio': {'data': base64Encode(bytes), 'mimeType': 'audio/pcm;rate=$kSampleRate'},
      },
    }));
    sentBlocks++;
  }

  void _switchTo(_Link next) {
    final old = _active;
    _active = next;
    _next = null;
    if (old != null) _drain(old);
    _emit(EngineDebug('session ${next.id} took over from ${old?.id}'));
  }

  /// Ends the audio on [link] and closes it once its last text arrived.
  void _drain(_Link link) {
    if (link.draining) return;
    link.draining = true;
    link.socket?.send(jsonEncode({'realtimeInput': {'audioStreamEnd': true}}));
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
        final setup = jsonEncode(config.setup);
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
      link.setupTimer?.cancel();
      _failures = 0;
      if (link == _active) {
        _emit(const EngineStatus(EngineState.ready));
        while (_backlog.isNotEmpty) {
          _send(link, _backlog.removeFirst());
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
          final ended = _speechEndedAt;
          final lag = ended == null ? null : _now().difference(ended);
          _emit(FinalText(
            text,
            lang: fin['languageCode'] as String?,
            latency: lag != null && lag < const Duration(seconds: 15) ? lag : null,
          ));
        }
      }
      final interim = content['interimInputTranscription'];
      if (interim is Map<String, dynamic> && !link.draining && fin == null) {
        _emit(InterimText(((interim['text'] as String?) ?? '').trim()));
      }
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
    link.sub?.cancel();
    reason = reason == null ? null : _redact(reason);
    _emit(EngineDebug('session ${link.id} closed: ${code ?? '-'} ${reason ?? ''}'));
    if (_stopped) return;
    if (link == _next) {
      _next = null; // the spare failed; the active one keeps going
      return;
    }
    if (link != _active) return; // a drained one

    final why = (reason ?? '').trim();
    final fatal = (code == 1007 || code == 1008) && why.isNotEmpty ||
        isFatalGeminiError(null, why);
    if (fatal && !why.toLowerCase().contains('inactivity')) {
      _active = null;
      _emit(EngineStatus(EngineState.failed, explainGeminiError(why)));
      return;
    }
    // The spare is ready: switch to it at once.
    final next = _next;
    if (next != null && next.ready) {
      _active = next;
      _next = null;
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
      if (!_stopped && _active == null) _active = _open();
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
        _stopped = true;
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
    _emit(const EngineStatus(EngineState.stopped));
    await _events.close();
  }

  void _emit(EngineEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  String _redact(String s) => config.apiKey.isEmpty ? s : s.replaceAll(config.apiKey, '***');

  static String _short(String s) => s.length > 300 ? '${s.substring(0, 300)}…' : s;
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

  Future<void> close() async {
    closed = true;
    setupTimer?.cancel();
    try {
      await socket?.close();
    } catch (_) {}
  }
}

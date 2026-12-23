import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../net/live_socket.dart';
import '../text_fix.dart';
import '../types.dart';
import 'engine.dart';
import 'model_router.dart';

/// Settings for [GeminiLiveEngine].
class GeminiLiveConfig {
  const GeminiLiveConfig({
    required this.apiKey,
    this.model = 'gemini-transcribe-live-1',
    this.router,
    this.languageCodes = const [],
    this.vocabulary = const [],
    this.afghan = false,
    this.rotateAfter = const Duration(minutes: 8, seconds: 30),
    this.maxSession = const Duration(minutes: 9, seconds: 40),
    this.manualTurns = true,
    this.minTurn = const Duration(seconds: 3),
    this.maxTurn = const Duration(seconds: 9),
    this.hardMaxTurn = const Duration(seconds: 14),
    this.cutPause = const Duration(milliseconds: 250),
    this.endPause = const Duration(milliseconds: 1000),
    this.keepAlive = const Duration(seconds: 15),
    this.finalWait = const Duration(milliseconds: 2200),
    this.maxSpeed = 3.5,
    this.stallAfter = const Duration(seconds: 20),
    this.transcribeMusic = true,
    this.latinOk = true,
    this.refined = false,
    this.host = 'generativelanguage.googleapis.com',
    this.endpoint,
  });

  /// Latin words are normal speech here (the channel has English). When
  /// false, a text of mostly Latin words is taken as invented.
  /// Every line is checked from its audio afterwards, so a late final
  /// of a turn already given needs nothing added.
  final bool refined;

  final bool latinOk;

  final String apiKey;

  /// Another WebSocket address (tests, or a caption server later).
  final Uri? endpoint;

  /// The streaming speech-to-text model, when there is no [router].
  final String model;

  /// Picks the best Live model that is not resting (shared by channels).
  final ModelRouter? router;

  /// BCP-47 codes of the languages spoken. For Afghan channels the app
  /// gives Pashto and Dari ("ps-AF", "fa-AF"): measured in December 2026,
  /// without them Google's model took Pashto for Urdu or Hindi and sent
  /// no final text, or a few words of it; with them every turn came back
  /// whole. Adding English made it send nothing at all.
  final List<String> languageCodes;

  /// Names and terms the model should prefer. Careful: past a small size
  /// (55 terms, 340 characters in a test) the server silently stops
  /// sending final text, so the app leaves this empty.
  final List<String> vocabulary;

  /// Pashto/Dari channel: Urdu letters and foreign scripts are fixed.
  final bool afghan;

  /// A Live session lasts at most 10 minutes. A new one is opened before
  /// that and the audio is switched over at a pause, so no word is cut.
  final Duration rotateAfter;
  final Duration maxSession;

  /// The app decides where a turn of speech ends (`activityStart` /
  /// `activityEnd`), instead of the server's own pause detection: a fluent
  /// speaker hardly pauses, and with the server's detection 40 s of speech
  /// came back as one text. Audio that comes while the server finishes a
  /// turn is held and sent after the next `activityStart`.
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

  /// How long to wait for a turn's final text. Without one, the last
  /// interim text of the turn is kept as its text: words the viewer saw
  /// are never dropped.
  final Duration finalWait;

  /// Waiting audio goes up at most this many times faster than speech.
  /// Measured in December 2026: up to 4 times real time the text of a
  /// turn came 0.3 s after its end; everything at once took 1.6 s.
  final double maxSpeed;

  /// This much speech sent without any text back: the model is stuck, so
  /// the session moves to the next model.
  final Duration stallAfter;

  /// Open turns during music too. Off: only clear music (nothing that
  /// sounds like a voice over it) is skipped.
  final bool transcribeMusic;
  final String host;

  Uri get uri => (endpoint ??
          Uri(
            scheme: 'wss',
            host: host,
            path: '/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent',
          ))
      .replace(queryParameters: {'key': apiKey});

  Map<String, Object?> setupFor(String model, {bool manual = true}) => {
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
            'automaticActivityDetection': manual
                ? {'disabled': true}
                // The server's detection, tuned to end a turn at short pauses.
                : {'endOfSpeechSensitivity': 'END_SENSITIVITY_HIGH', 'silenceDurationMs': 300},
          },
        },
      };

  Map<String, Object?> get setup => setupFor(model, manual: manualTurns);
}

/// Streaming captions with Gemini's transcribe-live model over the Live API
/// (WebSocket `BidiGenerateContent`): audio goes up in 100 ms blocks of
/// 16 kHz PCM; the server sends interim text while someone speaks and
/// final text for each turn.
///
/// Built for 24/7 broadcast audio:
/// - turns cut by the app at short pauses ([GeminiLiveConfig.manualTurns]),
///   so continuous speech comes back in short finals within a second;
/// - a turn without a final keeps its last interim text, so no shown word
///   is lost, and every final carries its audio for the correction pass;
/// - make-before-break session rotation every ~8.5 min (sessions end at
///   10 min), switched between turns;
/// - automatic reconnects with back-off, keeping two minutes of audio
///   meanwhile (the unfinished turn included), so nothing said during a
///   reconnect is lost; what the second ear has written by then is left
///   out ([skipTo]), so the text never runs after the sound; a busy or
///   stuck model hands over to the next one;
/// - errors a retry cannot fix (bad key, unknown model) stop it with a
///   clear message instead of retrying forever.
class GeminiLiveEngine implements CaptionEngine, SkipsAhead {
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

  /// The model of the session in use.
  String get model => _active?.model ?? config.model;

  final _events = StreamController<EngineEvent>.broadcast();

  @override
  Stream<EngineEvent> get events => _events.stream;

  _Link? _active;
  _Link? _next;
  final _backlog = ListQueue<AudioBlock>();

  /// More than this waits only when Gemini cannot be reached for a while.
  /// The oldest part then goes to the check as whole clips: nothing that
  /// was said is thrown away.
  static const _maxBacklog = 1200; // 2 min
  static const _clipBlocks = 120;

  /// Sent audio whose words are not in the interim text yet (measured).
  static const _textTrail = kSampleRate * 6 ~/ 10;
  double _credit = 0;
  DateTime? _creditAt;
  Timer? _pumping;
  final List<int> _firstTextMs = [];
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

  /// The last text given out (a new turn's text may start with its end).
  String _lastText = '';

  /// Audio blocks sent (for tests and the usage counter).
  int sentBlocks = 0;

  /// Turns ended by the app.
  int turns = 0;

  /// Turns whose interim text was kept because no final came.
  int keptInterims = 0;

  /// Turns (or waiting audio) with speech and no text: given to the check.
  int unheard = 0;

  /// From the first word of a turn to its first text, median of the last
  /// turns: how far ahead of the player this engine wants its audio.
  @override
  Duration? get textDelay {
    if (_firstTextMs.length < 3) return null;
    final s = [..._firstTextMs]..sort();
    return Duration(milliseconds: s[s.length ~/ 2]);
  }

  /// Texts dropped as invented (code, markup, another script).
  int junkTexts = 0;
  final List<DateTime> _junkAt = [];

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
    _backlog.add(block);
    _pump();
    if (_backlog.length > _maxBacklog) _overflow();
  }

  /// Feeds waiting audio to the session in use, no faster than the server
  /// takes it. While a turn is being finished the audio waits.
  void _pump() {
    final now = _now();
    final at = _creditAt;
    const burst = 12.0;
    _credit = at == null ? burst : (_credit + now.difference(at).inMicroseconds / 1e5 * config.maxSpeed).clamp(0, burst);
    _creditAt = now;
    while (_backlog.isNotEmpty && _credit >= 1) {
      final link = _active;
      if (link == null || !link.ready || link.closed || link.turn == _Turn.closing) return;
      _credit -= 1;
      _feed(link, _backlog.removeFirst());
    }
    if (_backlog.isNotEmpty && _pumping == null && !_stopped) {
      _pumping = Timer(const Duration(milliseconds: 60), () {
        _pumping = null;
        if (!_stopped) _pump();
      });
    }
  }

  @override
  void skipTo(int sample) {
    var n = 0;
    while (_backlog.length > 10 && _backlog.first.endSample <= sample) {
      _backlog.removeFirst();
      n++;
    }
    if (n == 0) return;
    _emit(EngineDebug('left out ${n / 10} s that are written already'));
    // The words before the gap are a turn of their own.
    final link = _active;
    if (link != null && link.ready && _manual && link.turn == _Turn.open) _endTurn(link);
    _preRoll.clear();
  }

  /// The oldest waiting audio goes to the check as one clip.
  void _overflow() {
    final clip = [for (var i = 0; i < _clipBlocks; i++) _backlog.removeFirst()];
    _emit(const EngineDebug('too much audio waiting: the oldest goes to the check'));
    _giveUnheard(clip);
  }

  /// Speech that got no text: the check writes it from its audio.
  bool _giveUnheard(List<AudioBlock> blocks) {
    final voiced = blocks.where((b) => b.info.isVoiced && b.info.scene != AudioScene.music).length;
    if (voiced < 8) return false;
    unheard++;
    _emit(FinalText(unheardMark, audio: _pcmOf(blocks), from: blocks.first.startSample, to: blocks.last.endSample));
    return true;
  }

  /// Clear music only: no voice-like swings in the sound at all.
  bool _skip(BlockInfo i) => !config.transcribeMusic && i.scene == AudioScene.music && i.speechScore < 0.12;

  /// Gives one block to a ready link, opening and cutting turns.
  void _feed(_Link link, AudioBlock b) {
    link.quiet = b.info.isVoiced ? 0 : link.quiet + 1;
    if (!_manual) {
      _send(link, b);
      _watch(link, b);
      return;
    }
    switch (link.turn) {
      case _Turn.idle:
        if (b.info.isVoiced && !_skip(b.info)) {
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
        if (_skip(b.info) || quiet >= config.endPause ||
            (age >= config.minTurn && quiet >= config.cutPause) ||
            (age >= config.maxTurn && link.quiet > 0) ||
            age >= config.hardMaxTurn) {
          _endTurn(link);
        }
      case _Turn.closing:
        _backlog.addFirst(b); // waits (see _pump)
    }
  }

  /// Counts speech sent with no text back; a model that stays silent on
  /// [GeminiLiveConfig.stallAfter] of speech is given up for a while.
  void _watch(_Link link, AudioBlock b) {
    // Songs can go a long time without words; only speech counts.
    if (!b.info.isVoiced || b.info.scene == AudioScene.music) return;
    link.voicedSinceText++;
    if (kBlockDuration * link.voicedSinceText < config.stallAfter) return;
    link.voicedSinceText = 0;
    final router = config.router;
    _emit(EngineDebug('no text for ${config.stallAfter.inSeconds} s of speech on ${link.model}'));
    if (router == null || router.models(ModelUse.live).length < 2) return;
    router.failed(link.model, const ModelFailure(RestReason.overloaded, retryAfter: Duration(minutes: 5)));
    _replace(link);
  }

  /// Invented text from [link]. Twice in a minute: the session is
  /// confused, so a fresh one takes over and hears the turn again (true).
  bool _junk(_Link link, String text) {
    junkTexts++;
    _emit(EngineDebug('dropped text that is not speech: ${_short(text)}'));
    final now = _now();
    _junkAt
      ..add(now)
      ..removeWhere((t) => now.difference(t) > const Duration(seconds: 60));
    if (_junkAt.length < 2 || link != _active) return false;
    _junkAt.clear();
    _emit(EngineDebug('session ${link.id} keeps inventing text: a new session takes over'));
    _replace(link);
    return true;
  }

  /// Opens a session on the next model and moves the audio over.
  void _replace(_Link link) {
    if (link != _active) return;
    final lost = [
      if (link.turn != _Turn.idle && !link.gotFinal) ...link.turnAudio,
    ];
    link.replacing = true;
    _commitInterim(link);
    link.turnAudio.clear();
    link.turn = _Turn.idle;
    link.replaced = true;
    unawaited(link.close());
    for (final b in lost.reversed) {
      _backlog.addFirst(b);
    }
    _active = _open();
  }

  void _startTurn(_Link link) {
    _sendJson(link, {'realtimeInput': {'activityStart': <String, Object?>{}}});
    link.turn = _Turn.open;
    link.turnAudio.clear();
    link.turnInterim = '';
    link.gotFinal = false;
    link.startedAt = _now();
    for (final p in _preRoll) {
      _sendInTurn(link, p);
    }
    _preRoll.clear();
  }

  void _sendInTurn(_Link link, AudioBlock b) {
    _send(link, b);
    link.turnAudio.add(b);
    _watch(link, b);
  }

  void _endTurn(_Link link) {
    _sendJson(link, {'realtimeInput': {'activityEnd': <String, Object?>{}}});
    link.turn = _Turn.closing;
    // The speech ended at the first quiet block of the pause.
    link.speechEndAt = _now().subtract(kBlockDuration * (link.quiet > 0 ? link.quiet - 1 : 0));
    turns++;
    link.turnTimer?.cancel();
    // The server answers in about half a second; without an answer the
    // turn keeps its interim text.
    link.turnTimer = Timer(config.finalWait, () => _turnDone(link));
  }

  /// The server finished the turn: carry on with the audio held meanwhile.
  void _turnDone(_Link link) {
    if (link.turn != _Turn.closing) return;
    link.turnTimer?.cancel();
    _commitInterim(link);
    if (!link.gotFinal && _giveUnheard(link.turnAudio)) {
      // Its text may still come late: the check has the turn already.
      link.committed = '';
      link.committedAt = _now();
    }
    link.turn = _Turn.idle;
    link.turnAudio.clear();
    _pump(); // the next turn starts at the first voice
  }

  /// A turn ends without its final text: what the viewer read is kept.
  void _commitInterim(_Link link) {
    final text = link.turnInterim.trim();
    if (link.gotFinal || text.isEmpty) return;
    link.gotFinal = true;
    keptInterims++;
    link.committed = text;
    link.committedAt = _now();
    _emit(EngineDebug('turn kept its interim text (no final in ${config.finalWait.inMilliseconds} ms)'));
    _giveFinal(link, text, null);
  }

  void _giveFinal(_Link link, String text, String? lang) {
    // Only a final that answers the turn being closed is surely the text of
    // that turn's audio; a late one gets none (it is not corrected).
    final own = link.turn == _Turn.closing || (link.turn == _Turn.open && link.replacing);
    final ended = link.turn == _Turn.closing ? link.speechEndAt : _speechEndedAt;
    final lag = ended == null ? null : _now().difference(ended);
    if (text != unheardMark) _lastText = text;
    _emit(FinalText(
      text,
      lang: lang,
      latency: lag != null && !lag.isNegative && lag < const Duration(seconds: 15) ? lag : null,
      audio: !own || link.turnAudio.isEmpty ? null : _pcmOf(link.turnAudio),
      from: link.turnAudio.isEmpty ? null : link.turnAudio.first.startSample,
      to: link.turnAudio.isEmpty ? null : link.turnAudio.last.endSample,
      model: link.model,
    ));
  }

  static Int16List _pcmOf(List<AudioBlock> blocks) {
    final n = blocks.fold<int>(0, (s, b) => s + b.pcm.length);
    final out = Int16List(n);
    var o = 0;
    for (final b in blocks) {
      out.setRange(o, o + b.pcm.length, b.pcm);
      o += b.pcm.length;
    }
    return out;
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
    if (old != null) _drain(old);
    _pump();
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
    Timer(const Duration(seconds: 5), () {
      _commitInterim(link);
      link.close();
    });
  }

  _Link _open() {
    final model = config.router?.pick(ModelUse.live)?.name ?? config.model;
    final link = _Link(++_links, _now(), model);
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
        final setup = jsonEncode(config.setupFor(model, manual: _manual));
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
      link.lastSent = _now(); // the first keep-alive is due in 15 s
      link.setupTimer?.cancel();
      _failures = 0;
      if (link == _active) {
        _emit(const EngineStatus(EngineState.ready));
        _pump();
      }
      return;
    }
    final content = j['serverContent'];
    if (content is Map<String, dynamic>) {
      final fin = content['inputTranscription'];
      if (fin is Map<String, dynamic>) {
        var text = _clean((fin['text'] as String?) ?? '');
        if (text.isNotEmpty && (looksLikeJunk(text, latinOk: config.latinOk) || looksLooped(text) && !link.sung)) {
          // Invented text: never shown. The turn's audio is still captioned
          // (by a fresh session, or by the correction pass from its audio).
          if (_junk(link, text)) return;
          text = link.turn == _Turn.closing ? unheardMark : '';
        }
        if (text.isNotEmpty) {
          link.voicedSinceText = 0;
          final late = link.turn != _Turn.closing && link.committedAt != null &&
              _now().difference(link.committedAt!) < const Duration(seconds: 10);
          // The final of a turn whose interim was already kept (with the
          // turn's audio): it repeats those words, and may add the last ones.
          final rest = late && text != unheardMark ? afterRepeatedLead(link.committed, text) : null;
          if (rest != null) link.committedAt = null; // that turn is answered now
          if (rest != null && (rest.isEmpty || config.refined)) {
            // The check writes the whole turn from its audio: nothing to add.
            _emit(const EngineDebug('late final dropped: its interim was kept'));
          } else {
            if (rest != null) {
              _emit(const EngineDebug('late final: only the words its interim missed'));
              text = rest;
            }
            if (link.turn == _Turn.closing) link.gotFinal = true;
            if (text != unheardMark) text = stripRepeatedStart(_lastText, text, minWords: 3);
            if (text.isNotEmpty) _giveFinal(link, text, fin['languageCode'] as String?);
          }
        }
      }
      final interim = content['interimInputTranscription'];
      if (interim is Map<String, dynamic> && !link.draining && fin == null) {
        var text = _clean((interim['text'] as String?) ?? '');
        // Invented text is not shown, not even for a moment.
        if (!looksLikeJunk(text, latinOk: config.latinOk) && (link.sung || !looksLooped(text))) {
          if (text.isNotEmpty) link.voicedSinceText = 0;
          // A new turn's text can start with the words of the turn before.
          text = stripRepeatedStart(_lastText, text);
          if (link.turn != _Turn.idle && text.isNotEmpty) {
            final began = link.startedAt;
            if (link.turnInterim.isEmpty && began != null && link.turn == _Turn.open) {
              _firstTextMs.add(_now().difference(began).inMilliseconds);
              if (_firstTextMs.length > 9) _firstTextMs.removeAt(0);
            }
            link.turnInterim = text;
          }
          final a = link.turn == _Turn.idle ? const <AudioBlock>[] : link.turnAudio;
          // The last words sent are not in the text yet.
          _emit(a.isEmpty
              ? InterimText(text)
              : InterimText(text,
                  from: a.first.startSample,
                  to: math.max(a.first.startSample + kBlockSamples, a.last.endSample - _textTrail)));
        }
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

  String _clean(String s) {
    final t = s.trim();
    return config.afghan ? fixAfghanScript(t) : t;
  }

  void _onClosed(_Link link, int? code, String? reason) {
    link.closed = true;
    link.setupTimer?.cancel();
    link.turnTimer?.cancel();
    link.sub?.cancel();
    reason = reason == null ? null : _redact(reason);
    _emit(EngineDebug('session ${link.id} (${link.model}) closed: ${code ?? '-'} ${reason ?? ''}'));
    if (_stopped || link.replaced) return;
    final why = (reason ?? '').trim();
    final lower = why.toLowerCase();
    final busy = lower.contains('high demand') || lower.contains('overloaded') || lower.contains('unavailable');
    final router = config.router;
    if (busy && router != null) router.failed(link.model, const ModelFailure(RestReason.overloaded));
    if (link == _next) {
      _next = null; // the spare failed; the active one keeps going
      return;
    }
    if (link != _active) {
      _commitInterim(link);
      return; // a drained one
    }

    // The turn the server did not answer is sent again on the next link
    // (its interim text is kept in case the next link fails too).
    final resend = link.turn != _Turn.idle && !link.gotFinal;
    final lost = [if (resend) ...link.turnAudio];
    link.turnAudio.clear();
    _preRoll.clear(); // it may be old by the time a new session is up
    for (final b in lost.reversed) {
      _backlog.addFirst(b);
    }
    if (_manual && code == 1007 && (lower.contains('activity') || lower.contains('realtime'))) {
      // This model does not take turns from the app: use the server's.
      _manual = false;
      _emit(const EngineDebug('turns from the app refused; using the server\'s pause detection'));
    } else if (code == 1007 || isFatalGeminiError(null, why)) {
      // A retry cannot fix a malformed request (1007) or a bad key or model.
      // Everything else is retried: 1008 "The operation was aborted." after
      // about a minute without audio, 1011 quota, time limit or a busy
      // model, lost network.
      _commitInterim(link);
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
      _pump();
      return;
    }
    _active = null;
    // A busy model: the next one is tried at once.
    final delay = busy ? const Duration(milliseconds: 300) : Duration(seconds: const [1, 2, 4, 8, 15, 30][_failures.clamp(0, 5)]);
    _failures++;
    // A refused handshake does not say why. Ask the REST API once: a bad
    // key or an unknown model must stop with a clear message.
    if (_failures == 2 && !link.ready && !_diagnosed) _diagnose(link.model);
    _emit(EngineStatus(
      EngineState.reconnecting,
      why.isEmpty ? null : explainGeminiError(why, httpStatus: code == 1011 && !busy ? 429 : null),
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

  Future<void> _diagnose(String model) async {
    _diagnosed = true;
    if (config.endpoint != null) return;
    try {
      final name = model.startsWith('models/') ? model : 'models/$model';
      final res = await _get(Uri.https(config.host, '/v1beta/$name', {'key': config.apiKey}))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 || _stopped) return;
      var msg = res.body;
      try {
        msg = '${((jsonDecode(res.body) as Map<String, dynamic>)['error'] as Map<String, dynamic>)['message']}';
      } catch (_) {}
      final router = config.router;
      if (res.statusCode == 404 && router != null && router.models(ModelUse.live).length > 1) {
        // Only this model is gone: the next one is used.
        router.failed(model, const ModelFailure(RestReason.removed));
        return;
      }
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
    _pumping?.cancel();
    for (final l in [_active, _next]) {
      if (l != null) _commitInterim(l);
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
  _Link(this.id, this.openedAt, this.model);

  final int id;
  final DateTime openedAt;
  final String model;
  LiveSocket? socket;
  StreamSubscription<String>? sub;
  Timer? setupTimer;
  bool ready = false;
  bool draining = false;
  bool goingAway = false;
  bool closed = false;

  /// Closed by the app to move to another model.
  bool replaced = false;
  bool replacing = false;
  int debugCount = 0;
  DateTime? lastSent;

  _Turn turn = _Turn.idle;

  /// The open turn's audio: sent again if the link drops before its text,
  /// and given with the final to the correction pass.
  final turnAudio = <AudioBlock>[];

  /// The turn is a song: its refrain may come again and again.
  bool get sung =>
      turnAudio.where((b) => b.info.scene == AudioScene.music || b.info.scene != AudioScene.phone && b.info.musicScore >= 0.5).length * 2 > turnAudio.length;

  /// The latest interim text of the turn.
  String turnInterim = '';

  /// When the open turn began.
  DateTime? startedAt;

  /// Unvoiced blocks in a row.
  int quiet = 0;
  bool gotFinal = false;
  DateTime? speechEndAt;
  Timer? turnTimer;

  /// The last interim kept as a turn's text, and when (its final may
  /// still arrive late).
  String committed = '';
  DateTime? committedAt;

  /// Voiced blocks sent since the server last sent any text.
  int voicedSinceText = 0;

  Future<void> close() async {
    closed = true;
    setupTimer?.cancel();
    turnTimer?.cancel();
    try {
      await socket?.close();
    } catch (_) {}
  }
}

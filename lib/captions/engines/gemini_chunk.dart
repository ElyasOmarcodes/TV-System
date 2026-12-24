import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../dsp/segmenter.dart';
import '../text_fix.dart';
import '../types.dart';
import 'engine.dart';
import 'gemini_request.dart';
import 'model_router.dart';

export 'gemini_request.dart' show cleanModelText;

/// Settings for [GeminiChunkEngine].
class GeminiChunkConfig {
  const GeminiChunkConfig({
    required this.apiKey,
    this.router,
    this.model = 'gemini-3-flash-preview',
    this.channelName = '',
    this.languages = const [],
    this.afghan = false,
    this.latinOk = true,
    this.transcribeMusic = true,
    this.host = 'generativelanguage.googleapis.com',
  });

  final String apiKey;

  /// Picks the best model that is not resting, shared by every channel.
  final ModelRouter? router;

  /// The model when there is no [router].
  final String model;
  final String channelName;

  /// Language names for the prompt, e.g. ['Pashto', 'Dari'].
  final List<String> languages;

  /// Pashto/Dari channel: Urdu letters and foreign scripts are fixed.
  final bool afghan;

  /// Latin words are normal speech (the channel has English).
  final bool latinOk;

  /// Also send clips the analyser hears as music. Off: only clear music
  /// (no voice-like sound in the clip) is skipped.
  final bool transcribeMusic;
  final String host;

  Uri uriFor(String model) => Uri.https(host, '/v1beta/models/$model:generateContent');
}

/// Clip-by-clip captions with Gemini's audio models: speech is cut at
/// pauses into 2-6 s clips ([Segmenter]) and sent to `generateContent` as
/// WAV, to the best model the [ModelRouter] has free.
///
/// - clips that wait go together in one request (one answer per clip, as
///   JSON), so a busy minute needs fewer requests and nothing is dropped;
/// - a model that is resting, overloaded or answers badly hands the clip
///   to the next one;
/// - text is shown in the order the clips were spoken.
class GeminiChunkEngine implements CaptionEngine {
  GeminiChunkEngine(this.config, {http.Client? client, DateTime Function()? clock})
      : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _now = clock ?? DateTime.now {
    _router = config.router ??
        ModelRouter(
          apiKey: config.apiKey,
          clock: _now,
          models: [
            builtInModels.firstWhere((m) => m.name == config.model,
                orElse: () => ModelInfo(config.model, ModelUse.clip, 1,
                    systemPrompt: !config.model.contains('transcribe'), batch: !config.model.contains('transcribe'))),
          ],
        );
  }

  final GeminiChunkConfig config;
  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _now;
  late final ModelRouter _router;

  /// A clip has to end before it can be sent.
  @override
  Duration? get textDelay => null;

  @override
  String get label => 'Gemini ${_lastModel ?? config.router?.models(ModelUse.clip).firstOrNull?.name ?? config.model}';

  final _events = StreamController<EngineEvent>.broadcast();
  final _segmenter = Segmenter();

  @override
  Stream<EngineEvent> get events => _events.stream;

  bool _stopped = false;
  bool _failed = false;
  int _seq = 0;
  int _nextToEmit = 0;
  int _inFlight = 0;
  final Map<int, FinalText?> _done = {};
  final List<_Clip> _queue = [];
  String _previous = '';
  String? _lastModel;
  Timer? _wait;

  /// Requests sent (for tests and the usage counter).
  int requests = 0;

  @override
  Future<void> start() async {
    _emit(const EngineStatus(EngineState.ready));
  }

  @override
  void add(AudioBlock block) {
    if (_stopped || _failed) return;
    final seg = _segmenter.add(block);
    if (seg == null) return;
    if (!config.transcribeMusic && (seg.speechScore < 0.1 || seg.musicShare > 0.6 && seg.speechScore < 0.35)) return;
    if (seg.voicedShare < 0.25) return;
    _queue.add(_Clip(_seq++, seg));
    _pump();
  }

  void _pump() {
    if (_stopped || _failed) return;
    while (_inFlight < 2 && _queue.isNotEmpty) {
      final first = _queue.first;
      final model = _router.pick(ModelUse.clip, exclude: first.tried);
      if (model == null) {
        final wait = _router.untilReady(ModelUse.clip);
        _wait?.cancel();
        _wait = Timer(wait < const Duration(milliseconds: 500) ? const Duration(milliseconds: 500) : wait, _pump);
        if (_queue.length > 1) _emit(const EngineDebug('every model is resting; clips wait'));
        break;
      }
      // Clips that wait go in one request (up to 4, about 24 s of audio).
      final batch = <_Clip>[_queue.removeAt(0)];
      var audio = first.seg.duration;
      while (model.batch && batch.length < 4 && _queue.isNotEmpty) {
        final next = _queue.first;
        if (next.tried.contains(model.name) || audio + next.seg.duration > const Duration(seconds: 24)) break;
        audio += next.seg.duration;
        batch.add(_queue.removeAt(0));
      }
      _inFlight++;
      unawaited(_transcribe(model, batch));
    }
    _emit(EnginePending(_inFlight + _queue.length));
  }

  Future<void> _transcribe(ModelInfo model, List<_Clip> batch) async {
    final started = _now();
    var retry = <_Clip>[];
    try {
      requests++;
      final body = transcribeRequest(
        model,
        [for (final c in batch) c.seg.pcm],
        TranscribeHints(
          channel: config.channelName,
          languages: config.languages,
          before: _previous,
          phone: batch.any((c) => c.seg.phone),
        ),
      );
      final audio = batch.fold<Duration>(Duration.zero, (s, c) => s + c.seg.duration);
      final res = await _client
          .post(
            config.uriFor(model.name),
            headers: {'content-type': 'application/json', 'x-goog-api-key': config.apiKey},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 12) + audio * 0.5);
      if (res.statusCode == 200) {
        final texts = transcriptsOf(res.body, batch.length);
        if (texts == null) {
          _router.failed(model.name, const ModelFailure(RestReason.failing));
          for (final c in batch) {
            c.tried.add(model.name);
          }
          retry = batch;
        } else {
          _router.succeeded(model.name, _now().difference(started));
          _lastModel = model.name;
          for (var i = 0; i < batch.length; i++) {
            final c = batch[i];
            var text = texts[i].replaceAll(RegExp(r'\s+'), ' ').trim();
            if (config.afghan) text = fixAfghanScript(text);
            if (looksLikeJunk(text, latinOk: config.latinOk)) text = '';
            if (text.isNotEmpty) {
              _previous = text;
              _done[c.seq] = FinalText(text, latency: _now().difference(c.seg.endedAt), phone: c.seg.phone, model: model.name, from: c.seg.startSample, to: c.seg.startSample + c.seg.pcm.length);
            } else {
              _done[c.seq] = null;
            }
          }
        }
      } else {
        final f = ModelFailure.fromHttp(res.statusCode, res.body);
        var message = res.body;
        try {
          message = '${((jsonDecode(res.body) as Map<String, dynamic>)['error'] as Map<String, dynamic>)['message']}';
        } catch (_) {}
        _emit(EngineDebug('${model.name}: HTTP ${res.statusCode} ${message.length > 200 ? message.substring(0, 200) : message}'));
        if (f != null) {
          _router.failed(model.name, f);
          if (!f.noSystemPrompt && !f.noBatch) {
            for (final c in batch) {
              c.tried.add(model.name);
            }
          }
          retry = batch;
        } else if (isFatalGeminiError(res.statusCode, message)) {
          _failed = true;
          _queue.clear();
          _emit(EngineStatus(EngineState.failed, explainGeminiError(message, httpStatus: res.statusCode)));
        } else {
          for (final c in batch) {
            c.tried.add(model.name);
          }
          retry = batch;
        }
      }
    } on TimeoutException {
      _emit(EngineDebug('${model.name}: no answer in time'));
      _router.failed(model.name, const ModelFailure(RestReason.overloaded));
      for (final c in batch) {
        c.tried.add(model.name);
      }
      retry = batch;
    } catch (e) {
      _emit(EngineStatus(EngineState.reconnecting, 'د شبکې ستونزه: $e'));
      retry = batch;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    _inFlight--;
    for (final c in retry.reversed) {
      if (c.tried.length >= 4 || _failed) {
        _done[c.seq] = null; // no model could do it
      } else {
        _queue.insert(0, c);
      }
    }
    _flushInOrder();
    if (!_stopped) _pump();
  }

  /// Shows results in the order the clips were spoken.
  void _flushInOrder() {
    while (_done.containsKey(_nextToEmit)) {
      final r = _done.remove(_nextToEmit);
      _nextToEmit++;
      if (r != null) _emit(r);
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _wait?.cancel();
    _queue.clear();
    _emit(const EngineStatus(EngineState.stopped));
    await _events.close();
    if (_ownsClient) _client.close();
  }

  void _emit(EngineEvent e) {
    if (!_events.isClosed) _events.add(e);
  }
}

class _Clip {
  _Clip(this.seq, this.seg);

  final int seq;
  final SpeechSegment seg;

  /// Models that failed on this clip.
  final tried = <String>{};
}


import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../careful.dart';
import '../text_fix.dart';
import '../types.dart';
import 'gemini_request.dart';
import 'model_router.dart';

/// One caption line waiting for its checked text.
class RefineJob {
  RefineJob({
    required this.lineId,
    required this.pcm,
    required this.liveText,
    this.before = '',
    this.phone = false,
    this.unsure = const {},
    DateTime? queuedAt,
  }) : queuedAt = queuedAt ?? DateTime.now();

  final int lineId;

  /// The line's speech, 16 kHz mono.
  final Int16List pcm;

  /// What the streaming model wrote (the viewer already read it).
  final String liveText;

  /// The line before, for names and spelling.
  final String before;
  final bool phone;

  /// Words of [liveText] the speech model was not certain of ([foldWord]).
  final Set<String> unsure;
  final DateTime queuedAt;

  /// Models that already answered this line badly.
  final tried = <String>{};

  Duration get length => Duration(microseconds: pcm.length * 1000000 ~/ kSampleRate);
}

/// The checked text of a line, or null to keep the streaming text.
typedef RefineResult = void Function(int lineId, String? text, String? model);

/// The correction pass: each finished caption line's audio goes to the
/// best `generateContent` model the [ModelRouter] has free, with strict
/// verbatim rules, and the answer replaces the streaming model's text.
///
/// - several lines go in one request (one clip each, JSON answer): the
///   free tier counts requests, not seconds;
/// - an answer is checked against the streaming text: one that is much
///   shorter (cut short) or much longer (invented) than what was heard, or
///   in a wrong script, is not used and the line goes to the next model;
/// - when every model rests, lines keep the streaming text.
class Refiner {
  Refiner({
    required this.router,
    required this.onResult,
    this.channel = '',
    this.languages = const [],
    this.afghan = true,
    this.latinOk = true,
    this.watched = true,
    this.textOnly = false,
    http.Client? client,
    DateTime Function()? clock,
    this.gather = const Duration(milliseconds: 2500),
    this.giveUpAfter = const Duration(seconds: 60),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _now = clock ?? DateTime.now;

  final ModelRouter router;
  final RefineResult onResult;
  final String channel;
  final List<String> languages;
  final bool afghan;

  /// Latin words are normal speech (the channel has English).
  final bool latinOk;

  /// Only the text of a line is sent and corrected, not its sound (the
  /// captions of our own model: cheap, and it hears nothing anew).
  final bool textOnly;

  /// The channel someone is watching: it may use every request left;
  /// the others leave two a minute per model for it.
  bool watched;

  /// How long a line waits for the next ones to share a request.
  final Duration gather;

  /// A line still not checked after this keeps its streaming text.
  final Duration giveUpAfter;

  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _now;
  final _queue = <RefineJob>[];
  int _inFlight = 0;
  Timer? _timer;
  bool _stopped = false;

  /// Requests sent and lines replaced (for the usage counter and tests).
  int requests = 0;
  int replaced = 0;
  int kept = 0;

  /// Lines waiting or being checked.
  int get pending => _queue.length + _inFlight;

  int get _maxBatch => textOnly ? 8 : 4;
  static const _maxBatchAudio = Duration(seconds: 24);

  void add(RefineJob job) {
    if (_stopped) return;
    _queue.add(job);
    _pump();
  }

  void _pump() {
    if (_stopped) return;
    _timer?.cancel();
    _timer = null;
    final now = _now();
    // Too old: the streaming text stays.
    _queue.removeWhere((j) {
      if (now.difference(j.queuedAt) < giveUpAfter) return false;
      _give(j, null, null);
      return true;
    });
    while (_inFlight < 2 && _queue.isNotEmpty) {
      final waited = now.difference(_queue.first.queuedAt);
      final audio = _queue.fold<Duration>(Duration.zero, (s, j) => s + j.length);
      // The heard channel's text should be checked before it is heard.
      final gather = watched ? this.gather * 0.4 : this.gather;
      if (_queue.length < _maxBatch && audio < const Duration(seconds: 10) && waited < gather) {
        _later(gather - waited);
        return;
      }
      final exclude = {for (final j in _queue.take(_maxBatch)) ...j.tried};
      // Speech-to-text-only models cannot correct a draft (and they drop
      // Arabic): the correction uses models that follow instructions.
      bool corrects(ModelInfo m) => !m.asrOnly;
      final model = router.pick(ModelUse.clip, exclude: exclude, where: corrects, spare: watched ? 0 : 2) ??
          (exclude.isEmpty
              ? null
              : router.pick(ModelUse.clip, exclude: _queue.first.tried, where: corrects, spare: watched ? 0 : 2));
      if (model == null) {
        final wait = router.untilReady(ModelUse.clip);
        _later(wait < const Duration(seconds: 1)
            ? const Duration(seconds: 1)
            : (wait > const Duration(seconds: 10) ? const Duration(seconds: 10) : wait));
        return;
      }
      final batch = <RefineJob>[];
      var total = Duration.zero;
      while (_queue.isNotEmpty && batch.length < (model.batch || textOnly ? _maxBatch : 1)) {
        final j = _queue.first;
        if (j.tried.contains(model.name)) break;
        if (batch.isNotEmpty && total + j.length > _maxBatchAudio) break;
        batch.add(_queue.removeAt(0));
        total += j.length;
      }
      if (batch.isEmpty) {
        _later(const Duration(milliseconds: 200));
        return;
      }
      _inFlight += batch.length;
      unawaited(_send(model, batch));
    }
  }

  void _later(Duration d) {
    _timer?.cancel();
    _timer = Timer(d, _pump);
  }

  Future<void> _send(ModelInfo model, List<RefineJob> batch) async {
    requests++;
    final started = _now();
    final hints = TranscribeHints(
      channel: channel,
      languages: languages,
      before: batch.first.before,
      phone: batch.any((j) => j.phone),
    );
    final body = textOnly
        ? jsonEncode(proofRequest(model, [for (final j in batch) j.liveText], hints, unsure: [for (final j in batch) j.unsure]))
        : await packTranscribe(model, [for (final j in batch) j.pcm], hints, [for (final j in batch) j.liveText]);
    final audio = batch.fold<Duration>(Duration.zero, (s, j) => s + j.length);
    final timeout = const Duration(seconds: 10) + audio * 0.5;
    var retry = <RefineJob>[];
    try {
      final res = await _client
          .post(
            Uri.https('generativelanguage.googleapis.com', '/v1beta/models/${model.name}:generateContent'),
            headers: {'content-type': 'application/json', 'x-goog-api-key': router.apiKey},
            body: body,
          )
          .timeout(timeout);
      if (_stopped) return;
      if (res.statusCode == 200) {
        final texts = transcriptsOf(res.body, batch.length, asList: textOnly);
        if (texts == null) {
          router.failed(model.name, const ModelFailure(RestReason.failing));
          for (final j in batch) {
            j.tried.add(model.name);
          }
          retry = batch;
        } else {
          var good = 0;
          for (var i = 0; i < batch.length; i++) {
            final j = batch[i];
            final t = accept(texts[i], j);
            if (t != null) {
              good++;
              _give(j, t, model.name);
            } else {
              j.tried.add(model.name);
              retry.add(j);
            }
          }
          if (good * 2 >= batch.length) {
            router.succeeded(model.name, _now().difference(started));
          } else {
            router.failed(model.name, const ModelFailure(RestReason.failing));
          }
        }
      } else {
        final f = ModelFailure.fromHttp(res.statusCode, res.body);
        if (f != null) {
          router.failed(model.name, f);
        } else {
          for (final j in batch) {
            j.tried.add(model.name);
          }
        }
        retry = batch;
      }
    } on TimeoutException {
      router.failed(model.name, const ModelFailure(RestReason.overloaded));
      for (final j in batch) {
        j.tried.add(model.name);
      }
      retry = batch;
    } catch (_) {
      // No network: try again in a moment.
      retry = batch;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    _inFlight -= batch.length;
    if (_stopped) return;
    for (final j in retry.reversed) {
      if (j.tried.length >= 3) {
        _give(j, null, null);
      } else {
        _queue.insert(0, j);
      }
    }
    _pump();
  }

  /// The model's text for [j] if it can replace the streaming text, else
  /// null (the line goes to the next model, or keeps its text).
  String? accept(String raw, RefineJob j) {
    var t = raw.trim();
    if (afghan) {
      final before = wordsOf(t).length;
      t = fixAfghanScript(t);
      // Many words in another script: the model heard another language.
      if (before > 0 && wordsOf(t).length < before * 0.8) return null;
    }
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (looksLikeJunk(t, latinOk: latinOk)) return null;
    final live = wordsOf(j.liveText).length;
    final got = wordsOf(t).length;
    if (got == 0) return live <= 2 ? '' : null;
    if (textOnly) {
      // Nothing was heard again, so the line's length and most words must stay.
      if ((got - live).abs() > 2 + live * 0.35) return null;
      if (live >= 5 && similarity(j.liveText, t) < 0.35) return null;
      // Word by word: only what sounds like the caption is taken.
      final fix = carefully(j.liveText, t, unsure: j.unsure);
      return fix.strayed ? null : fix.text;
    }
    final seconds = j.pcm.length / kSampleRate;
    // Nobody says more than ~4 words a second.
    if (got > seconds * 4.5 + 3) return null;
    if (live >= 4) {
      if (got < live * 0.6) return null; // cut short
      if (got > live * 1.6 + 3) return null; // invented
      // A correction keeps most of the draft's words; a text that shares
      // few of them is another transcript, not a correction.
      if (live >= 6 && similarity(j.liveText, t) < 0.3) return null;
    }
    return t;
  }

  void _give(RefineJob j, String? text, String? model) {
    if (text == null) {
      kept++;
    } else {
      replaced++;
    }
    onResult(j.lineId, text, model);
  }

  /// Stops; lines still waiting keep their streaming text.
  void stop() {
    _stopped = true;
    _timer?.cancel();
    for (final j in _queue) {
      _give(j, null, null);
    }
    _queue.clear();
    if (_ownsClient) _client.close();
  }
}

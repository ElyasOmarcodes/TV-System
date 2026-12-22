import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../dsp/segmenter.dart';
import '../types.dart';
import 'engine.dart';

/// Settings for [GeminiChunkEngine].
class GeminiChunkConfig {
  const GeminiChunkConfig({
    required this.apiKey,
    this.model = 'gemini-3.5-flash-lite',
    this.channelName = '',
    this.languages = const [],
    this.vocabulary = const [],
    this.transcribeMusic = false,
    this.host = 'generativelanguage.googleapis.com',
  });

  final String apiKey;

  /// Any Gemini model that accepts audio; Flash-Lite is the fastest and
  /// cheapest.
  final String model;
  final String channelName;

  /// Language names for the prompt, e.g. ['Pashto', 'Dari'].
  final List<String> languages;
  final List<String> vocabulary;

  /// Also send clips the analyser hears as music (songs, lyrics).
  final bool transcribeMusic;
  final String host;

  Uri get uri => Uri.https(host, '/v1beta/models/$model:generateContent');
}

/// Clip-by-clip captions with a general Gemini audio model: speech is cut
/// at pauses into 2-6 s clips ([Segmenter]) and each clip is sent to
/// `generateContent` as a WAV file.
///
/// Used for Pashto, which Gemini Transcribe Live does not list. Delay is
/// about one clip plus the request (usually 3-6 s); clips the analyser
/// hears as music are skipped, which saves money and stops the model from
/// "hearing" words in songs.
class GeminiChunkEngine implements CaptionEngine {
  GeminiChunkEngine(this.config, {http.Client? client, DateTime Function()? clock})
      : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _now = clock ?? DateTime.now;

  final GeminiChunkConfig config;
  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _now;

  @override
  String get label => 'Gemini ${config.model}';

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
  final List<(int, SpeechSegment)> _queue = [];
  String _previous = '';
  DateTime? _coolDownUntil;
  int _rateLimited = 0;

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
    // Skip only clear music: both the scene and the clip's own sound say so.
    if (!config.transcribeMusic && seg.musicShare > 0.5 && seg.speechScore < 0.25) return;
    if (seg.voicedShare < 0.25) return;
    _queue.add((_seq++, seg));
    _pump();
  }

  void _pump() {
    final cooling = _coolDownUntil != null && _now().isBefore(_coolDownUntil!);
    // Falling behind: join waiting clips into one request instead of
    // dropping speech.
    while (_queue.length > 2) {
      final (s1, a) = _queue.removeAt(0);
      final (s2, b) = _queue.removeAt(0);
      _done[s1] = null; // nothing of its own to show
      _queue.insert(0, (s2, _join(a, b)));
    }
    while (!cooling && _inFlight < 2 && _queue.isNotEmpty) {
      final (seq, seg) = _queue.removeAt(0);
      _inFlight++;
      _transcribe(seq, seg);
    }
    _emit(EnginePending(_inFlight + _queue.length));
  }

  SpeechSegment _join(SpeechSegment a, SpeechSegment b) {
    final pcm = Int16List(a.pcm.length + b.pcm.length)
      ..setRange(0, a.pcm.length, a.pcm)
      ..setRange(a.pcm.length, a.pcm.length + b.pcm.length, b.pcm);
    return SpeechSegment(
      pcm: pcm,
      startSample: a.startSample,
      voicedShare: (a.voicedShare + b.voicedShare) / 2,
      musicShare: (a.musicShare + b.musicShare) / 2,
      phone: a.phone || b.phone,
      endedAt: b.endedAt,
      speechScore: a.speechScore > b.speechScore ? a.speechScore : b.speechScore,
    );
  }

  Future<void> _transcribe(int seq, SpeechSegment seg) async {
    FinalText? result;
    try {
      requests++;
      final res = await _client
          .post(
            config.uri,
            headers: {
              'content-type': 'application/json',
              'x-goog-api-key': config.apiKey,
            },
            body: jsonEncode(_request(seg)),
          )
          .timeout(const Duration(seconds: 25));
      if (res.statusCode == 200) {
        final text = _textOf(res.body);
        if (text.isNotEmpty) {
          result = FinalText(text, latency: _now().difference(seg.endedAt), phone: seg.phone);
          _previous = text;
        }
        _rateLimited = 0;
      } else {
        _onError(res.statusCode, res.body);
      }
    } on TimeoutException {
      _emit(const EngineDebug('request timed out'));
    } catch (e) {
      _emit(EngineStatus(EngineState.reconnecting, 'د شبکې ستونزه: $e'));
    }
    _inFlight--;
    _done[seq] = result;
    _flushInOrder();
    if (!_stopped) _pump();
  }

  void _onError(int status, String body) {
    String message = body;
    try {
      final e = (jsonDecode(body) as Map<String, dynamic>)['error'] as Map<String, dynamic>;
      message = '${e['message'] ?? body}';
    } catch (_) {}
    _emit(EngineDebug('HTTP $status ${message.length > 300 ? message.substring(0, 300) : message}'));
    if (status == 429 || status == 503) {
      // Back off and send longer clips so fewer requests are needed.
      _rateLimited++;
      _coolDownUntil = _now().add(Duration(seconds: 2 << _rateLimited.clamp(0, 4)));
      _segmenter
        ..target = const Duration(milliseconds: 6000)
        ..max = const Duration(milliseconds: 9000);
      _emit(EngineStatus(EngineState.reconnecting, explainGeminiError(message, httpStatus: status)));
      Timer(_coolDownUntil!.difference(_now()), () {
        if (!_stopped) _pump();
      });
      return;
    }
    if (isFatalGeminiError(status, message)) {
      _failed = true;
      _queue.clear();
      _emit(EngineStatus(EngineState.failed, explainGeminiError(message, httpStatus: status)));
    }
  }

  /// Shows results in the order the clips were spoken.
  void _flushInOrder() {
    while (_done.containsKey(_nextToEmit)) {
      final r = _done.remove(_nextToEmit);
      _nextToEmit++;
      if (r != null) _emit(r);
    }
  }

  Map<String, Object?> _request(SpeechSegment seg) {
    final wav = wavBytes(seg.pcm);
    final langs = config.languages.isEmpty ? 'Pashto or Dari' : config.languages.join(', ');
    final hints = [
      if (config.channelName.isNotEmpty) 'Channel: ${config.channelName}.',
      'Expected language: $langs.',
      if (seg.phone) 'This clip is a caller on a telephone line.',
      if (config.vocabulary.isNotEmpty) 'Names and terms that may occur: ${config.vocabulary.take(80).join(', ')}.',
      if (_previous.isNotEmpty) 'The caption before this clip was: «${_tail(_previous)}». Do not repeat it.',
    ].join(' ');
    return {
      'systemInstruction': {
        'parts': [
          {'text': captionSystemPrompt},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'inlineData': {'mimeType': 'audio/wav', 'data': base64Encode(wav)},
            },
            {'text': 'Transcribe this clip. $hints'},
          ],
        },
      ],
      'generationConfig': {'temperature': 0, 'maxOutputTokens': 512},
    };
  }

  static String _tail(String s) => s.length <= 120 ? s : s.substring(s.length - 120);

  /// The text of the first candidate, cleaned of quotes and markers the
  /// model sometimes adds.
  static String _textOf(String body) {
    final j = jsonDecode(body) as Map<String, dynamic>;
    final cands = j['candidates'] as List<dynamic>?;
    if (cands == null || cands.isEmpty) return '';
    final parts = ((cands.first as Map<String, dynamic>)['content'] as Map<String, dynamic>?)?['parts']
        as List<dynamic>?;
    if (parts == null) return '';
    final text = parts
        .whereType<Map<String, dynamic>>()
        .where((p) => p['thought'] != true)
        .map((p) => p['text'] as String? ?? '')
        .join()
        .trim();
    return cleanModelText(text);
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _queue.clear();
    _emit(const EngineStatus(EngineState.stopped));
    await _events.close();
    if (_ownsClient) _client.close();
  }

  void _emit(EngineEvent e) {
    if (!_events.isClosed) _events.add(e);
  }
}

/// The instruction every clip request carries.
const captionSystemPrompt =
    'You write live captions for Afghan television and radio. Write exactly the '
    'words spoken in the audio, in the language they are spoken (Pashto, Dari or '
    'Persian, English, Arabic or Urdu) and in that language\'s own script. Never '
    'translate, summarize, explain, or add words. Write numbers as digits. If '
    'there is no clear speech (music, singing, noise or silence), reply with '
    'nothing at all. Reply with the transcript only, without quotes or labels.';

/// Removes wrappers models add around a transcript and answers that mean
/// "no speech".
String cleanModelText(String text) {
  var t = text.trim();
  if (t.startsWith('```')) {
    t = t.replaceAll(RegExp(r'^```[a-z]*\s*|```$'), '').trim();
  }
  for (final q in ['"', '«', '“']) {
    final end = switch (q) { '«' => '»', '“' => '”', _ => '"' };
    if (t.length > 2 && t.startsWith(q) && t.endsWith(end)) {
      t = t.substring(1, t.length - 1).trim();
    }
  }
  final lower = t.toLowerCase();
  const empty = [
    'no speech', '[no speech]', '(no speech)', 'silence', '[silence]', '[music]',
    '(music)', 'music', '[موسیقی]', '[موسیقي]', 'nothing', '...', '…',
  ];
  if (empty.contains(lower)) return '';
  return t;
}

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../observable.dart';

/// What a model is used for.
enum ModelUse {
  /// Streaming speech-to-text over the Live API (WebSocket).
  live,

  /// `generateContent` with audio: clips and the correction pass.
  clip,

  /// `generateContent` of a speech-to-text model that gives the time of
  /// every word and tells voices apart: the second ear.
  ear,
}

/// Why a model is resting.
enum RestReason {
  /// Its requests for this minute are used up.
  perMinute,

  /// Its requests for today are used up (until midnight in California,
  /// when Google resets free quotas).
  perDay,

  /// The key's plan has no quota for it (free tier "limit: 0").
  notInPlan,

  /// Google says it is overloaded ("high demand", 503).
  overloaded,

  /// It is gone (404 "no longer available").
  removed,

  /// It answered badly several times in a row (empty, wrong script, cut
  /// short) or timed out.
  failing,
}

/// A model the router can choose, with what it accepts.
class ModelInfo {
  const ModelInfo(this.name, this.use, this.rank, {this.systemPrompt = true, this.batch = true, this.perMinute = 10});

  final String name;
  final ModelUse use;

  /// Lower is better: the router always tries the best ready model first.
  final int rank;

  /// Takes a system instruction (Gemini's transcribe models refuse one:
  /// "Developer instruction is not enabled for this model").
  final bool systemPrompt;

  /// Takes several clips in one request and answers in JSON.
  final bool batch;

  /// Requests a minute a free key may send, as far as known (learned
  /// from Google's answers later).
  final int perMinute;

  /// A speech-to-text model only (it does not follow instructions, so it
  /// cannot correct a draft).
  bool get asrOnly => name.contains('transcribe');

  ModelInfo copyWith({bool? systemPrompt, bool? batch}) =>
      ModelInfo(name, use, rank, systemPrompt: systemPrompt ?? this.systemPrompt, batch: batch ?? this.batch, perMinute: perMinute);
}

/// The order the router tries models in, best first. Measured on Afghan
/// radio (Shariat Ghag, national radio, BBC Pashto; December 2026) for
/// Pashto and Dari: correct words, Pashto spelling (ې ي ئ ۍ), Quran verses
/// in Arabic, nothing invented, speed. Models Google lists later and that
/// are not here are ranked by their name (see [rankOf]).
const builtInModels = <ModelInfo>[
  // Live: with Pashto and Dari as the language hint, every turn came back
  // whole in about 0.6 s; the 3.5 model cut many finals short.
  ModelInfo('gemini-transcribe-live-1', ModelUse.live, 10),
  ModelInfo('gemini-3.5-transcribe-live', ModelUse.live, 20),

  // The second ear: Pashto, Dari and Arabic from one recording, word times,
  // voices told apart; half a minute in 1 s. Free: 30 a minute, 300 a day.
  ModelInfo('gemini-transcribe-1', ModelUse.ear, 10, systemPrompt: false, batch: false, perMinute: 26),

  // Clips and correction.
  ModelInfo('gemini-3-flash-preview', ModelUse.clip, 10), // best spelling, 1-2 s
  ModelInfo('gemini-4-hydrogen', ModelUse.clip, 12), // very good; 20 a day free
  ModelInfo('gemini-3.8-flash', ModelUse.clip, 13), // 20 a day free
  ModelInfo('gemini-3.7-flash', ModelUse.clip, 14), // very good, slow when busy; 20 a day
  ModelInfo('gemini-4-helium', ModelUse.clip, 15), // good; 20 a day free
  ModelInfo('gemini-pro-latest', ModelUse.clip, 17), // no free quota on the tested key
  ModelInfo('gemini-3.1-pro-preview', ModelUse.clip, 18),
  ModelInfo('gemini-3.1-flash-lite', ModelUse.clip, 22), // faithful, fast
  ModelInfo('gemini-3.1-flash-lite-preview', ModelUse.clip, 23),
  ModelInfo('gemini-3.6-flash', ModelUse.clip, 26),
  ModelInfo('gemini-3.5-flash', ModelUse.clip, 27),
  ModelInfo('gemini-flash-latest', ModelUse.clip, 28),
  ModelInfo('gemini-helium', ModelUse.clip, 30),
  ModelInfo('gemini-flash-lite-latest', ModelUse.clip, 35),
  ModelInfo('gemini-3.5-transcribe', ModelUse.clip, 40, systemPrompt: false, batch: false), // wrote Urdu letters
  ModelInfo('gemini-3.5-flash-lite', ModelUse.clip, 45), // cut long clips short
];

/// Where a model Google lists but [builtInModels] does not know goes.
int rankOf(String name, ModelUse use) {
  if (use != ModelUse.clip) return 30;
  final n = name.toLowerCase();
  var r = 33;
  if (n.contains('pro')) r = 19;
  if (n.contains('lite')) r = 37;
  if (n.contains('preview') || n.contains('exp')) r += 1;
  return r;
}

/// Names that are not speech models (images, voices, embeddings, agents).
bool _isSpeechCandidate(String name, ModelUse use) {
  final n = name.toLowerCase();
  if (!n.startsWith('gemini')) return false;
  const skip = [
    'tts', 'image', 'embedding', 'imagen', 'veo', 'aqa', 'robotics', 'computer-use', 'lyria',
    'native-audio', 'customtools', 'translate', 'nano-banana', 'antigravity', 'deep-research', 'learnlm',
  ];
  if (skip.any(n.contains)) return false;
  if (use == ModelUse.live) return n.contains('transcribe') && n.contains('live');
  return !n.contains('live');
}

/// Saves the router's state between runs (rests, learned limits).
abstract class RouterStore {
  String? read(String key);
  void write(String key, String value);
}

class MemoryRouterStore implements RouterStore {
  final _m = <String, String>{};
  @override
  String? read(String key) => _m[key];
  @override
  void write(String key, String value) => _m[key] = value;
}

/// One model's state, as the settings page shows it.
class ModelStatus {
  const ModelStatus({
    required this.info,
    required this.restingUntil,
    required this.reason,
    required this.today,
    required this.ok,
    required this.lastLatency,
  });

  final ModelInfo info;
  final DateTime? restingUntil;
  final RestReason? reason;

  /// Requests sent today (this run and earlier runs).
  final int today;
  final int ok;
  final Duration? lastLatency;

  bool get ready => restingUntil == null;
}

class _State {
  DateTime? restUntil;
  RestReason? reason;
  int strikes = 0;

  /// Learned from Google's answers; null: as [ModelInfo] says.
  int? perMinute;
  final starts = <DateTime>[];
  String day = '';
  int today = 0;
  int ok = 0;
  Duration? lastLatency;

  Map<String, Object?> toJson() => {
        if (restUntil != null) 'rest': restUntil!.toUtc().toIso8601String(),
        if (reason != null) 'why': reason!.name,
        if (perMinute != null) 'rpm': perMinute,
        'day': day,
        'n': today,
        'ok': ok,
      };

  static _State fromJson(Map<String, dynamic> j) {
    final s = _State()
      ..perMinute = j['rpm'] as int?
      ..day = (j['day'] as String?) ?? ''
      ..today = (j['n'] as int?) ?? 0
      ..ok = (j['ok'] as int?) ?? 0;
    final rest = j['rest'];
    if (rest is String) s.restUntil = DateTime.tryParse(rest)?.toLocal();
    s.reason = RestReason.values.asNameMap()[j['why']];
    return s;
  }
}

/// The parsed reason a Gemini request failed.
class ModelFailure {
  const ModelFailure(this.reason, {this.retryAfter, this.noSystemPrompt = false, this.noBatch = false});

  final RestReason reason;

  /// How long Google asked to wait (RetryInfo), if it said.
  final Duration? retryAfter;

  /// The model refused the system instruction: send the prompt as text.
  final bool noSystemPrompt;

  /// The model refused JSON output or several clips.
  final bool noBatch;

  /// Reads an HTTP error. Returns null for errors that are the request's
  /// own fault and say nothing about the model.
  static ModelFailure? fromHttp(int status, String body) {
    final lower = body.toLowerCase();
    if (status == 400 && lower.contains('developer instruction')) {
      return const ModelFailure(RestReason.failing, noSystemPrompt: true);
    }
    if (status == 400 && (lower.contains('json mode') || lower.contains('response_schema') ||
        lower.contains('responseschema') || lower.contains('response schema') ||
        lower.contains('response_mime_type') || lower.contains('mime type'))) {
      return const ModelFailure(RestReason.failing, noBatch: true);
    }
    final retry = retryDelayIn(body);
    if (status == 429 || lower.contains('resource_exhausted') || lower.contains('exceeded your current quota')) {
      if (RegExp(r'limit: 0\b').hasMatch(body)) return ModelFailure(RestReason.notInPlan, retryAfter: retry);
      if (body.contains('PerDay')) return ModelFailure(RestReason.perDay, retryAfter: retry);
      return ModelFailure(RestReason.perMinute, retryAfter: retry);
    }
    if (status == 404 || lower.contains('no longer available')) return const ModelFailure(RestReason.removed);
    if (status == 503 || status == 500 || status == 502 || status == 504 || lower.contains('high demand') ||
        lower.contains('overloaded') || lower.contains('unavailable')) {
      return ModelFailure(RestReason.overloaded, retryAfter: retry);
    }
    return null;
  }
}

/// The wait Google asks for in an error body (RetryInfo "36s").
Duration? retryDelayIn(String body) {
  try {
    final details = ((jsonDecode(body) as Map<String, dynamic>)['error'] as Map<String, dynamic>)['details'];
    for (final d in (details as List).cast<Map<String, dynamic>>()) {
      final delay = d['retryDelay'];
      if ('${d['@type']}'.endsWith('RetryInfo') && delay is String) {
        final s = double.tryParse(delay.replaceAll('s', ''));
        if (s != null) return Duration(milliseconds: (s * 1000).round());
      }
    }
  } catch (_) {}
  return null;
}

/// Chooses which Gemini model answers each request, best first, and moves
/// down the list while a better one rests: when a model's requests for
/// the minute or the day are used up (or Google says it is overloaded),
/// the next one is used until the first one's limit resets, so one API
/// key gets the use of every model it can reach.
///
/// One router per key, shared by every channel, because Google counts
/// quota per project and model.
class ModelRouter with Observable {
  ModelRouter({
    required this.apiKey,
    RouterStore? store,
    DateTime Function()? clock,
    this.client,
    List<ModelInfo> models = builtInModels,
  })  : _store = store ?? MemoryRouterStore(),
        _now = clock ?? DateTime.now {
    for (final m in models) {
      _models[m.name] = m;
    }
    _load();
  }

  static final _byKey = <String, ModelRouter>{};

  /// Set by the app at start-up to keep rests and limits between runs.
  static RouterStore? store;

  /// The router for [apiKey] (made once per key).
  static ModelRouter forKey(String apiKey) =>
      _byKey.putIfAbsent(apiKey, () => ModelRouter(apiKey: apiKey, store: store));

  final String apiKey;
  final RouterStore _store;
  final DateTime Function() _now;

  /// For model discovery (tests give a fake one).
  final http.Client? client;
  final _models = <String, ModelInfo>{};
  final _state = <String, _State>{};
  DateTime? _discoveredAt;
  bool _discovering = false;
  Timer? _saveTimer;

  String get _storeKey => 'router.${keyHash(apiKey)}';

  /// The models for [use], best first.
  List<ModelInfo> models(ModelUse use) =>
      _models.values.where((m) => m.use == use).toList()..sort((a, b) => a.rank.compareTo(b.rank));

  ModelInfo? info(String name) => _models[name];

  /// The best model for [use] that may take a request now, or null when
  /// every model rests or has used its minute's requests. Taking one
  /// counts a request.
  ///
  /// [spare] keeps that many of each model's requests per minute free
  /// (channels nobody is watching leave room for the one being watched).
  ModelInfo? pick(ModelUse use, {Set<String> exclude = const {}, bool Function(ModelInfo)? where, int spare = 0}) {
    final now = _now();
    for (final m in models(use)) {
      if (exclude.contains(m.name) || (where != null && !where(m))) continue;
      final s = _of(m.name);
      if (!_isReady(s, now)) continue;
      if (use != ModelUse.live) {
        s.starts.removeWhere((t) => now.difference(t) >= const Duration(minutes: 1));
        if (s.starts.length + spare >= (s.perMinute ?? m.perMinute)) continue;
        s.starts.add(now);
        _count(s, now);
      }
      return m;
    }
    return null;
  }

  /// Requests sent today to all models for [use].
  int usedToday(ModelUse use) {
    final day = quotaDay(_now());
    var n = 0;
    for (final m in models(use)) {
      final s = _state[m.name];
      if (s != null && s.day == day) n += s.today;
    }
    return n;
  }

  /// How long until some model for [use] may take a request.
  Duration untilReady(ModelUse use, {bool Function(ModelInfo)? where}) {
    final now = _now();
    Duration? best;
    for (final m in models(use)) {
      if (where != null && !where(m)) continue;
      final s = _of(m.name);
      Duration wait;
      if (!_isReady(s, now)) {
        wait = s.restUntil!.difference(now);
      } else if (use != ModelUse.live && s.starts.length >= (s.perMinute ?? m.perMinute) && s.starts.isNotEmpty) {
        wait = const Duration(minutes: 1) - now.difference(s.starts.first);
      } else {
        return Duration.zero;
      }
      if (best == null || wait < best) best = wait;
    }
    return best ?? const Duration(minutes: 1);
  }

  /// A request on [model] worked.
  void succeeded(String model, Duration latency) {
    final s = _of(model);
    s.strikes = 0;
    s.ok++;
    s.lastLatency = latency;
    if (s.reason == RestReason.failing || s.reason == RestReason.overloaded) {
      s.restUntil = null;
      s.reason = null;
    }
    _save();
    notifySoon();
  }

  /// A request on [model] failed for [f]; rests it as long as needed.
  void failed(String model, ModelFailure f) {
    final m = _models[model];
    if (m != null && (f.noSystemPrompt || f.noBatch)) {
      _models[model] = m.copyWith(
        systemPrompt: f.noSystemPrompt ? false : null,
        batch: f.noBatch ? false : null,
      );
      return; // the caller retries in the plainer form
    }
    final now = _now();
    final s = _of(model);
    s.strikes++;
    Duration rest;
    switch (f.reason) {
      case RestReason.perMinute:
        // Learn the limit: it was reached with this many requests.
        s.starts.removeWhere((t) => now.difference(t) >= const Duration(minutes: 1));
        if (s.starts.length > 1) s.perMinute = s.starts.length - 1;
        rest = f.retryAfter ?? const Duration(seconds: 60);
        if (rest > const Duration(minutes: 5)) rest = const Duration(minutes: 5);
      case RestReason.perDay:
      case RestReason.notInPlan:
        rest = f.retryAfter ?? untilQuotaReset(now);
      case RestReason.overloaded:
        rest = Duration(seconds: 20 * (1 << (s.strikes - 1).clamp(0, 5)));
        if (rest > const Duration(minutes: 10)) rest = const Duration(minutes: 10);
      case RestReason.removed:
        rest = const Duration(hours: 24);
      case RestReason.failing:
        // One bad answer can be the audio's fault; three in a row are not.
        if (s.strikes < 3) {
          _save();
          return;
        }
        rest = Duration(minutes: 2 * (s.strikes - 2).clamp(1, 5));
    }
    s.restUntil = now.add(rest);
    s.reason = f.reason;
    _save();
    notifySoon();
  }

  /// Lists the models this key can reach (once a day) and adds the new
  /// ones; built-in models the key cannot see are dropped.
  Future<void> discover({bool force = false}) async {
    if (_discovering || apiKey.isEmpty) return;
    final at = _discoveredAt;
    if (!force && at != null && _now().difference(at) < const Duration(hours: 20)) return;
    _discovering = true;
    try {
      final uri = Uri.https('generativelanguage.googleapis.com', '/v1beta/models', {'pageSize': '1000'});
      final headers = {'x-goog-api-key': apiKey};
      final client = this.client;
      final res = await (client == null ? http.get(uri, headers: headers) : client.get(uri, headers: headers))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return;
      final listed = <String, Set<String>>{};
      for (final m in ((jsonDecode(res.body) as Map<String, dynamic>)['models'] as List? ?? const [])) {
        final j = m as Map<String, dynamic>;
        final name = '${j['name']}'.replaceFirst('models/', '');
        listed[name] = {for (final x in (j['supportedGenerationMethods'] as List? ?? const [])) '$x'};
      }
      if (listed.isEmpty) return;
      _models.removeWhere((name, m) => !listed.containsKey(name));
      listed.forEach((name, methods) {
        if (_models.containsKey(name)) return;
        if (methods.contains('bidiGenerateContent') && _isSpeechCandidate(name, ModelUse.live)) {
          _models[name] = ModelInfo(name, ModelUse.live, rankOf(name, ModelUse.live));
        } else if (methods.contains('generateContent') && _isSpeechCandidate(name, ModelUse.clip)) {
          final t = name.contains('transcribe');
          final use = t ? ModelUse.ear : ModelUse.clip;
          _models[name] = ModelInfo(name, use, rankOf(name, use), systemPrompt: !t, batch: !t);
        }
      });
      _discoveredAt = _now();
      _save();
      notifySoon();
    } catch (_) {
      // Offline: keep the list we have.
    } finally {
      _discovering = false;
    }
  }

  /// Every model for [use], best first, with its state now.
  List<ModelStatus> status(ModelUse use) {
    final now = _now();
    return [
      for (final m in models(use))
        () {
          final s = _of(m.name);
          final ready = _isReady(s, now);
          return ModelStatus(
            info: m,
            restingUntil: ready ? null : s.restUntil,
            reason: ready ? null : s.reason,
            today: s.today,
            ok: s.ok,
            lastLatency: s.lastLatency,
          );
        }(),
    ];
  }

  /// Lets every resting model try again (the user asked).
  void wakeAll() {
    for (final s in _state.values) {
      s
        ..restUntil = null
        ..reason = null
        ..strikes = 0;
    }
    _save();
    notifySoon();
  }

  bool _isReady(_State s, DateTime now) {
    final until = s.restUntil;
    if (until == null) return true;
    if (now.isBefore(until)) return false;
    s.restUntil = null;
    s.reason = null;
    return true;
  }

  void _count(_State s, DateTime now) {
    final day = quotaDay(now);
    if (s.day != day) {
      s.day = day;
      s.today = 0;
      s.ok = 0;
    }
    s.today++;
  }

  _State _of(String model) => _state.putIfAbsent(model, _State.new);

  void _load() {
    try {
      final raw = _store.read(_storeKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final states = j['models'] as Map<String, dynamic>? ?? const {};
      states.forEach((k, v) => _state[k] = _State.fromJson(v as Map<String, dynamic>));
      for (final m in (j['found'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        final name = '${m['n']}';
        final use = ModelUse.values.asNameMap()[m['u']] ?? ModelUse.clip;
        _models.putIfAbsent(
            name, () => ModelInfo(name, use, rankOf(name, use), systemPrompt: m['s'] != false, batch: m['b'] != false));
      }
      for (final gone in (j['gone'] as List? ?? const []).cast<String>()) {
        _models.remove(gone);
      }
      final at = j['at'];
      if (at is String) _discoveredAt = DateTime.tryParse(at)?.toLocal();
    } catch (_) {}
  }

  /// Saves within a few seconds (one write for a burst of requests).
  void _save() {
    if (_saveTimer?.isActive ?? false) return;
    _saveTimer = Timer(const Duration(seconds: 3), saveNow);
  }

  /// Saves at once.
  void saveNow() {
    _saveTimer?.cancel();
    final builtIn = {for (final m in builtInModels) m.name};
    _store.write(
      _storeKey,
      jsonEncode({
        'models': {for (final e in _state.entries) e.key: e.value.toJson()},
        'found': [
          for (final m in _models.values)
            if (!builtIn.contains(m.name)) {'n': m.name, 'u': m.use.name, 's': m.systemPrompt, 'b': m.batch},
        ],
        'gone': [
          for (final b in builtIn)
            if (!_models.containsKey(b)) b,
        ],
        if (_discoveredAt != null) 'at': _discoveredAt!.toUtc().toIso8601String(),
      }),
    );
  }
}

/// A short, stable name for a key (the key itself is never stored twice).
String keyHash(String key) {
  var h = 0x811c9dc5;
  for (final c in key.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// Google resets free daily quotas at midnight Pacific time.
DateTime _pacific(DateTime t) {
  final utc = t.toUtc();
  // US daylight time: second Sunday of March 10:00 UTC to first Sunday of
  // November 09:00 UTC.
  DateTime nthSunday(int year, int month, int n) {
    var d = DateTime.utc(year, month, 1);
    while (d.weekday != DateTime.sunday) {
      d = d.add(const Duration(days: 1));
    }
    return d.add(Duration(days: 7 * (n - 1)));
  }

  final start = nthSunday(utc.year, 3, 2).add(const Duration(hours: 10));
  final end = nthSunday(utc.year, 11, 1).add(const Duration(hours: 9));
  final dst = !utc.isBefore(start) && utc.isBefore(end);
  return utc.subtract(Duration(hours: dst ? 7 : 8));
}

/// The quota day (Pacific date) of [t], e.g. "2026-12-22".
String quotaDay(DateTime t) {
  final p = _pacific(t);
  return '${p.year}-${p.month.toString().padLeft(2, '0')}-${p.day.toString().padLeft(2, '0')}';
}

/// Time from [now] to the next midnight Pacific time.
Duration untilQuotaReset(DateTime now) {
  final p = _pacific(now);
  final midnight = DateTime.utc(p.year, p.month, p.day).add(const Duration(days: 1));
  return midnight.difference(DateTime.utc(p.year, p.month, p.day, p.hour, p.minute, p.second));
}

import 'dart:async';

import 'dsp/clip_cutter.dart';
import 'engines/engine.dart';
import 'engines/gemini_chunk.dart';
import 'engines/gemini_live.dart';
import 'engines/model_router.dart';
import 'engines/passage.dart';
import 'engines/refiner.dart';
import 'engines/sammaa.dart';
import 'engines/sammaa_server.dart';
import 'engines/second_ear.dart';
import 'recent_audio.dart';

/// Who writes the captions.
enum CaptionWriter {
  /// Google's Gemini models, with the user's API key.
  gemini,

  /// Our own speech model, on the user's Hugging Face Space.
  sammaa,
}

/// Who corrects the text of our own model.
enum TextModel {
  /// Lines stay as they were heard.
  none,

  /// Gemini reads the text (not the sound) and mends spelling and misheard
  /// words, with the user's API key.
  gemini,
}

/// How Gemini captions a channel.
enum EngineMode {
  /// Accurate (default): words appear as they are spoken (Gemini Live),
  /// and every finished line is checked again with the strongest model
  /// that is free, from its audio.
  auto,

  /// Live text only: fastest, uses the fewest requests.
  live,

  /// Clips only: each 2-6 s of speech goes to the strongest free model;
  /// text comes 2-8 s late, but every line is from the strong model.
  clips,
}

/// Which channels get their lines checked (in [EngineMode.auto]).
enum CheckScope {
  /// Every channel being captioned; the one being heard goes first.
  all,

  /// Only the channel being heard (saves requests for long monitoring).
  heard,
}

/// What the engine needs to know about a channel.
class CaptionTarget {
  const CaptionTarget({
    required this.id,
    required this.name,
    required this.urls,
    this.langs = const [],
    this.isRadio = false,
  });

  final String id;
  final String name;

  /// Stream URLs to try in order.
  final List<String> urls;

  /// ISO 639-1 codes of the channel's languages ("ps", "fa", "en").
  final List<String> langs;
  final bool isRadio;

  /// A Pashto or Dari channel (or one with no languages listed: the app's
  /// catalogue is Afghan).
  bool get afghan => langs.isEmpty || langs.contains('ps') || langs.contains('fa');

  /// English is spoken here (or nothing is known), so Latin words are
  /// normal; on a Pashto or Dari only channel mostly-Latin text is junk.
  bool get latinOk => !afghan || langs.contains('en');

  CaptionTarget copyWithUrls(List<String> urls) =>
      CaptionTarget(id: id, name: name, urls: urls, langs: langs, isRadio: isRadio);
}

class EngineSettings {
  const EngineSettings({
    required this.apiKey,
    this.writer = CaptionWriter.gemini,
    this.server = '',
    this.serverToken = '',
    this.textModel = TextModel.none,
    this.mode = EngineMode.auto,
    this.check = CheckScope.all,
    this.skipSongs = false,
  });

  final CaptionWriter writer;

  /// Corrects what [CaptionWriter.sammaa] wrote.
  final TextModel textModel;

  /// Of Gemini.
  final String apiKey;

  /// The address of our own model, and its token.
  final String server;
  final String serverToken;
  final EngineMode mode;
  final CheckScope check;

  /// Songs and music are not sent (speech over music still is).
  final bool skipSongs;

  /// Captions can start.
  bool get ready => (writer == CaptionWriter.gemini ? apiKey : server).isNotEmpty;

  /// Everything is heard a second time.
  bool get checks => writer == CaptionWriter.gemini && mode == EngineMode.auto && apiKey.isNotEmpty;

  /// The text of our own model is corrected.
  bool get proofreads => writer == CaptionWriter.sammaa && textModel == TextModel.gemini && apiKey.isNotEmpty;

  /// How far behind the newest sound a player should be, in seconds, so that
  /// the best text is ready before it is heard; null: nothing is gained.
  double? get lead => checks
      ? SecondEar.lead
      : writer == CaptionWriter.sammaa && ready
          ? ClipCutter.lead
          : null;
}

/// The engine kind [s] picks for [t].
EngineMode engineFor(CaptionTarget t, EngineSettings s) =>
    s.writer == CaptionWriter.sammaa || s.mode == EngineMode.clips ? EngineMode.clips : EngineMode.live;

/// The model router of the key in [s] (one per key, shared by channels).
ModelRouter routerFor(EngineSettings s) => ModelRouter.forKey(s.apiKey);

CaptionEngine buildEngine(CaptionTarget t, EngineSettings s) {
  if (s.writer == CaptionWriter.sammaa) {
    return SammaaEngine(
      SammaaServer(s.server, token: s.serverToken),
      langs: sammaaLanguages(t.langs),
      afghan: t.afghan,
      skipSongs: s.skipSongs,
    );
  }
  final router = routerFor(s);
  unawaited(router.discover());
  if (engineFor(t, s) == EngineMode.live) {
    // No customVocabulary: in tests a list of 55 short terms (340
    // characters) made the server send interim text but never a final,
    // without any error, while 54 of them worked. The model writes Afghan
    // names well without one.
    return GeminiLiveEngine(GeminiLiveConfig(
      apiKey: s.apiKey,
      router: router,
      languageCodes: liveLanguageCodes(t.langs),
      afghan: t.afghan,
      latinOk: t.latinOk,
      refined: s.mode == EngineMode.auto && s.check == CheckScope.all,
      transcribeMusic: !s.skipSongs,
    ));
  }
  return GeminiChunkEngine(GeminiChunkConfig(
    apiKey: s.apiKey,
    router: router,
    channelName: t.name,
    languages: t.langs.map(languageName).toList(),
    afghan: t.afghan,
    latinOk: t.latinOk,
    transcribeMusic: !s.skipSongs,
  ));
}

/// The correction pass for [t], or null when lines are not checked.
Refiner? buildRefiner(CaptionTarget t, EngineSettings s, RefineResult onResult, {bool heard = false}) {
  if (!s.checks && !s.proofreads) return null;
  if (s.proofreads) unawaited(routerFor(s).discover());
  return Refiner(
    router: routerFor(s),
    textOnly: s.proofreads,
    onResult: onResult,
    channel: t.name,
    languages: t.langs.map(languageName).toList(),
    afghan: t.afghan,
    latinOk: t.latinOk,
    watched: heard,
  );
}

/// The second ear for [t], or null when only live text is wanted.
SecondEar? buildSecondEar(CaptionTarget t, EngineSettings s, RecentAudio recent,
    {required void Function(Hearing) onHeard,
    required void Function(int from, int to) onMissed,
    required List<({String text, int from, int to})> Function(int from, int to) first,
    bool heard = false}) {
  if (!s.checks) return null;
  return SecondEar(
    router: routerFor(s),
    recent: recent,
    onHeard: onHeard,
    onMissed: onMissed,
    first: first,
    languageCodes: liveLanguageCodes(t.langs),
    afghan: t.afghan,
    latinOk: t.latinOk,
    watched: heard,
    transcribeMusic: !s.skipSongs,
  );
}

/// The check of whole passages for [t], or null when lines are not checked.
PassageChecker? buildPassage(CaptionTarget t, EngineSettings s, PassageAudio audio, PassageResult onResult) {
  if (!s.checks) return null;
  return PassageChecker(
    router: routerFor(s),
    audio: audio,
    onResult: onResult,
    channel: t.name,
    languages: t.langs.map(languageName).toList(),
    afghan: t.afghan,
    latinOk: t.latinOk,
  );
}

/// The language hint for Gemini Live. Pashto and Dari go together:
/// Afghan channels switch between them, and in December 2026 the model
/// without a hint took Pashto for Urdu or Hindi and sent no final text
/// (or a few words of it), while with "ps-AF, fa-AF" every turn came back
/// whole within a second. English must not be added: with it the model
/// sent nothing at all.
List<String> liveLanguageCodes(List<String> langs) {
  if (langs.isEmpty || langs.contains('ps') || langs.contains('fa')) return const ['ps-AF', 'fa-AF'];
  if (langs.length != 1) return const [];
  return switch (langs.first) {
    'en' => const ['en-US'],
    'ar' => const ['ar-SA'],
    'ur' => const ['ur-PK'],
    'uz' => const ['uz-UZ'],
    _ => const [],
  };
}

/// The languages our own model may write on a channel: all it knows, because
/// it tells them apart by itself, clip by clip. A Pashto station also has
/// guests and reports in Dari, Arabic and English. Empty: a channel in none of
/// its languages.
List<String> sammaaLanguages(List<String> langs) =>
    langs.isEmpty || langs.any(_sammaaKnows.contains) ? _sammaaKnows : const [];

const _sammaaKnows = ['ps', 'fa', 'ar', 'en'];

String languageName(String code) => switch (code) {
      'ps' => 'Pashto',
      'fa' => 'Dari (Afghan Persian)',
      'en' => 'English',
      'ar' => 'Arabic',
      'ur' => 'Urdu',
      'uz' => 'Uzbek',
      'tk' => 'Turkmen',
      _ => code,
    };

/// Place names and terms that general models often misspell. Spoken
/// names of people change too often to keep in the app.
const afghanVocabulary = [
  'افغانستان', 'کابل', 'کندهار', 'هرات', 'مزار شریف', 'ننګرهار', 'جلال‌آباد',
  'هلمند', 'لشکرګاه', 'کندز', 'بلخ', 'بدخشان', 'غزني', 'پکتیا', 'خوست',
  'پکتیکا', 'لوګر', 'وردګ', 'میدان وردګ', 'پروان', 'کاپیسا', 'پنجشیر',
  'بغلان', 'سمنګان', 'جوزجان', 'فاریاب', 'سرپل', 'بادغیس', 'غور', 'فراه',
  'نیمروز', 'زابل', 'ارزګان', 'دایکندي', 'بامیان', 'کونړ', 'نورستان',
  'لغمان', 'تخار', 'اسلامي امارت', 'ملګري ملتونه', 'طلوع نیوز', 'شمشاد',
  'لمر', 'آریانا', 'افغانستان انټرنشنل', 'بي بي سي', 'امریکا غږ',
  'Kabul', 'Kandahar', 'Herat', 'Taliban', 'TOLOnews', 'Shamshad',
];

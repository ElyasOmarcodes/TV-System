import 'engines/engine.dart';
import 'engines/gemini_chunk.dart';
import 'engines/gemini_live.dart';

/// Which engine captions a channel.
enum EngineMode {
  /// Pashto channels: clips; other languages: streaming.
  auto,

  /// Gemini Transcribe Live: fastest (about 1 s), 88 languages, not Pashto.
  live,

  /// Clips to a general Gemini model: 3-6 s, understands Pashto.
  clips,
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

  CaptionTarget copyWithUrls(List<String> urls) =>
      CaptionTarget(id: id, name: name, urls: urls, langs: langs, isRadio: isRadio);
}

class EngineSettings {
  const EngineSettings({
    required this.apiKey,
    this.mode = EngineMode.auto,
    this.liveModel = 'gemini-transcribe-live-1',
    this.clipModel = 'gemini-3.5-flash-lite',
    this.transcribeMusic = false,
  });

  final String apiKey;
  final EngineMode mode;
  final String liveModel;
  final String clipModel;
  final bool transcribeMusic;
}

/// The engine kind [s] picks for [t].
EngineMode engineFor(CaptionTarget t, EngineSettings s) {
  if (s.mode != EngineMode.auto) return s.mode;
  // Gemini Transcribe Live does not list Pashto; general models know it.
  return t.langs.contains('ps') || t.langs.isEmpty ? EngineMode.clips : EngineMode.live;
}

CaptionEngine buildEngine(CaptionTarget t, EngineSettings s) {
  final vocab = [t.name, ...afghanVocabulary];
  if (engineFor(t, s) == EngineMode.live) {
    return GeminiLiveEngine(GeminiLiveConfig(
      apiKey: s.apiKey,
      model: s.liveModel,
      languageCodes: liveLanguageCodes(t.langs),
      vocabulary: vocab,
    ));
  }
  return GeminiChunkEngine(GeminiChunkConfig(
    apiKey: s.apiKey,
    model: s.clipModel,
    channelName: t.name,
    languages: t.langs.map(languageName).toList(),
    vocabulary: vocab,
    transcribeMusic: s.transcribeMusic,
  ));
}

/// One known language helps accuracy; several, or Pashto, are left to
/// the model's detection.
List<String> liveLanguageCodes(List<String> langs) {
  if (langs.length != 1) return const [];
  return switch (langs.first) {
    'fa' => const ['fa-IR'],
    'en' => const ['en-US'],
    'ar' => const ['ar-EG'],
    'ur' => const ['ur-PK'],
    'uz' => const ['uz-UZ'],
    _ => const [],
  };
}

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

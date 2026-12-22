import 'rule.dart';

/// Ready-made rules, by subject. The user picks one or several and may
/// change everything in them.
class TemplateGroup {
  const TemplateGroup(this.name, this.icon, this.rules);
  final String name;
  final String icon;
  final List<Rule> rules;
}

Rule _r(
  String id,
  String name,
  String icon, {
  List<String> words = const [],
  String topic = '',
  Set<Mood> moods = const {},
  Set<SoundEvent> sounds = const {},
  int seconds = 5,
  Severity severity = Severity.warning,
  JoinMode join = JoinMode.any,
  Evidence evidence = Evidence.audio,
  int quiet = 60,
}) =>
    Rule(
      id: id,
      template: id,
      name: name,
      icon: icon,
      words: words,
      topic: topic,
      moods: moods,
      sounds: sounds,
      soundSeconds: seconds,
      severity: severity,
      join: join,
      evidence: evidence,
      quiet: quiet,
    );

final ruleTemplates = <TemplateGroup>[
  TemplateGroup('د خبرو احساس', 'mood', [
    _r('angry', 'د قهر خبرې', 'angry', moods: {Mood.angry}),
    _r('happy', 'خوشحاله خبرې', 'happy', moods: {Mood.happy}, severity: Severity.info),
    _r('sad', 'غمجنې خبرې', 'sad', moods: {Mood.sad}),
    _r('afraid', 'وېره او اندېښنه', 'afraid', moods: {Mood.afraid}),
    _r('insult', 'سپکاوی او بدې ردې', 'insult', moods: {Mood.insulting}, severity: Severity.urgent),
    _r('threat', 'ګواښونه', 'threat', moods: {Mood.threatening}, severity: Severity.urgent),
    _r('mock', 'ملنډې او طنز', 'mock', moods: {Mood.mocking}, severity: Severity.info),
    _r('excited', 'هیجان او چیغې', 'excited', moods: {Mood.excited}, severity: Severity.info),
    _r('quarrel', 'د مېلمنو جنجال', 'quarrel',
        topic: 'مېلمانه یا کوربه یو له بل سره سخت بحث یا جنجال کوي او د یو بل خبرې پرې کوي'),
  ]),
  TemplateGroup('بېړني حالات', 'emergency', [
    _r('breaking', 'بېړني خبرونه', 'breaking',
        words: ['بېړني خبرونه', 'بېړنی خبر', 'تازه خبر', 'خبر فوری', 'خبر عاجل', 'همدا اوس راپور راغلی'], severity: Severity.urgent),
    _r('blast', 'چاودنه او برید', 'blast',
        words: ['چاودنه', 'انتحاري', 'برید', 'بمي چاودنه', 'انفجار', 'حمله انتحاری', 'ډزې'],
        topic: 'د وسله‌وال برید، چاودنې یا ډزو خبر چې نوی پېښ شوی وي',
        severity: Severity.urgent),
    _r('casualties', 'وژل شوي او ټپیان', 'casualties',
        words: ['ووژل شول', 'وژل شوي', 'ټپیان', 'کشته شدند', 'زخمی شدند', 'مرګ ژوبله'], severity: Severity.urgent),
    _r('quake', 'زلزله', 'quake', words: ['زلزله', 'زمین لرزه', 'رېښتر'], severity: Severity.urgent),
    _r('flood', 'سیلاب', 'flood', words: ['سیلاب', 'سېلاب', 'سېلابونه', 'سیلابها'], severity: Severity.urgent),
    _r('accident', 'ترافیکي پېښه', 'accident',
        words: ['ترافیکي پېښه', 'حادثه ترافیکی', 'موټر چپه', 'ټکر'], topic: 'د ترافیکي یا هوايي پېښې خبر'),
    _r('fire', 'اور لګېدنه', 'fire', words: ['اور لګېدلی', 'اور واخیست', 'آتش سوزی', 'اور لګېدنه']),
    _r('missing', 'ورک شوي کسان', 'missing', topic: 'د ورک شوي کس یا ماشوم اعلان، یا د موندلو غوښتنه'),
  ]),
  TemplateGroup('سیاست او حکومت', 'politics', [
    _r('officials', 'د چارواکو څرګندونې', 'officials',
        topic: 'د حکومت وزیر، ویاند یا لوړپوړی چارواکی رسمي څرګندونه یا پرېکړه اعلانوي'),
    _r('decree', 'فرمان او نوی قانون', 'decree', words: ['فرمان', 'نوی قانون', 'مقرره', 'قانون جدید'], topic: 'نوی فرمان، قانون، بندیز یا پالیسي'),
    _r('criticism', 'پر حکومت نیوکه', 'criticism', topic: 'پر حکومت یا چارواکو نیوکه یا شکایت'),
    _r('appointments', 'ګمارنې او ګوښه کول', 'appointments', topic: 'د چارواکو نوې ګمارنې، بدلون یا ګوښه کول'),
    _r('foreign', 'له نړۍ سره اړیکې', 'foreign', topic: 'د افغانستان بهرنۍ اړیکې، سفرونه، تړونونه یا د نورو هېوادونو دریځ'),
    _r('pakistan', 'پاکستان او پوله', 'border',
        words: ['پاکستان', 'ډیورنډ', 'تورخم', 'سپین بولدک', 'دیورند'], topic: 'له پاکستان سره پوله، نښتې یا سیاسي ستونزې', quiet: 180),
    _r('iran', 'ایران', 'border', words: ['ایران', 'تهران', 'هلمند سیند', 'حقابه'], quiet: 180),
    _r('america', 'امریکا', 'foreign', words: ['امریکا', 'آمریکا', 'واشنګټن', 'ټرمپ'], quiet: 180),
    _r('un', 'ملګري ملتونه', 'foreign', words: ['ملګري ملتونه', 'ملګرو ملتونو', 'سازمان ملل', 'یوناما']),
    _r('human-rights', 'بشري حقونه', 'justice', words: ['بشري حقونه', 'حقوق بشر'], topic: 'بشري حقونه، نیونې یا شکنجه'),
    _r('protest', 'لاریون او اعتصاب', 'protest', words: ['لاریون', 'مظاهره', 'تظاهرات', 'اعتصاب', 'اعتراض']),
  ]),
  TemplateGroup('اقتصاد او خدمات', 'economy', [
    _r('currency', 'د افغانۍ او ډالر بیه', 'currency', words: ['د ډالر بیه', 'نرخ دالر', 'اسعارو', 'سرای شهزاده', 'یو ډالر'], topic: 'د افغانۍ او بهرنیو اسعارو بیه'),
    _r('prices', 'ګراني او بیې', 'prices', topic: 'د خوراکي توکو، تېلو یا ګاز د بیو لوړېدل یا ټیټېدل'),
    _r('power', 'برېښنا او اوبه', 'power', words: ['برېښنا', 'بریښنا', 'برق', 'برشنا'], topic: 'د برېښنا یا اوبو پرې کېدل یا نوې پروژې', quiet: 180),
    _r('trade', 'سوداګري او صادرات', 'trade', words: ['صادرات', 'واردات', 'سوداګري', 'تجارت', 'ترانزیت'], quiet: 180),
    _r('mines', 'کانونه او پروژې', 'mines', topic: 'کانونه، سړکونه، بندونه یا لویې پرمختیايي پروژې'),
    _r('jobs', 'کارونه او بې‌کاري', 'jobs', topic: 'کار، بې‌کاري، معاشونه یا د کار اعلان'),
    _r('aid', 'مرستې او فقر', 'aid', topic: 'بشري مرستې، لوږه یا فقر'),
    _r('farming', 'کرنه او مالداري', 'farming', topic: 'کرنه، بڼوالي، وچکالي یا مالداري'),
  ]),
  TemplateGroup('ټولنه', 'society', [
    _r('education', 'زده کړې او ښوونځي', 'education', topic: 'ښوونځي، پوهنتونونه، ازموینې یا د کانکور خبر'),
    _r('girls-school', 'د نجونو زده کړې', 'education', topic: 'د نجونو او ښځو زده کړې یا کار', severity: Severity.warning),
    _r('women', 'ښځې', 'women', topic: 'د ښځو حقونه، ژوند یا ستونزې'),
    _r('health', 'روغتیا', 'health', topic: 'روغتیا، روغتونونه، درمل یا ډاکټران'),
    _r('disease', 'ناروغي خپرېدل', 'disease', words: ['پولیو', 'ویروس', 'وبا', 'کولرا', 'کرونا'], topic: 'د ساري ناروغۍ خپرېدل', severity: Severity.urgent),
    _r('refugees', 'کډوال او ایستل', 'refugees', words: ['کډوال', 'مهاجرین', 'مهاجرو', 'اخراج', 'بېرته راستنېدونکي'], topic: 'کډوال، ایستل یا بېرته راستنېدل'),
    _r('drugs', 'مخدره مواد', 'drugs', words: ['مخدره مواد', 'مواد مخدر', 'کوکنار', 'تریاک', 'هیروین']),
    _r('crime', 'جرمونه او نیونې', 'crime', topic: 'غلا، وژنه، تښتونه، فساد یا د جرم په تور نیونه'),
    _r('weather', 'هوا', 'weather', topic: 'د هوا وړاندوینه، واوره، باران یا توپان', severity: Severity.info),
    _r('religion', 'دیني لارښوونې', 'religion', topic: 'دیني وعظ، فتوا، حدیث یا د قرآن تفسیر', severity: Severity.info),
  ]),
  TemplateGroup('ورزش او کلتور', 'sport', [
    _r('cricket', 'کرېکټ', 'cricket', words: ['کرېکټ', 'کریکټ', 'کرکت', 'راشد خان', 'ملي لوبډله'], severity: Severity.info, quiet: 180),
    _r('football', 'فوټبال', 'football', words: ['فوټبال', 'فوتبال'], severity: Severity.info, quiet: 180),
    _r('victory', 'د لوبې پایله', 'victory', topic: 'د ورزشي سیالۍ پایله: څوک وګټله او څوک بایلوده', severity: Severity.info),
    _r('poetry', 'شعر او ادب', 'poetry', topic: 'شعر ویل کېږي یا ادبي بحث دی', severity: Severity.info),
    _r('history', 'تاریخ او کلتور', 'history', topic: 'تاریخ، لرغوني ځایونه یا کلتوري دودونه', severity: Severity.info),
    _r('technology', 'ټکنالوژي', 'technology', topic: 'ټکنالوژي، انټرنېټ، ټلیفون یا مصنوعي ځیرکتیا', severity: Severity.info),
  ]),
  TemplateGroup('غږیزې پېښې', 'sound', [
    _r('phone-call', 'ټلیفوني اړیکه', 'phone', sounds: {SoundEvent.phone}, seconds: 4, severity: Severity.info),
    _r('music', 'موسیقي یا سندره', 'music', sounds: {SoundEvent.music}, seconds: 10, severity: Severity.info, quiet: 120),
    _r('music-bed', 'خبرې د موسیقۍ سره', 'bed', sounds: {SoundEvent.bed}, seconds: 10, severity: Severity.info, quiet: 120),
    _r('silence', 'سټیشن چوپ شو', 'silence', sounds: {SoundEvent.silence}, seconds: 15, evidence: Evidence.text),
    _r('angry-caller', 'قهرجن زنګ وهونکی', 'angry',
        sounds: {SoundEvent.phone}, moods: {Mood.angry}, join: JoinMode.all, severity: Severity.urgent),
    _r('caller-complaint', 'د زنګ وهونکي شکایت', 'complaint',
        sounds: {SoundEvent.phone}, topic: 'اورېدونکی د یوې ستونزې یا ادارې شکایت کوي', join: JoinMode.all),
  ]),
  TemplateGroup('خپرونې او اعلانونه', 'program', [
    _r('news-start', 'خبرونه پیل شول', 'news', topic: 'د خبرونو خپرونه پیلېږي یا د خبرونو سرټکي لوستل کېږي', severity: Severity.info),
    _r('advert', 'سوداګریز اعلان', 'advert', topic: 'د یو شرکت، توکي یا خدمت سوداګریز اعلان', severity: Severity.info, quiet: 180),
    _r('number', 'د اړیکې شمېره', 'number', topic: 'د ټلیفون یا واټساپ شمېره، یا د اړیکې پته ویل کېږي', severity: Severity.info),
    _r('interview', 'ځانګړې مرکه', 'interview', topic: 'له یو پېژندل شوي کس سره مرکه پیلېږي', severity: Severity.info),
    _r('false-claim', 'شکمن خبر', 'doubt', topic: 'ویناوال داسې ادعا کوي چې سرچینه یې نه ده څرګنده، یا وايي چې خبر تایید شوی نه دی'),
  ]),
];

/// Every template, by id.
final templateById = {for (final g in ruleTemplates) for (final r in g.rules) r.id: r};

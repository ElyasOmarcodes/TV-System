# د غږلیک بنسټ — Ghaglik architecture

> پښتو لومړی، English below.

## ۱. هدف

افغان تلویزیونونه او راډیوګانې ژوندی وګورئ او واورئ. چې څه ویل کېږي، په همغه شېبه
یې **کلمه په کلمه ژوندی متن** ولولئ. دا یوازې یو چینل نه دی: څو چینلونه په یو وخت.

- **اصلي اپ:** Windows. Android د ازموینې لپاره دی. دواړه له یوه کوډ جوړېږي.
- **ویب:** یوازې د بڼې ښودنه ده. براوزر د جریان غږ نه شي اخیستلای.

## ۲. نقشه: له ۰ تر ۱۰۰

| پړاو | څه | حالت |
|---|---|---|
| ۰–۱۰ | څېړنه: د افغان چینلونو جریانونه، ژوندي کپشن سیستمونه، Gemini | ✅ |
| ۱۰–۲۵ | د چینلونو لېست د ډېټا په بڼه، چې له انټرنېټه نوی کېږي. هر چینل څو سرچینې لري، او که یوه خرابه شي، بله پخپله چلېږي | ✅ |
| ۲۵–۵۰ | د کپشن انجن: غږ اخیستل، تحلیل، ټوټه کول، دوه Gemini انجنونه، د متن جوړول، ۴ چینلونه | ✅ ۶۷ ازموینې |
| ۵۰–۶۵ | سپک اپ: درې پاڼې، چټک حالت، د کپشن پاڼې، د کیلي ځای او ازموینه | ✅ |
| ۶۵–۷۵ | د یوې ریښتینې کیلي سره ازموینه؛ د ټوټو، پرامپټ، حدونو او ځنډ سمول | ✅ څلور چینلونه په یو وخت، شاوخوا ۰.۶ ث |
| ۷۵–۸۵ | **د کپشن سرور:** همدا انجن (`dart compile exe`) هر چینل یو ځل په سرور کې متن کوي او ټولو کاروونکو ته یې لېږي. په اپ کې کیلي ته اړتیا نه پاتې کېږي (ephemeral tokens) | راتلونکی |
| ۸۵–۹۵ | **خپل پښتو ماډل:** omniASR-CTC د پښتو پر غږ روزل کېږي، او په همدې انجن کې د یوه بل «engine» په توګه نښلي: [its own branch](https://github.com/ElyasOmarcodes/TV-System/tree/claude/keen-planck-3471lt) | کوډ او ډیټا چمتو؛ په GPU روزل پاتې |
| ۹۵–۱۰۰ | ژباړه، په ټولو لیکنو کې لټون، د کلیدي کلمو خبرتیا، د کیفیت اندازه (Ofcom ډوله) | راتلونکی |

## ۳. ولې Dart؟ (پرېکړه)

**Dart پاتې شو.** پایتون اوس اړین نه دی:

1. **یو کوډ:** Windows او Android دواړه له یوه کوډ جوړېږي، په ګډون د کپشن انجن.
2. **هماغه غږیز انجن:** پلېیر (media_kit) libmpv کاروي. د کپشن لپاره همدا libmpv
   د `dart:ffi` له لارې دوهم ځل، بې غږه، خلاصېږي. نو اپ ته هېڅ نوی کتابتون نه
   ورزیاتېږي.
3. **موازي کار:** هر چینل خپل isolate لري، نو د UI تار هېڅکله نه بندېږي.
4. **اندازه شوی ګړندیتوب:** ۳ ژوندۍ راډیوګانې په یو وخت، د غږ له تحلیل سره، د یوې
   CPU هستې **۳.۶٪** او **۱۴۴ MB** حافظه کاروي (AOT، Linux، ۲۰۲۶ دسمبر).
5. **سرور ته چمتو:** `lib/captions/` هېڅ Flutter نه کاروي. همدا کوډ سبا د سرور
   پروګرام کېدای شي.

پایتون یوازې هغه وخت ګټور دی چې خپل پښتو ماډل په GPU وروزو (۸۵–۹۵). هغه به هم
د همدې انجن د یوه «engine» په بڼه وي.

## ۴. د کپشن لار

```
د جریان پته (m3u8، mp3، aac)
   │
   ▼
┌──────────────────────────────┐  هر چینل خپل isolate
│ غږ اخیستل: بې غږه libmpv      │  ao=pcm → FIFO (Android/Linux)
│ 16 kHz، مونو، 16-bit         │         یا named pipe (Windows)
└──────────────┬───────────────┘
               ▼ ۱۰۰ ms ټوټې
┌──────────────────────────────┐
│ همغږي (jitter buffer)        │  اورېدل کېدونکی چینل له پلېیر سره
│                              │  یو ځای، نور ژر تر ژره
└──────────────┬───────────────┘
               ▼
┌──────────────────────────────┐
│ تحلیل: خبرې / موسیقي /       │  dBstd + low-energy ratio
│ تلیفون / چوپتیا؛ VAD          │  ۶۰ ث غږ په ۲۶ ms کې
└──────────────┬───────────────┘
        ┌──────┴────────┐
        ▼               ▼
┌────────────────┐ ┌─────────────────────────┐
│ Gemini Live    │ │ کلپونه: په وقفو پرې کول  │
│ WebSocket      │ │ ۱.۶–۶.۵ ث → WAV →        │
│ اپ ټوټې پرې کوي│ │ generateContent          │
│ ~۰.۶ ث         │ │ ۲–۸ ث، یو انتخاب         │
└───────┬────────┘ └────────────┬────────────┘
        └──────────┬────────────┘
                   ▼
┌──────────────────────────────┐
│ د متن جوړول: کرښې، غلط متن   │  ♪ موسیقي، 📞 تلیفون
│ لرې کول، تکرار پرې کول        │
└──────────────┬───────────────┘
               ▼
        UI  +  د متن فایل (هره ورځ، هر چینل)
```

| فایل | دنده |
|---|---|
| `lib/captions/capture/` | libmpv FFI، FIFO او named pipe، د غږ اخیستلو isolate |
| `lib/captions/dsp/analyzer.dart` | د صحنې پېژندل او VAD |
| `lib/captions/dsp/segmenter.dart` | خبرې په وقفو پرې کوي، WAV جوړوي |
| `lib/captions/engines/gemini_live.dart` | Gemini Transcribe Live (WebSocket) |
| `lib/captions/engines/gemini_chunk.dart` | Gemini clips (`generateContent`) |
| `lib/captions/engines/sammaa.dart` | زموږ خپل موډل، سمّاع، کلپ په کلپ |
| `lib/captions/engines/sammaa_server.dart` | د هغه سرور (Hugging Face Space) ته غوښتنې |
| `lib/captions/dsp/clip_cutter.dart` | د سمّاع لپاره غږ په تر ټولو غلي شېبه کې پرې کوي |
| `lib/captions/assembler.dart` | کرښې، فلټرونه، نښې |
| `lib/captions/session.dart` | د یوه چینل ټوله لار |
| `lib/captions/hub.dart` | تر ۴ چینلونو، یو یې اورېدل کېږي |
| `tool/caption_probe.dart` | له ترمینل څخه څو ژوندي چینلونه ازمويي |

## ۵. څو چینلونه په یو وخت

- هر چینل خپله «ناسته» (session) لري: خپل غږ اخیستونکی، تحلیل، انجن او متن.
- **څلور چینلونه:** د موبایل انټرنېټ، CPU او د Gemini وړیا حد په پام کې دي.
- یو چینل اورېدل کېږي. د هغه غږ له پلېیر سره همغږی ورکول کېږي. نور یوازې لوستل کېږي.
- ازموینه د ریښتینې کیلي سره: څلور چینلونه په یو وخت (دوه پښتو، دوه دري). ټولې
  خبرې راغلې، او هره ټوټه شاوخوا ۰.۶ ثانیې وروسته سمه شوه (۱۲ برخه).

## ۶. د غږ حالتونه

| حالت | څنګه پېژندل کېږي | څه کېږي |
|---|---|---|
| ستوډیو او راپور | د غږ لوړتیا ډېره بدلېږي (dBstd ۸–۱۴) | عادي کپشن |
| **د موبایل یا تلیفون زنګ** | د همغه چینل له خپل غږ سره پرتله، لوړې (> ۳.۶ kHz) او ټیټې (< ۲۵۰ Hz) څپې ورکېږي، لږ تر لږه ۳ ثانیې | 📞 نښه. انجن ته ویل کېږي چې دا تلیفون دی |
| **موسیقي او سندرې** | ثابت غږ، لږې وقفې (dBstd ~۴) | ♪ نښه. هېڅ انجن ته نه لېږل کېږي (Live ته ټوټه نه پرانیستل کېږي) |
| خبرې د موسیقۍ پر سر | د کلپ خپل نمره (speech score) | لېږل کېږي: یوازې ښکاره موسیقي پرېښودل کېږي |
| چوپتیا | لوړتیا < −۵۰ dBFS | هېڅ نه لېږل کېږي. Live ته هر ۱۵ ثانیې یوه ۱۰۰ ms ټوټه ځي، چې ناسته خلاصه پاتې شي |
| هغه سټیشن چې ټول غږ یې تنګ (narrowband) دی | د چینل اساس هم تنګ وي | تلیفون نه ګڼل کېږي |
| پښتو | — | Gemini Live، ژبه پخپله پېژني (په ریښتیني غږ ازمویل شوې) |
| دري | — | Gemini Live، ژبه پخپله پېژني: افغان چینلونه پښتو او دري سره ګډوي |
| ګډې ژبې | — | ژبه پخپله پېژندل کېږي |

حدونه په ریښتیني غږ ازمول شوي دي: RTA، ترنم، شریعت غږ، افغانستان انټرنشنل، RTA
خبرونه، او د ffmpeg په مرسته جوړ شوی تلیفوني غږ.

## ۷. لږ ځنډ (latency): چلونه

1. **مخکې اخیستل:** HLS پلېیر د ژوندي جریان له پای څخه درې ټوټې شاته پیلېږي. د غږ
   اخیستونکی له همغه ځایه پیلېږي، خو ژر مخکې ځي. نو انجن ته غږ لږ مخکې ورکول کېږي
   (Live ته ۰.۳ ث، کلپونو ته ۲ ث). په دې توګه متن له اورېدلو سره نږدې یو ځای راځي.
2. **interim متن:** Gemini Live د خبرو په منځ کې اټکلي متن ورکوي، او بیا یې سموي.
3. **د خبرو ټوټې اپ پخپله پرې کوي** (`activityStart` / `activityEnd`). د سرور خپله
   وقفه-پېژندنه روان ویناوال نه پرې کوي: په یوه ازموینه کې ۴۰ ثانیې خبرې یو ځای، یوه
   اوږده پاراګراف راغله. اپ هره ټوټه له ۳ ثانیو وروسته په ۲۵۰ ms وقفه کې پرې کوي (تر
   ټولو اوږده ۱۴ ث)، او وروستی متن ۰.۳–۰.۷ ثانیې وروسته راځي.
   تر هغه چې سرور ټوټه پای ته ورسوي (`generationComplete`)، نوی غږ ساتل کېږي، او بیا
   له نوې ټوټې سره لېږل کېږي. که داسې نه وای، هره دویمه ټوټه ورکېده (ازمویل شوي).
4. **کلپونه (یو انتخاب):** په طبیعي وقفو پرې کېږي (≥ ۳۰۰ ms)، دوه غوښتنې په یو وخت،
   او ځوابونه بیا هم په خپل ترتیب ښودل کېږي. Gemini 3 ته «لږ فکر» (`minimal`) ویل
   کېږي: ۶ ثانیې → ۰.۴ ثانیې.
5. **له ۱۰ دقیقو مخکې نوې ناسته:** نوې ناسته لومړی جوړېږي، او بیا د دوو ټوټو تر
   منځ کار ورته اوړي، نو کلمه نه پرې کېږي.
6. **بیا نښلېدل:** تر ۱۵ ثانیو غږ ساتل کېږي، او له نښلېدو وروسته لېږل کېږي. هغه
   ټوټه چې ځواب یې نه و راغلی، بیا لېږل کېږي.

اندازه: هره کرښه خپل ځنډ لري (د خبرو له پای څخه تر متن پورې). د سر په برخه کې
«ځنډ» د وروستیو ۲۰ کرښو منځنی ځنډ ښيي.

## ۸. د تلویزیون چلونه: «ټرک» څه دی؟

د Zama کوډ (`github.com/pashtopoetry/Zama`) مو ولوست. هلته کوم پټ چل نشته:

- د تلویزیون ټول چینلونه درې د ازموینې (demo) جریانونه کاروي:
  `test-streams.mux.dev/x36xhzz` (د Big Buck Bunny کارټون، د «RTA پښتو»، «اریانا»
  او نورو په نوم)، د Sintel ډیمو (اوس 404)، او د Akamai د ازموینې جریان (اوس 403).
- درې راډیوګانې (ارمان، ارزو، ملت) یو جریان لري، چې نوم یې «Lofi Music» دی.
- لوګوګانې د Unsplash عکسونه دي. د لیدونکو شمېر او پروګرامونه جوړ شوي دي.
- مدیر نوې پتې ورکولای شي، خو هغه یوازې د مدیر په خپل براوزر (localStorage) کې
  ساتل کېږي. که چا هلته طلوع لیدلی وي، هغه پته مدیر یوازې په خپل براوزر کې ورکړې وه.

نو اصلي چل **د چینلونو ژوندی لېست** دی، او دا اپ اوس همدا کار کوي:

- `catalog/channels.json` په همدې repo کې دی. اپ دا لېست له ځان سره لري، او هر ځل
  چې پیلېږي، نوی لېست له GitHub څخه راوړي.
- که د یوه چینل پته بدله شي، یوازې دا فایل سمېږي. ټول اپونه پخپله نوي کېږي، او نوې
  نسخې ته اړتیا نه وي.
- هر چینل څو سرچینې لري. که یوه ۱۵ ثانیې کار ونه کړي، بله پخپله چلېږي.
- YouTube پلېیر لرې شو. یوازې مستقیم جریانونه (HLS، Icecast) پاتې دي.

**رښتیا:** د طلوع، طلوع نیوز او لمر عامې پتې زموږ د ازموینې له شبکې 404 ورکړ. کېدای شي
په سیمه پورې تړلې وي. د لېست ګټه همدا ده چې یوه کاري پته پیدا شي، نو پرته له نوې
نسخې اضافه کېدای شي.

## ۹. لګښت او حدونه

| انجن | غږ | یو چینل، یو ساعت |
|---|---|---|
| Gemini Transcribe Live | ۲۵ token په ثانیه کې | شاوخوا ۹۰٬۰۰۰ token |
| کلپونه (Flash-Lite) | ۳۲ token په ثانیه کې، یوازې د خبرو برخه | تر ۱۱۵٬۰۰۰ token، او موسیقي نه لېږل کېږي |

- قیمت د Google له اوسني لېست سره سم دی: https://ai.google.dev/gemini-api/docs/pricing
- وړیا کچه (د ریښتینې کیلي سره ولیدل شوه): Flash-Lite هر ماډل په دقیقه کې **۱۵
  غوښتنې** لري، چې ټول چینلونه یې سره وېشي. Live د دقیقې د غوښتنو حد نه لري. د 429
  ځواب وايي څومره انتظار وشي (لکه ۳۶ ث)، او اپ همغومره انتظار کوي.
- وړیا کچه د ازموینې لپاره بسنه کوي. په دې کچه کې Google کېدای شي ډېټا د خپلو
  محصولاتو د ښه کولو لپاره وکاروي.

## ۱۰. محرمیت

- کیلي یوازې په همدې وسیله کې ساتل کېږي (shared_preferences).
- غږ یوازې هغه وخت Google ته ځي چې د یوه چینل ژوندی متن روښانه وي.
- متن د هر چینل او ورځې په فایل کې ساتل کېږي، او بل ځای ته نه ځي.

## ۱۱. پاتې کارونه، په رښتیا

- `customVocabulary`: کله چې لېست له ۵۴ لنډو نومونو (۳۳۹ توري) واوښت، سرور یوازې
  اټکلي متن ورکاوه، وروستی متن یې هېڅ نه ورکاوه، او هېڅ تېروتنه یې نه ښوده. نو اپ اوس
  Live ته هېڅ لېست نه لېږي. دا د Google له خوا ستونزه ښکاري.
- Windows: Named pipe یې په CI کې ازمول کېږي، او اپ هلته جوړېږي. خو mpv چې په
  Windows کې pipe ته لیکي، دا لا په لاس نه دی ازمول شوی.
- Android: APK جوړېږي. د غږ اخیستل په ریښتیني موبایل کې لا نه دي ازمول شوي.
- د موبایل پرده چې بنده شي، Android کېدای شي شبکه ودروي. د اوږدې څارنې لپاره به
  foreground service ته اړتیا وي.
- د طلوع نیوز اوسنی لینک 404 ورکوي (۲۰۲۶-۱۲-۲۲). نوی لینک ته اړتیا ده.
- کمزوري ماډلونه ځینې املا تېروتنې پاتې کوي (لکه «څان» د «ځان» پر ځای). قوي
  ماډل دا سموي، خو د ورځې حد یې ژر ختمېږي.

## ۱۲. د ریښتینې کیلي ازموینه (۲۰۲۶-۱۲-۲۲)

څلور ثبت شوي ژوندي چینلونه، هر یو ۶۰ ثانیې، په یو وخت، د اپ په بشپړه لار
(`tool/caption_probe.dart`):

| چینل | ژبه | کرښې | منځنی ځنډ |
|---|---|---|---|
| RTA راډیو | پښتو | ۱۱ | ۰.۶۵ ث |
| تعلیم الاسلام راډیو | پښتو | ۱۳ | ۰.۶۹ ث |
| اصلاح تلویزیون | دري | ۱۱ | ۰.۵۵ ث |
| افغانستان انټرنشنل راډیو | دري | ۱۱ | ۰.۵۹ ث |

بېلګې:
- RTA: «پلار هم مطالعه کړي، زامن هم مطالعه کړي»؛ «چې په افغاني ټولنه کې حاکم دي.
  دغه کله د دې باعث ګرځي.»
- تعلیم الاسلام: «ټول یقیني دي، ټول موجود دي او د الله وعده حق ده.»
- آزادي پښتو، سندره: «نه په غلجي نه دوراني نازېږم، فقط پښتون یمه په دا پوهېږم.»
- بي بي سي، تلیفون: د غور اورېدونکي غږ په 📞 وپېژندل شو.

دوه دقیقې موسیقي، بیا خبرې: د موسیقۍ پر مهال هېڅ متن نه و، ناسته خلاصه پاتې شوه،
او چې خبرې پیل شوې، متن سمدستي راغی.

## ۱۳. اووم پړاو: v0.7 (۲۰۲۶-۱۲-۲۲)

**د جملې په پای کې د متن ورکېدل.**
- لامل: Live ځینې وخت د یوې خبرې وروستی متن نه ورکاوه، یا یې یوازې وروستۍ
  څو کلمې ورکولې. اپ هم دا لنډ متن د اوږد اټکلي متن پر ځای کېښود.
- حل:
  - Live ته ژبې ښودل کېږي (`ps-AF`, `fa-AF`).
  - که وروستی متن رانشي، اټکلی متن له خپل غږ سره ساتل کېږي.
  - که وروستی متن وروسته راشي، یوازې هغه کلمې ورزیاتېږي چې اټکلي متن نه
    درلودې.
- ازموینه: د شریعت غږ ۱۸۰ ثانیې. ۲۹ کرښې راغلې، او هېڅ کرښه ورکه نه شوه.

**سمون (✓).**
- هره کرښه وروسته د خپل غږ سره پرتله کېږي (`lib/captions/engines/refiner.dart`).
- ماډل ته د Live متن د «مسودې» په توګه ورکول کېږي. هغه یې کلمه په کلمه له غږ
  سره پرتله کوي او د پښتو املا تېروتنې سموي، لکه «پټوئی»→«پټوئ»،
  «پوهیږی»→«پوهېږي»، «ډیر»→«ډېر».
- که غږ بله کلمه ونه وايي، کلمه نه بدلوي.
- که ځواب کوډ وي، یا له مسودې ډېر لرې وي، نه منل کېږي.

**د ماډلونو کتار** (`lib/captions/engines/model_router.dart`).
- اپ د کیلي ټول ماډلونه له Google څخه اخلي، او د هغه ترتیب سره یې کاروي چې په
  ریښتیني افغان راډیو کې اندازه شوی.
- هر ماډل خپل حدونه لري:
  - **د دقیقې حد:** اپ یې زده کوي، او یوه دقیقه انتظار کوي.
  - **د ورځې حد:** ماډل د Google تر نوې ورځې (08:00 UTC) پورې دمه کوي.
  - **«په پلان کې نشته»** او **«لرې شوی»:** ماډل نه کارول کېږي.
  - **بوخت (503):** ماډل لږ وخت دمه کوي، او هر ځل یې دمه اوږدېږي.
- تر ټولو ښه چمتو ماډل تل لومړی هڅه کېږي. نو چې د قوي ماډل حد بېرته خلاص شي،
  اپ پخپله بېرته هغه ته ورګرځي.

**جوړ شوي متن.**
- یو ځل Live د پښتو خبرونو پر ځای «Step 1: dp = min cost to reach (i, j)»
  ولیکل.
- اوس کوډ، او په افغان چینلونو کې لاتیني متن، هېڅکله نه ښودل کېږي.
- که په یوه دقیقه کې دوه ځله داسې وشي، نوې ناسته پیلېږي، او هغه خبره بیا
  اورېدل کېږي.

**ګړندی نښلېدل** (`lib/app/player.dart`).
- لامل: mpv په HLS کې تر ټولو لوړ کیفیت غوره کاوه (`hls-bitrate=max`).
- حل:
  - اتومات کیفیت تر ۱٫۳ Mbps پورې جریان اخلي.
  - په ۴۵ ثانیو کې دوه ځله ودرېدو سره، ټیټ کیفیت ته اوړي.
  - راډیو یوازې غږ اخلي (`vid=no`).
  - جریان پخپله بیا نښلي (`reconnect`).
  - که معلومات راځي خو سست وي، اپ نور انتظار کوي، او بلې سرچینې ته نه اوړي.
  - وروستۍ بریالۍ سرچینه لومړی هڅه کېږي.

**څو چینلونه.**
- څلور چینلونه په یو وخت ازمویل شول: درې راډیو او یو تلویزیون، Linux ډیسکټاپ،
  پرته له GPU.
- اپ پخپله د یوه CPU core شاوخوا ۳۶٪ کاروي: main ۱۷٪ او raster ۱۱٪.
- پاتې CPU د سافټویر رنډر (llvmpipe) و. په ریښتیني کمپیوټر کې دا کار GPU کوي.

## ۱۴. اتم پړاو: v0.8

**متن او غږ یو ساعت لري** (`lib/media/`).
- لامل: پخوا لوبغاړي او لیکونکي هر یوه جلا جریان اخیسته. د دواړو ترمنځ واټن
  بدلېده، او اپ د نیولو لپاره جملې غورځولې.
- اوس یوه ریله (`relay_io.dart`) په `127.0.0.1` کې د جریان یوه کاپي اخلي او دواړو
  ته یې ورکوي. لیکونکی مخکې ځي، لوبغاړی څو ثانیې وروسته؛ متن د لوبغاړي له ساعت
  سره ښکاره کېږي (`lib/captions/presenter.dart`).
- اندازه: بشپړ متن د اورېدو نه مخکې چمتو و، منځنی ۳٫۷ ثانیې (تلویزیون) او ۶٫۸
  ثانیې (راډیو).

**د غږ پېژندنه** (`lib/captions/dsp/scene_net.dart`). په جوړ شوي ازمایښتي غږ کې سم
ځوابونه: خبرې ۹۸٪، موسیقي ۹۷٪، ټلیفون ۹۸٪. په ریښتیني خپرونه کې دا شمېرې ټیټې
کېدای شي.

**املا** (`lib/captions/spelling.dart`). د FLEURS پښتو معیار: د کلمو تېروتنه له ۳۴٫۵٪
نه ۳۳٫۲٪ ته راټیټه شوه. لویه برخه یې د قوي ماډل بیا کتنه سموي.

**اصول** (`lib/rules/`). کلمې او غږونه پر وسیله موندل کېږي. موضوع او احساس Gemini په
هره نیمه دقیقه کې یو ځل ارزوي. ویډیو د ریلې له حافظې اخیستل کېږي، بیا نه کوډ
کېږي، او له غږ سره په یوه MP4 کې یو ځای کېږي (`lib/media/mp4.dart`).

**سپکوالی.** یوازې ښکاره پاڼه نوې کېږي، او ټول چینلونه پر یوه ټک رسمېږي
(`lib/ui/listenable.dart`). ۸ چینلونه، پټ مخ: مخکې ۲۸۶٪، اوس ۲۰–۲۸٪ د یوې هستې.

## ۱۵. نهم پړاو: v0.9

**قرآن** (`lib/captions/quran.dart`, `assets/quran.txt`). د تلاوت هره کرښه د قرآن له
ټول متن سره پر وسیله پرتله کېږي (شاوخوا ۲ ملي ثانیې). یوازې ډاډمن مطابقت لیکل کېږي: د
FLEURS په ۲۳۲ عادي جملو کې هېڅ ناسم مطابقت نه و. وروسته آیت مخکې له مخکې پېژندل کېږي.
متن د Tanzil دی، بې بدلونه.

**د اوږدې ټوټې کتنه** (`lib/captions/engines/passage.dart`). پخوا هره کرښه جلا غوښتنه وه
او یوازې خپل لنډ غږ یې درلود. اوس ۲۸ ثانیې (د نه اورېدل کېدونکو چینلونو لپاره ۴۵) له
مخکیني متن، موضوع، نومونو او د پېژندل شویو ویاندونو له غږ سره یو ځای ځي. ځواب هره کرښه
د خبرو، نشید یا تلاوت په توګه نښه کوي او د ویاند شمېره ورکوي. ناسم ځوابونه (ډېر لنډ،
ډېر اوږد، بې‌ربطه) نه منل کېږي. د ورځې د غوښتنو شمېر هم راټیټېږي.

**نشید.** د سندرې پر مهال نامعلومې یوه تر درې کلمو ټوټې نه لیکل کېږي؛ پاتې یې د «نشید»
په بېله بڼه ښکاري.

**Markdown** (`lib/captions/transcript_md.dart`): ویاند، نشید او تلاوت بېل سرلیکونه لري.

**د FM څپه** (`lib/media/fm_dsp.dart`, `fm_receiver.dart`). FM په انټرنېټ کې نشته؛ یا آنلاین
جریان پکار دی، یا د خپرونې په سیمه کې رسیور. اپ د `rtl_tcp` له لارې RTL-SDR اوري، خپله یې
غږ ته اړوي او `fm://105.7` د بل هر جریان په شان چلوي، لیکي او ثبتوي. د ټول بانډ لټون هره
څپه دوه ځله ګوري. تر اوسه یوازې له ازمایښتي رسیور (`tool/fake_rtl_tcp.dart`) سره ازمویل شوی.

**د سټېشن لټون** (`lib/app/station_search.dart`): نوم په څو لاتیني املاوو په radio-browser کې،
یا جریان د راډیو په وېبپاڼه کې.

**بڼه** (`lib/ui/glass.dart`, `theme.dart`). شالید یو ځل رسمېږي؛ کارتونه روڼه ښیښه ده بې له
تتولو؛ تتول یوازې د لاندې بار، سرلیک، پاڼو او خبرتیا لپاره دي.

## ۱۶. v1.1: زموږ خپل موډل، سمّاع

موډل په [خپل جلا برانچ](https://github.com/ElyasOmarcodes/TV-System/tree/claude/keen-planck-3471lt) کې روزل کېږي او ستاسو په خپل Hugging Face Space کې چلېږي. اپ یوازې
د HTTP یوه پته پېژني: `POST /caption` کلپ (FLAC، شاوخوا ۵۵ kbit/s) ورکوي او کلمې له خپلو شېبو سره
بېرته اخلي؛ `GET /about` د سرور چټکتیا وایي. ټوکن (د Read ډول) او پته یوازې په وسیله کې ساتل کېږي.

**کلپ څومره اوږد وي؟** (`lib/captions/dsp/clip_cutter.dart`) موډل ټول کلپ یو ځای اوري، نو اوږد کلپ ښه
لیکل کېږي، خو وخت غواړي. ځکه پلېیر له خپرونې ۳۰ ثانیې وروسته ساتل کېږي، او هر کلپ هومره اوږد وي چې
متن یې د لومړۍ کلمې له اورېدو مخکې راورسېږي. پرېکول تل په تر ټولو غلې شېبه کې کېږي. ازموینه (۶.۵
دقیقې بې‌تیارۍ پښتو خبرې، ۹۶۴ کلمې، موډل لا نه و روزل شوی):

| د اورېدونکي زېرمه | کلپونه (منځنی) | غلطې کلمې |
|---|---|---|
| پخوانی ټوټه کوونکی (۱.۶–۶.۵ ث) | ۳.۶ ث | ۴۲.۵٪ |
| ۵ ث (هغه سټېشن چې زېرمه نه ورکوي) | ۵ ث | ۳۸.۹٪ |
| ۱۴ ث («ژوندۍ خپرونې ته نږدې») | ۶.۵ ث | ۳۶.۷٪ |
| ۳۰ ث (عادي) | ۱۱ ث | ۳۵.۴٪ |

وروسته د اپ د املا لېست (`spelling.dart`) غلطې کلمې له ۳۵.۴٪ نه ۳۱.۸٪ ته راټیټوي. په ژوندي ملي راډیو
او ازادي راډیو کې متن له اورېدو ۵ تر ۹ ثانیې مخکې (منځنی) چمتو و.

**سرور ویده وي؟** له دوه ورځو بې کارۍ وروسته Space ویده کېږي. لومړۍ غوښتنه یې ویښوي؛ تر هغه وخته
اپ تر ۳ دقیقو غږ ساتي او وروسته یې په خپل ترتیب لیکي. که اړیکه پرې شي، کلپ بېرته خپل ځای ته ځي.

**شېبې.** د هرې کلمې پیل معلوم دی، نو کلمه کټ مټ له خپل غږ سره روښانه کېږي. دوهم اورېدل او د ټوټو
کتنه یوازې له Gemini سره کار کوي.

## سرچینې

- Quran text: https://tanzil.net (licence: https://tanzil.net/docs/text_license)
- rtl_tcp: https://cgit.osmocom.org/rtl-sdr/tree/src/rtl_tcp.c
- Station directory: https://www.radio-browser.info
- Gemini Live transcription: https://ai.google.dev/gemini-api/docs/live-api/live-transcribe
- Gemini Transcribe Live 1: https://aistudio.google.com/docs/models/gemini-transcribe-live-1
- Launch post: https://blog.google/innovation-and-ai/models-and-research/gemini-models/gemini-transcribe-1/
- Rate limits: https://aistudio.google.com/docs/rate-limits
- Live API sessions: https://aistudio.google.com/docs/live-api/session-management
- Live API voice activity detection, `activityStart` / `activityEnd`: https://ai.google.dev/gemini-api/docs/live-guide
- iptv-org (public channel directory): https://iptv-org.github.io/ — Afghan streams: https://github.com/iptv-org/iptv/issues/41999
- Streaming ASR policy (LocalAgreement, ~3.3 s): https://arxiv.org/abs/2307.14743
- Broadcast speech/music segmentation: https://github.com/ina-foss/inaSpeechSegmenter
- Live subtitling quality (Ofcom): https://www.ofcom.org.uk/tv-radio-and-on-demand/accessibility/subtitling

---

# English

## Goal

Watch or listen to Afghan TV and radio live and read what is said as live
captions, word by word, for several channels at once. Windows is the main
target; Android is for testing; both come from one codebase. The web build
is a UI preview only (a browser cannot tap a stream's audio).

## Roadmap 0 → 100

| Stage | What | Status |
|---|---|---|
| 0–10 | Research: stream sources, live captioning systems, Gemini | done |
| 10–25 | Channel directory as data, refreshed online; several sources per channel with failover | done |
| 25–50 | Caption engine: capture, analysis, segmentation, two Gemini engines, assembler, 4-channel hub | done, 67 tests |
| 50–65 | Lean app: 3 places, fast state, caption UI, key field and test | done |
| 65–75 | Tuning with a real key: turns, prompt, thresholds, latency | done: four channels at once, about 0.6 s |
| 75–85 | Caption server: the same engine (`dart compile exe`) captions each channel once and fans it out; no key in the app (ephemeral tokens) | next |
| 85–95 | Own Pashto ASR (omniASR-CTC fine-tuned on Pashto), plugged in as one more engine: [its own branch](https://github.com/ElyasOmarcodes/TV-System/tree/claude/keen-planck-3471lt) | code and data ready; GPU training left |
| 95–100 | Translation, transcript search, keyword alerts, quality metrics | later |

## Why Dart

- One codebase for Windows and Android, engine included.
- The player already ships libmpv; capture opens a second, silent libmpv
  core through `dart:ffi`, so the app gains no new native library.
- Isolates give each channel its own capture thread; the UI never blocks.
- Measured: three live radio streams captured and analysed at once use
  3.6% of one CPU core and 144 MB (AOT, Linux, December 2026).
- `lib/captions/` imports no Flutter, so it can run as a server program.

Python becomes useful only for training and serving our own Pashto model on
a GPU (stage 85–95). That will speak the same engine interface.

## Pipeline

Stream URL → capture isolate (headless libmpv, `ao=pcm` into a FIFO on
Android/Linux or a named pipe on Windows, 16 kHz mono s16) → 100 ms blocks
→ jitter buffer (the heard channel is paced with the player; read-only
channels as fast as audio arrives) → analyser (speech / music / phone /
silence, voice activity) → engine:

- **Gemini Live** (the default, every language): Transcribe Live over
  WebSocket. Interim text while words are said; the app ends each turn of
  speech itself (`activityStart` / `activityEnd`) and each turn's final
  text comes 0.3–0.7 s after the cut. The language is detected (Pashto and
  Dari tested).
- **Clips** (a choice in Settings): speech is cut at pauses into
  1.6–6.5 s WAV clips and sent to `generateContent` (Flash-Lite, minimal
  thinking). Text is 2–8 s behind; the free tier allows 15 requests a
  minute per model, shared by all channels through one pacer.

The engine's output then goes to the assembler (lines, junk filter,
overlap trim, ♪ and 📞 markers), and from there to the UI and a daily
transcript file per channel.

## Audio conditions

| Condition | Detection | Action |
|---|---|---|
| Studio speech, field reports | large loudness swings (dBstd 8–14 dB), many low-energy frames | caption |
| Phone or mobile callers | relative to the channel's own studio sound: energy above 3.6 kHz and below 250 Hz drops, held for 3 s or more | 📞 marker; the clip prompt is told it is a phone line |
| Music and songs | steady loudness (dBstd about 4 dB) | ♪ marker; not sent to either engine (no Live turn is opened) |
| Speech over a music bed | the clip's own speech score | sent; only clear music is skipped |
| Silence | below −50 dBFS | nothing sent; Live gets one 100 ms keep-alive block every 15 s so the session stays open |
| A station that is narrowband throughout | its baseline is narrowband too | not taken for a phone call |

Thresholds were calibrated on real captures: RTA, Taranum, Shariat,
Afghanistan International, an RTA news jingle, and ffmpeg-made phone audio.
They were then checked on three live stations at once.

## Latency tricks

1. Feed slightly ahead of the player. HLS players start three segments
   behind the live edge; the capture starts at the same place but quickly
   runs ahead, so the engine gets audio 0.3 s (live) or 2 s (clips) early.
2. Interim text.
3. **Turns cut by the app.** The server's own pause detection does not
   cut a fluent speaker: in one test, 40 s of speech came back as one
   paragraph. The app ends a turn at a 250 ms pause once it is 3 s long
   (14 s at most); the final comes 0.3–0.7 s later. Audio is held until
   the server finished the turn (`generationComplete`) and then sent with
   the next `activityStart`: starting the next turn at once lost every
   second turn in a test.
4. Clips (the other engine): cut at natural pauses, two requests in
   flight, results kept in spoken order, minimal thinking (6 s → 0.4 s).
5. Make-before-break session rotation before the 10-minute limit, between
   two turns.
6. Up to 15 s of audio is kept during a reconnect, and a turn the server
   did not answer is sent again.

## The TV "trick"

We read the code of Zama (`github.com/pashtopoetry/Zama`). There is no
hidden trick there:

- Every TV channel plays one of three public demo streams:
  `test-streams.mux.dev/x36xhzz` (the Big Buck Bunny cartoon, labelled
  "RTA Pashto", "Ariana" and others), the Sintel demo (now 404) and an
  Akamai test stream (now 403).
- Three radios (Arman, Arzu, Millat) share one stream named "Lofi Music".
- Logos are Unsplash photos; viewer counts and programmes are made up.
- An admin can add links, but they are kept only in that admin's own
  browser (localStorage). If someone saw Tolo play there, the admin had
  added that link in their own browser.

The real method is a live channel directory, and this project does that:

- `catalog/channels.json` ships inside the app and is refreshed from GitHub
  on every start. Fix a link once and every installed app picks it up.
- Each channel has several sources, with automatic failover after 15 s.
- The YouTube player was removed.
- Honest note: the public Tolo, TOLOnews and Lemar addresses returned 404
  from our test network (possibly region-locked). When a working address is
  found, the directory takes it without a new release.

## Cost and limits

- **Transcribe Live:** 25 tokens/s, about 90,000 tokens per channel-hour.
- **Flash-Lite clips:** 32 tokens/s of speech only, at most about 115,000
  tokens per channel-hour; music is not sent.
- For prices, see Google's current list: https://ai.google.dev/gemini-api/docs/pricing
- Free tier, as seen with a real key: Flash-Lite allows **15 requests a
  minute per model**, shared by every channel; Live has no requests-a-minute
  limit. A 429 says how long to wait (e.g. 36 s), and the app waits that
  long, on every channel using the model.
- The free tier is enough to test. On the free tier, Google may use the
  data to improve its products.

## Privacy

- The key is stored on the device only.
- Audio goes to Google only while captions are on for a channel.
- Transcripts stay in local files.

## Open items

- `customVocabulary`: above 54 short terms (339 characters) the server sent
  interim text but never a final, with no error. The app sends no list to
  Live. This looks like a problem on Google's side.
- On Windows, the named pipe is tested in CI and the app is built there, but
  mpv writing into the pipe is not yet tested by hand.
- On Android, the APK builds, but capture is not yet tested on a real phone.
- Long monitoring with the phone screen off will need a foreground service.
- The current TOLOnews link answers 404 (22 December 2026). A new link is
  needed.
- Light models leave some spelling errors, such as «څان» for «ځان». The
  strong model fixes them, but its daily limit runs out quickly.

## Tests with a real key (22 December 2026)

Four recorded live channels, 60 s each, at the same time, through the
whole app path (`tool/caption_probe.dart`):

| Channel | Language | Lines | Median delay |
|---|---|---|---|
| RTA radio | Pashto | 11 | 0.65 s |
| Taleem-ul-Islam radio | Pashto | 13 | 0.69 s |
| Eslah TV | Dari | 11 | 0.55 s |
| Afghanistan International radio | Dari | 11 | 0.59 s |

Two minutes of music, then speech: no text during the music, the session
stayed open, and captions started as soon as speech did.

## v0.7 (22 December 2026)

**Words lost at the end of a sentence.**
- Cause: Live sometimes sent no final text for a turn, or only its last few
  words. The app then put that short text in place of the longer interim.
- Fix:
  - Live is given the languages (`ps-AF`, `fa-AF`).
  - When no final comes, the interim is kept with its audio.
  - A late final adds only the words the interim missed.
- Test: Shariat radio for 180 s gave 29 lines, and none was lost.

**Checking (✓).**
- Every line is later checked against its own audio
  (`lib/captions/engines/refiner.dart`).
- The Live text goes to the model as a draft. The model compares it with the
  audio word by word and fixes Pashto spelling, such as «پټوئی»→«پټوئ»,
  «پوهیږی»→«پوهېږي» and «ډیر»→«ډېر».
- A word is replaced only when the audio clearly says another one.
- An answer that is code, or far from the draft, is not used.

**Model cascade** (`lib/captions/engines/model_router.dart`).
- The app lists the key's models from Google and uses them in an order
  measured on real Afghan radio.
- Each model has its own limits:
  - **Minute limit:** learned, with a one-minute wait.
  - **Daily limit:** the model rests until Google's day resets (08:00 UTC).
  - **"Not in plan"** and **"removed":** the model is not used.
  - **Busy (503):** a backoff that grows each time.
- The best ready model is always tried first. When a strong model's limit
  resets, the app goes back to it by itself.

**Invented text.**
- Live once wrote "Step 1: dp = min cost to reach (i, j)" over Pashto news.
- Code is now never shown, and on Afghan channels Latin text is not shown
  either.
- After two such texts in a minute, a fresh session hears the speech again.

**Connecting on slow internet** (`lib/app/player.dart`).
- Cause: mpv picked the highest HLS bitrate (`hls-bitrate=max`).
- Fix:
  - Auto quality takes streams up to 1.3 Mbps.
  - Two stalls within 45 s step it down.
  - Radio takes audio only (`vid=no`).
  - Streams reconnect by themselves.
  - A slow but flowing stream gets more time before the next source is tried.
  - The last source that worked is tried first.

**Several channels.**
- Four channels at once (three radios and one TV), on a Linux desktop with no
  GPU.
- The app itself used about 36% of one CPU core: 17% main and 11% raster.
- The rest was software rendering (llvmpipe), which a GPU does on a real
  computer.

## v0.8

**One clock for text and sound** (`lib/media/`).
- Cause of the drift: player and captioner each opened the stream. The gap
  between them changed, and sentences were dropped to catch up.
- A relay on `127.0.0.1` now fetches the stream once and serves both. The
  captioner runs ahead, the player a few seconds behind, and the text is shown
  by the player's clock (`lib/captions/presenter.dart`).
- Measured: the finished text was ready before it was heard, by 3.7 s (TV) and
  6.8 s (radio) in the median.

**Scene net** (`lib/captions/dsp/scene_net.dart`). On held-out synthetic
audio: speech 98 %, music 97 %, phone 98 %. Real broadcasts can be lower.

**Spelling** (`lib/captions/spelling.dart`). FLEURS Pashto word error rate of
the live text: 34.5 % → 33.2 %. Most corrections still come from the later
check by a stronger model.

**Rules** (`lib/rules/`). Words and sounds are found on the device. Gemini
judges topics and moods once every half minute. Video evidence is cut from the
relay's memory without encoding it again, and joined with its sound into one
MP4 (`lib/media/mp4.dart`).

**Lightness** (`lib/ui/listenable.dart`). Only the visible page redraws, and
all channels share one beat. Eight channels with their page hidden: 286 % of
one core before, 20–28 % now.

## v0.9

**Quran** (`lib/captions/quran.dart`, `assets/quran.txt`). Recited lines are
aligned on the device with the whole text (about 2 ms a line) and written from
it, with the reference. A refrain (a verse that comes back with new sound) is
kept; only echoes of the engine are dropped. One recorded recitation (Ar-Rahman
35–46, 64 words, letters without vowel marks): 14 % word errors before the
matcher, none after. No false match in 232 ordinary FLEURS sentences. The
text is Tanzil's, unchanged.

**Passage check** (`lib/captions/engines/passage.dart`). Before, each line was
one request with only its own short sound. Now 28 s (45 s for channels nobody
hears) go together, with the text before, the subject, names, and a sample of
each known voice. The answer marks every line as speech, nasheed or recitation
and numbers the speakers. Implausible answers are refused. It also needs far
fewer requests a day.

**Nasheeds.** Unchecked scraps of one to three words during a song are not
written; the rest has its own style.

**Markdown** (`lib/captions/transcript_md.dart`): own headings for speakers,
nasheeds and recitation.

**FM waves** (`lib/media/fm_dsp.dart`, `fm_receiver.dart`). An FM wave is not on
the internet: a station needs an online stream, or a receiver where it can be
heard. The app reads an RTL-SDR stick through `rtl_tcp`, demodulates it, and
plays, captions and records `fm://105.7` like any stream. Tested only with a
pretend stick so far (`tool/fake_rtl_tcp.dart`).

**Station search** (`lib/app/station_search.dart`): several Latin spellings of a
name in radio-browser, or the streams named in a station's web page.

**Look** (`lib/ui/glass.dart`, `theme.dart`). The lights behind are painted
once; cards are clear glass without blur; only what floats (bar, header,
sheets, banner) blurs.

## v1.1: our own model, سمّاع (sammaa)

The model is trained on [its own branch](https://github.com/ElyasOmarcodes/TV-System/tree/claude/keen-planck-3471lt) and runs on the user's own Hugging Face Space
(`asr/space`). The app knows only an HTTP address: `POST /caption` takes a clip
(FLAC, about 55 kbit/s) and gives the words with their times; `GET /about` tells
how fast the server is. The token (of the type Read) and the address stay on the
device.

**How long is a clip?** (`lib/captions/dsp/clip_cutter.dart`) The model hears a
clip as a whole, so a long clip is written better, but takes time. The player
therefore stays 30 s behind the broadcast, and each clip is as long as it may be
for its text to arrive before its first word is heard. It is always cut in the
quietest moment. Measured on 6.5 minutes of unprepared Pashto (964 words), with
the model before its training:

| Reserve of the listener | Clips (median) | Wrong words |
|---|---|---|
| the older cutter (1.6–6.5 s) | 3.6 s | 42.5 % |
| 5 s (a station that gives no reserve) | 5 s | 38.9 % |
| 14 s ("closer to the live broadcast") | 6.5 s | 36.7 % |
| 30 s (the default) | 11 s | 35.4 % |

The app's word list (`spelling.dart`) then lowers 35.4 % to 31.8 %. On live RTA
radio and Radio Azadi the text was ready 5–9 s (median) before it was heard.

**A server that sleeps.** A Space sleeps after two idle days. The first request
wakes it; until then the app keeps up to 3 minutes of sound and captions it in
order afterwards. A clip whose request failed goes back to its place.

**Times.** The start of every word is known, so each word lights up exactly with
its sound. The second hearing and the passage check work with Gemini only.

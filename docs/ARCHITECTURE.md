# د ټي وي سیستم بنسټ — TV-System architecture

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
| ۲۵–۵۰ | د کپشن انجن: غږ اخیستل، تحلیل، ټوټه کول، دوه Gemini انجنونه، د متن جوړول، ۴ چینلونه | ✅ ۴۶ ازموینې |
| ۵۰–۶۵ | سپک اپ: درې پاڼې، چټک حالت، د کپشن پاڼې، د کیلي ځای او ازموینه | ✅ |
| ۶۵–۷۵ | د یوې ریښتینې کیلي سره ازموینه؛ د پرامپټ، حدونو او ځنډ سمول | ⏳ ستاسو کیلي ته اړتیا |
| ۷۵–۸۵ | **د کپشن سرور:** همدا انجن (`dart compile exe`) هر چینل یو ځل په سرور کې متن کوي او ټولو کاروونکو ته یې لېږي. په اپ کې کیلي ته اړتیا نه پاتې کېږي (ephemeral tokens) | راتلونکی |
| ۸۵–۹۵ | **خپل پښتو ماډل:** په GPU سرور کې Whisper یا Conformer د پښتو خبرونو پر غږ روزل کېږي، او په همدې انجن کې د یوه بل «engine» په توګه نښلي | راتلونکی |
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
│ interim+final  │ │ generateContent          │
│ ~۱ ث           │ │ ۳–۶ ث، پښتو ښه پېژني     │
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
| `lib/captions/assembler.dart` | کرښې، فلټرونه، نښې |
| `lib/captions/session.dart` | د یوه چینل ټوله لار |
| `lib/captions/hub.dart` | تر ۴ چینلونو، یو یې اورېدل کېږي |
| `tool/caption_probe.dart` | له ترمینل څخه څو ژوندي چینلونه ازمويي |

## ۵. څو چینلونه په یو وخت

- هر چینل خپله «ناسته» (session) لري: خپل غږ اخیستونکی، تحلیل، انجن او متن.
- **څلور چینلونه:** د موبایل انټرنېټ، CPU او د Gemini وړیا حد په پام کې دي.
- یو چینل اورېدل کېږي. د هغه غږ له پلېیر سره همغږی ورکول کېږي. نور یوازې لوستل کېږي.
- ازموینه: RTA ملي راډیو، ترنم او بي بي سي پښتو په یو وخت. په دې کې ټولې خبرې
  کلپ شوې، او د ترنم سندرې پرېښودل شوې.

## ۶. د غږ حالتونه

| حالت | څنګه پېژندل کېږي | څه کېږي |
|---|---|---|
| ستوډیو او راپور | د غږ لوړتیا ډېره بدلېږي (dBstd ۸–۱۴) | عادي کپشن |
| **د موبایل یا تلیفون زنګ** | د همغه چینل له خپل غږ سره پرتله، لوړې (> ۳.۶ kHz) او ټیټې (< ۲۵۰ Hz) څپې ورکېږي، لږ تر لږه ۳ ثانیې | 📞 نښه. انجن ته ویل کېږي چې دا تلیفون دی |
| **موسیقي او سندرې** | ثابت غږ، لږې وقفې (dBstd ~۴) | ♪ نښه. په کلپ حالت کې نه لېږل کېږي |
| خبرې د موسیقۍ پر سر | د کلپ خپل نمره (speech score) | لېږل کېږي: یوازې ښکاره موسیقي پرېښودل کېږي |
| چوپتیا | لوړتیا < −۵۰ dBFS | هېڅ نه لېږل کېږي (کلپ) |
| هغه سټیشن چې ټول غږ یې تنګ (narrowband) دی | د چینل اساس هم تنګ وي | تلیفون نه ګڼل کېږي |
| پښتو | — | کلپونه (Gemini Live پښتو نه لري) |
| دري | — | Gemini Live، `fa-IR` |
| ګډې ژبې | — | ژبه پخپله پېژندل کېږي |

حدونه په ریښتیني غږ ازمول شوي دي: RTA، ترنم، شریعت غږ، افغانستان انټرنشنل، RTA
خبرونه، او د ffmpeg په مرسته جوړ شوی تلیفوني غږ.

## ۷. لږ ځنډ (latency): چلونه

1. **مخکې اخیستل:** HLS پلېیر د ژوندي جریان له پای څخه درې ټوټې شاته پیلېږي. د غږ
   اخیستونکی له همغه ځایه پیلېږي، خو ژر مخکې ځي. نو انجن ته غږ لږ مخکې ورکول کېږي
   (Live ته ۰.۳ ث، کلپونو ته ۲ ث). په دې توګه متن له اورېدلو سره نږدې یو ځای راځي.
2. **interim متن:** Gemini Live د خبرو په منځ کې اټکلي متن ورکوي، او بیا یې سموي.
3. **لنډ کلپونه:** په طبیعي وقفو پرې کېږي (≥ ۳۰۰ ms)، او اوږدوالی یې ۳.۵ ث ته نږدې وي.
4. **دوه غوښتنې په یو وخت:** ځوابونه بیا هم په خپل ترتیب ښودل کېږي.
5. **له ۱۰ دقیقو مخکې نوې ناسته:** نوې ناسته لومړی جوړېږي، او بیا په یوه وقفه کې
   کار ورته اوړي، نو کلمه نه پرې کېږي.
6. **بیا نښلېدل:** تر ۱۵ ثانیو غږ ساتل کېږي، او له نښلېدو وروسته لېږل کېږي.

اندازه: هره کرښه خپل ځنډ لري (د خبرو له پای څخه تر متن پورې). د سر په برخه کې
«ځنډ» د وروستیو ۲۰ کرښو منځنی ځنډ ښيي.

## ۸. د تلویزیون چلونه: «ټرک» څه دی؟

د ZAMA_TV په څېر اپونه دا چینلونه پرته له YouTube ښيي. د داسې اپونو معمول چل **د چینلونو یو ژوندی لېست** دی (د ZAMA_TV خپل کوډ مو نه دی لیدلی). دا اپ اوس همدا کار کوي:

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
- وړیا کچه د ازموینې لپاره بسنه کوي. په دې کچه کې Google کېدای شي ډېټا د خپلو
  محصولاتو د ښه کولو لپاره وکاروي.

## ۱۰. محرمیت

- کیلي یوازې په همدې وسیله کې ساتل کېږي (shared_preferences).
- غږ یوازې هغه وخت Google ته ځي چې د یوه چینل ژوندی متن روښانه وي.
- متن د هر چینل او ورځې په فایل کې ساتل کېږي، او بل ځای ته نه ځي.

## ۱۱. پاتې کارونه، په رښتیا

- Gemini پرته له کیلي نه شو ازمول کېدای. ټوله لار د ریښتیني WebSocket او HTTP د جعلي
  سرور سره ازمول شوې ده، خو د Google ریښتیني ځوابونه لا نه دي لیدل شوي.
- Windows: Named pipe یې په CI کې ازمول کېږي، او اپ هلته جوړېږي. خو mpv چې په
  Windows کې pipe ته لیکي، دا لا په لاس نه دی ازمول شوی.
- Android: APK جوړېږي. د غږ اخیستل په ریښتیني موبایل کې لا نه دي ازمول شوي.
- د موبایل پرده چې بنده شي، Android کېدای شي شبکه ودروي. د اوږدې څارنې لپاره به
  foreground service ته اړتیا وي.

## سرچینې

- Gemini Live transcription: https://ai.google.dev/gemini-api/docs/live-api/live-transcribe
- Gemini Transcribe Live 1: https://aistudio.google.com/docs/models/gemini-transcribe-live-1
- Launch post: https://blog.google/innovation-and-ai/models-and-research/gemini-models/gemini-transcribe-1/
- Rate limits: https://aistudio.google.com/docs/rate-limits
- Live API sessions: https://aistudio.google.com/docs/live-api/session-management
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
| 25–50 | Caption engine: capture, analysis, segmentation, two Gemini engines, assembler, 4-channel hub | done, 46 tests |
| 50–65 | Lean app: 3 places, fast state, caption UI, key field and test | done |
| 65–75 | Tuning with a real key: prompt, thresholds, latency | needs the user's key |
| 75–85 | Caption server: the same engine (`dart compile exe`) captions each channel once and fans it out; no key in the app (ephemeral tokens) | next |
| 85–95 | Own Pashto ASR (Whisper or Conformer fine-tuned on Pashto news) on a GPU, plugged in as one more engine | later |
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

- **Gemini Live:** Transcribe Live over WebSocket. It gives interim and
  final text, about 1 s behind, in 88 languages (not Pashto).
- **Clips:** speech is cut at pauses into 1.6–6.5 s WAV clips and sent to
  `generateContent` (Flash-Lite). Text is 3–6 s behind, and it handles
  Pashto.

The engine's output then goes to the assembler (lines, junk filter,
overlap trim, ♪ and 📞 markers), and from there to the UI and a daily
transcript file per channel.

## Audio conditions

| Condition | Detection | Action |
|---|---|---|
| Studio speech, field reports | large loudness swings (dBstd 8–14 dB), many low-energy frames | caption |
| Phone or mobile callers | relative to the channel's own studio sound: energy above 3.6 kHz and below 250 Hz drops, held for 3 s or more | 📞 marker; the clip prompt is told it is a phone line |
| Music and songs | steady loudness (dBstd about 4 dB) | ♪ marker; not sent in clip mode |
| Speech over a music bed | the clip's own speech score | sent; only clear music is skipped |
| Silence | below −50 dBFS | nothing sent in clip mode |
| A station that is narrowband throughout | its baseline is narrowband too | not taken for a phone call |

Thresholds were calibrated on real captures: RTA, Taranum, Shariat,
Afghanistan International, an RTA news jingle, and ffmpeg-made phone audio.
They were then checked on three live stations at once.

## Latency tricks

1. Feed slightly ahead of the player. HLS players start three segments
   behind the live edge; the capture starts at the same place but quickly
   runs ahead, so the engine gets audio 0.3 s (live) or 2 s (clips) early.
2. Interim text.
3. Short clips cut at natural pauses.
4. Two requests in flight, with results kept in spoken order.
5. Make-before-break session rotation before the 10-minute limit, at a pause.
6. Up to 15 s of audio is kept during a reconnect.

## The TV "trick"

Apps like ZAMA_TV show these channels without YouTube. The usual method
is a live channel directory (we have not seen ZAMA_TV's own code),
and this project now does the same:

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
- The free tier is enough to test. On the free tier, Google may use the
  data to improve its products.

## Privacy

- The key is stored on the device only.
- Audio goes to Google only while captions are on for a channel.
- Transcripts stay in local files.

## Open items

- Gemini has not been called with a real key. The full path is tested
  against a local WebSocket server and a mock HTTP client.
- On Windows, the named pipe is tested in CI and the app is built there, but
  mpv writing into the pipe is not yet tested by hand.
- On Android, the APK builds, but capture is not yet tested on a real phone.
- Long monitoring with the phone screen off will need a foreground service.

# ټي وي سیستم — TV-System

افغان تلویزیونونه او راډیوګانې ژوندی وګورئ او واورئ، او چې څه ویل کېږي
هغه همدا شېبه **کلمه په کلمه** ولولئ. ژوندی متن تر څلورو چینلونو لپاره په
یو وخت جوړېدای شي.

Watch and listen to Afghan TV and radio, and read live captions of what is
said, for up to four channels at once. Dart/Flutter: **Windows** is the main
app; **Android** is for testing; the **web** build previews the interface.

## حالت: v0.6 / Status

**شپږم پړاو: ژوندی متن د ریښتینې کیلي سره ازمویل شو او ګړندی شو.**

- **ژوندی متن (CC):** هر چینل چې وغږېږي، متن یې لاندې راځي. موسیقي په ♪، او
  د تلیفون زنګ په 📞 ښودل کېږي.
  - ټولې ژبې (پښتو، دري، اردو، انګلیسي): Gemini Live. کلمې د خبرو سره
    ښکاري، او هره ټوټه د وقفې نه **شاوخوا ۰٫۶ ثانیې** وروسته سمه کېږي.
  - په څلورو چینلونو (دوه پښتو، دوه دري) په یو وخت کې ازمویل شو: هېڅ خبره
    ورکه نه شوه.
  - د موسیقۍ پر مهال هېڅ نه لېږل کېږي (پیسې نه لګېږي).
- **ژوندی متن پاڼه:** تر ۴ چینلونو په یو وخت. یو یې اورئ، او د نورو متن
  لولئ. د بېلګې په توګه ملي راډیو، بي بي سي او ازادي.
- **تنظیمات:**
  - د Gemini API کیلي ورکړئ، او په یوه تڼۍ یې وازمویئ.
  - «په ملي راډیو کې یې وګورئ» سمدستي ژوندی متن پیلوي.
  - «وړیا کیلي واخلئ» تاسو Google AI Studio ته بیایي.
- **څپې:** په لټون کې `105.2` (یا `۱۰۵٫۲`) ولیکئ. ټول هغه ولایتونه ښکاري چې
  دا څپه لري، او سټېشن یې پلی کېږي.
- **د چینلونو ژوندی لېست:** `catalog/channels.json` هر ځل له GitHub څخه نوی
  کېږي. که د یوه چینل پته بدله شي، یوازې دا فایل سمېږي، او ټول اپونه پخپله
  نوي کېږي. هر چینل څو سرچینې لري. که یوه ونه چلېږي، بله پخپله پیلېږي.
- **سپک:**
  - Android APK: **۱۵ MB** (مخکې ۳۳ MB، او په لومړي ځل ۱۰۰ MB).
  - درې پاڼې: چینلونه، ژوندی متن او تنظیمات.
  - YouTube، WebView، ثبتول او نور اضافي شیان لرې شول.
- **متن ساتل کېږي:** هر چینل د هرې ورځې لپاره یو `.txt` فایل لري.

v0.6 in English:

- Live captions under the player, for every language, with Gemini Transcribe
  Live. Words appear as they are said; each piece is final about 0.6 s after
  a pause. The app ends each turn of speech itself at short pauses, so a
  fluent speaker comes out as short lines, not one paragraph a minute later.
  Tested with a real key on four channels at once (two Pashto, two Dari):
  nothing was lost. Music is not sent. ♪ marks music and 📞 marks phone
  callers.
- The clip engine stays as a choice in Settings.
- A captions page with up to four channels at once: one is heard, the rest
  are read.
- A Gemini API key field in Settings, with a key test and a one-tap demo on
  the national radio.
- FM search: type `105.2` to see every province on that frequency and play
  the station.
- A channel directory refreshed from this repository on every start, with
  several sources per channel and automatic failover.
- Smaller and lighter:
  - The arm64 APK is 15 MB, down from 33 MB.
  - The app has three places: channels, live captions and settings.
  - YouTube, WebView, recording and other off-goal features were removed.
- A daily transcript file per channel.

How it works, and the plan from 0 to 100: **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**.

## څنګه یې وازمویئ / Try it

1. Windows: Actions → latest run → `tv-system-windows` → unzip → `tv_system.exe`.
   Android: `tv-system-android-arm64.apk`.
2. په https://aistudio.google.com/apikey کې وړیا کیلي جوړه کړئ.
3. تنظیمات → کیلي ولیکئ → «کیلي وازمویئ» → «په ملي راډیو کې یې وګورئ».

Create a free key at https://aistudio.google.com/apikey, paste it into
Settings, press the test button, then "watch it on the national radio".

## د ازموینې وسایل / Developer tools

```bash
flutter test                                         # 51 tests (+1 on Windows)
dart run tool/caption_probe.dart --seconds 60 radio-rta radio-bbc-pashto radio-taranum
GEMINI_API_KEY=... dart run tool/caption_probe.dart radio-rta    # real captions in the terminal
dart run tool/analyze_pcm.dart file.raw              # scene per second of raw 16 kHz audio
```

`caption_probe` needs libmpv (`apt install libmpv2` on Linux). Without a key,
it shows which speech clips would be sent.

## جوړول / Build

```bash
flutter build windows --release                      # on Windows
flutter build apk --release --split-per-abi          # Android
flutter build web --release                          # interface preview
```

GitHub Actions (`.github/workflows/build.yml`) runs analysis and tests,
including the real libmpv capture test on Linux and the named-pipe test on
Windows. It builds the Windows zip, the Android APKs and the web version.
On `main` it also updates the `latest` release.

> Fonts (`assets/fonts/*.ttf`) and binary scaffold pieces are not stored in
> the repository; `.github/scripts/restore.sh` restores them. For a local
> build, put the Vazirmatn and Manrope TTFs in `assets/fonts/`.

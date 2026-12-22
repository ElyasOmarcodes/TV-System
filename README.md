# ټي وي سیستم — TV-System

افغان تلویزیونونه او راډیوګانې ژوندی وګورئ او واورئ، او چې څه ویل کېږي
هغه همدا شېبه **کلمه په کلمه** ولولئ. ژوندی متن تر څلورو چینلونو لپاره په
یو وخت جوړېدای شي.

Watch and listen to Afghan TV and radio, and read live captions of what is
said, for up to four channels at once. Dart/Flutter: **Windows** is the main
app; **Android** is for testing; the **web** build previews the interface.

## حالت: v0.7 / Status

**اووم پړاو: د جملې په پای کې متن نور نه ورکېږي، هره کرښه له خپل غږ سره سمېږي، او ټول اپ نوی ډیزاین شو.**

- **ژوندی متن (CC):**
  - کلمې د خبرو سره ښکاري. چې جمله پای ته ورسېږي، نور یې کلمې نه ورکېږي.
  - هره کرښه بیا د خپل غږ سره پرتله کېږي. تر ټولو قوي ماډل یې د کلمو او املا
    تېروتنې سموي. سمه شوې کرښه ✓ لري، او چې بدله شي، یوه شېبه شنه ځلېږي.
  - که ماډل کوډ یا بې ځایه متن جوړ کړي، هغه هېڅکله نه ښودل کېږي.
- **د ماډلونو کتار:** یوه کیلي خپل ټول ماډلونه د ځواک په ترتیب کاروي. چې د یوه حد
  ختم شي، بل یې ځای نیسي. چې حد یې بېرته خلاص شي، اپ بېرته هغه ته ورګرځي.
  تنظیماتو کې هر ماډل او حالت یې ښکاري.
- **ګړندی نښلېدل:**
  - اتومات کیفیت تر ۱٫۳ Mbps پورې جریان اخلي، او که ودرېږي، ټیټ کیفیت ته اوړي.
  - راډیو یوازې غږ اخلي.
  - جریان پخپله بیا نښلي.
  - وروستۍ بریالۍ سرچینه لومړی هڅه کېږي.
- **نوی ډیزاین:**
  - ډیسکټاپ: تیاره اړخ لېست. چینل، لوبغاړی او متن په یوه پرده کې. د تیاتر حالت.
  - موبایل: لاندې ټبونه، او لاندې کوچنی لوبغاړی.
  - روښانه او تیاره بڼه.
  - نرم او سپک حرکتونه.
- **ژوندی متن پاڼه:** تر ۴ چینلونو په یو وخت. یو یې اورئ، او د نورو متن لولئ.
  څلور چینلونه یو ځای ازمویل شول: اپ یوازې د یوه CPU core شاوخوا ۳۶٪ کاروي.
- **څپې:** په لټون کې `105.2` ولیکئ. ټول هغه ولایتونه ښکاري چې دا څپه لري.
- **د چینلونو ژوندی لېست:** له GitHub څخه نوی کېږي. هر چینل څو سرچینې لري.
- **متن ساتل کېږي:** هر چینل د هرې ورځې لپاره یو `.txt` فایل لري.

v0.7 in English:

- **No more lost words at the end of a sentence.**
  - Live is told the languages (`ps-AF`, `fa-AF`).
  - When no final comes, the interim is kept with its audio.
  - A late final adds only the words the interim missed.
  - Test: Shariat radio for 180 s gave 29 lines, and nothing was lost.
- **Every line is checked against its own audio** by the strongest model that
  is free. It fixes words and Pashto spelling (ې ي ئ ۍ), writes Quran verses
  in Arabic, and does not invent words. Checked lines get a ✓, and a changed
  line flashes green for a moment.
- **Invented text is never shown.** Live once wrote
  "Step 1: dp = min cost…" over Pashto news. Code and Latin text are now
  dropped on Afghan channels. After two such texts, a fresh session hears the
  speech again.
- **Model cascade per key.**
  - Every model the key can reach is used, best first.
  - When a model reaches its minute or day limit, the next one takes over.
  - The app goes back to the better model when its limit resets.
  - Settings lists each model with its state and today's requests.
- **Connecting on slow internet.**
  - mpv picked the highest HLS bitrate by default, which was the cause.
  - Auto quality now takes streams up to 1.3 Mbps, and steps down after
    stalls.
  - Radio takes audio only.
  - Streams reconnect by themselves.
  - A slow but flowing stream gets more time.
  - The last source that worked is tried first.
- **New design** for desktop and phone:
  - a dark side rail on desktop, and tabs with a mini player on the phone;
  - player and captions side by side, and a theatre mode;
  - light and dark themes, and short, light transitions.
- **Four channels at once** (three radios and one TV) used about 36% of one
  CPU core for the app itself.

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
flutter test                                         # 98 tests (+1 on Windows)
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

# غږلیک — Ghaglik

افغان تلویزیونونه او راډیوګانې ژوندی وګورئ او واورئ، او چې څه ویل کېږي
هغه همدا شېبه **کلمه په کلمه** ولولئ. تر اتو چینلونو په یو وخت لیکل کېږي، او
چې ستاسو ټاکلې خبره وشي، اپ خبر درکوي او متن، غږ یا ویډیو یې ساتي.

Watch and listen to Afghan TV and radio, read live captions of what is said
on up to eight channels at once, and be warned (with text, sound or video
saved) when something you chose is said. Dart/Flutter: **Windows** is the main
app; **Android** is for testing; the **web** build previews the interface.

## حالت: v1.1 / Status

- **زموږ خپل موډل، سمّاع:** په تنظیماتو کې وټاکئ چې متن Gemini لیکي یا سمّاع. سمّاع زموږ په خپله روزل شوی موډل
  دی ([جلا برانچ / its own branch](https://github.com/ElyasOmarcodes/TV-System/tree/claude/keen-planck-3471lt)) او ستاسو په خپل Hugging Face Space کې چلېږي؛ اپ غږ د API په بڼه ورلېږي. د Google
  کیلي نه غواړي. لا زده کړه کوي، نو تر Gemini زیاتې تېروتنې کوي.
- **کلمې پر خپل ځای:** سمّاع د هرې کلمې شېبه وایي، نو کلمه کټ مټ له خپل غږ سره روښانه کېږي.

In English: choose in Settings who writes, Gemini or سمّاع (sammaa), our own
speech model ([جلا برانچ / its own branch](https://github.com/ElyasOmarcodes/TV-System/tree/claude/keen-planck-3471lt)). It runs on your own Hugging Face Space and
the app sends it the sound over HTTP, with no Google key. It is still being
trained and makes more mistakes than Gemini. It tells the time of every word, so
each word lights up exactly with its sound.

### v1.0

- **هره ټوټه دوه ځله اورېدل کېږي:** ژوندی متن سمدستي راځي؛ دوهم غوږ (`gemini-transcribe-1`) بیا
  همغه غږ له مخکینیو او وروستیو خبرو سره اوري او متن سموي. هغه پوښتنې هم لیکل کېږي چې لومړي ځل پاتې شوې وي.
- **ټلیفون، نشید او ویاند** د ټولې خبرې له مخې ټاکل کېږي، نه د یوې شېبې.
- **شالید** یو ساده رنګ دی، بې نقشه.
- وړیا کیلي د دوهم غوږ لپاره په ورځ کې ۳۰۰ غوښتنې لري (شاوخوا ۴ ساعته یو چینل)؛ وروسته یوازې ژوندی متن پاتې کېږي.

In English: every passage is heard twice, the second time with what was said
before and after it, so questions of callers are no longer lost. Telephone,
nasheed and speaker are decided over whole turns. The page background is one
plain colour. A free key allows 300 second hearings a day (about 4 hours of one
channel); after that the live text stays.

### v0.9

- **یوه بڼه:** ټول اپ د لاندې ښیښه‌يي بار په سبک دی: رڼا، ښیښه، او یو «څاڅکی» چې ټاکلي
  ځای ته بهېږي. تت انځور یوازې په هغو څیزونو کې دی چې پر نورو ولاړ وي، نو اپ سپک پاتې دی.
- **قرآن کریم:** کله چې تلاوت وشي، اپ آیت په خپل دننه کې پېژني، سم متن یې د سورې او آیت
  له شمېرې سره لیکي. متن: [Tanzil Project](https://tanzil.net) (CC BY 3.0).
- **څوک خبرې کوي؟** د اوږدې ټوټې کتنه متن له موضوع او نومونو سره سموي، او ویاندونه، نشید او
  تلاوت سره بېلوي. متن د `.txt` تر څنګ د `.md` (Markdown) په بڼه هم ساتل کېږي.
- **سټېشن په نوم یا څپه زیات کړئ:** «زینت 105.7» ولیکئ؛ اپ یې آنلاین جریان لټوي. که جریان
  نه وي، د RTL-SDR رسیور له لارې نېغه څپه غږوي او لیکي.

In English: one glass style everywhere; recited verses are recognised offline
and written from the [Tanzil](https://tanzil.net) text with their reference;
long-passage checks separate speakers, nasheeds and recitation (also saved as
Markdown); stations can be added by name or FM wave, looked up in
[radio-browser](https://www.radio-browser.info), or heard straight from the air
through an RTL-SDR stick (`rtl_tcp`).

### v0.8

- **متن له غږ سره یو ځای:** اپ د جریان یوازې یوه کاپي اخلي، هم یې غږوي او هم یې
  لیکي. نو متن د غږ له ساعت سره تړلی دی: کلمه هغه وخت روښانه کېږي چې واورېدل شي،
  او هېڅ جمله نه غورځول کېږي.
- **موسیقي او ټلیفون:** یوه وړه عصبي شبکه د اپ دننه خبرې، موسیقي، خبرې له موسیقۍ
  سره، او ټلیفوني غږ بېلوي.
- **املا:** د پښتو د کلمو یو لېست د اپ دننه عام املايي تېروتنې سموي؛ وروسته قوي
  ماډل هره کرښه د خپل غږ سره پرتله کوي (✓).
- **اصول او خبرداري:** ۶۳ چمتو نمونې، یا خپل اصل: کلمه، موضوع، احساس، غږ، چینل او
  وخت. متن تل ساتل کېږي؛ غږ او ویډیو اختیاري دي.
- **د چینل معلومات:** نوم، د جریان پته، FM څپې، سپوږمکۍ او فریکونسي.
- **نوې بڼه:** نوی نوم او نښه، پیلیزه پرده، متحرکه معرفي، ښیښه‌يي لاندې بار، روښانه
  او تیاره بڼه.

In English:

- **Text and sound together.** The app fetches each stream once and both plays
  and captions that copy, so captions run on the clock of the sound. A word
  lights up when it is heard, and no sentence is skipped.
- **Music and phone calls** are told from speech by a small neural net inside
  the app.
- **Spelling.** A Pashto word list fixes common mistakes at once. A stronger
  model later checks each line against its own audio (✓).
- **Rules and warnings.** 63 ready rules, or your own: words, topic, mood,
  sound, channel, time of day. The text is always saved; sound and video are
  optional.
- **Channel details**: stream address, FM, satellite and frequency.
- **New look**: name, icon, splash, animated introduction, glass bottom bar,
  light and dark.

### ظرفیت / Capacity

| | |
|---|---|
| اورېدل / Heard | ۱ چینل / 1 channel |
| لیکل / Captioned | تر ۸ پورې / up to 8 (the limit of a free Gemini key); سمّاع: as many as its server can write, see the test in Settings |
| ۸ چینلونه، CPU | 20–28 % of one core, plus drawing |
| ۸ چینلونه، RAM | about 650 MB |
| ۸ چینلونه، انټرنېټ | about 1.1 Mbit/s (7 TV + 1 radio) |

Measured on a Linux desktop. On phones we expect 4 (new) or 1–2 (old); that is
an estimate, not a measurement.

How it works, and the plan from 0 to 100: **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**.

## څنګه یې وازمویئ / Try it

1. Windows: Actions → latest run → `tv-system-windows` → unzip → `tv_system.exe`.
   Android: `tv-system-android-arm64.apk`.
2. په https://aistudio.google.com/apikey کې وړیا کیلي جوړه کړئ.
3. تنظیمات → کیلي ولیکئ → «کیلي وازمویئ» → «په ملي راډیو کې یې وګورئ».

Create a free key at https://aistudio.google.com/apikey, paste it into
Settings, press the test button, then "watch it on the national radio".

**د سمّاع سره / With our own model:**

1. موډل یو ځل په Hugging Face کې چالان کړئ: [د سمّاع برانچ / the model's branch](https://github.com/ElyasOmarcodes/TV-System/tree/claude/keen-planck-3471lt/asr)، «Space» برخه.
2. په https://huggingface.co/settings/tokens/new?tokenType=read کې د **Read** ډول ټوکن جوړ کړئ (هېڅکله د Write هغه مه ورکوئ).
3. تنظیمات → «سمّاع» → ټوکن ولیکئ → «ونښلوئ او وازمویئ» → «په ملي راډیو کې یې وګورئ».

Start the Space once ([د سمّاع برانچ / the model's branch](https://github.com/ElyasOmarcodes/TV-System/tree/claude/keen-planck-3471lt/asr)), make a token of the type
**Read** (never put a Write token into the app), choose سمّاع in Settings, paste
the token and press the connect button. The app finds the Space by itself.

## د ازموینې وسایل / Developer tools

```bash
flutter test
dart run tool/caption_probe.dart --seconds 60 radio-rta radio-bbc-pashto radio-taranum
GEMINI_API_KEY=... dart run tool/caption_probe.dart radio-rta    # real captions in the terminal
HF_TOKEN=... dart run tool/caption_probe.dart --server https://NAME-sammaa.hf.space radio-rta    # with our own model
dart run tool/hear.dart sound.raw --langs ps+fa       # both ears on a recording (raw 16 kHz mono)
dart run tool/sync_probe.dart radio-shariat          # how far the text is from the sound (also with --server)
dart run tool/fake_rtl_tcp.dart 1234 sound.raw       # a pretend FM stick (105.7, 94.0, 98.1)
dart run tool/quran_try.dart lines.txt               # which verses are found in lines of text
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

## منندویي / Credits

Quran text: © [Tanzil Project](https://tanzil.net), CC BY 3.0, unchanged.
Station search: [radio-browser.info](https://www.radio-browser.info).

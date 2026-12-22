# ټي وي سیستم — TV-System

د تلویزونونو او راډیوګانو د انلاین کتلو او اورېدلو سیستم.

Online TV and radio streaming system, written in Dart/Flutter so the same
codebase becomes a **Web app**, an **Android app** and a **Windows app**.

## په براوزر کې وګورئ / Open the web version

https://elyasomarcodes.github.io/TV-System/ — once the CI workflow below is
active and GitHub Pages is enabled (Settings → Pages → Source: GitHub Actions).

## حالت / Status

**څلورم پړاو (v0.4.0): د څپو (فریکونسۍ) سیستم.**

- **FM څپې:** د «څپې» برخه یو FM ډایل لري (87.5–108 MHz). څپه ولیکئ
  (لکه `105.2`، `۱۰۵٫۲` یا `105,2 FM`) یا ډایل وګرځوئ: په هماغه ولایت کې
  هغه سټېشن پیدا او پلی کېږي. د بېلګې په توګه په لوګر یا کابل کې 105.2
  د افغانستان ملي راډیو ده.
- **۱۳۵ FM څپې په ۳۴ ولایتونو کې** (`lib/data/frequencies.dart`):
  - کابل: د worldradiomap.com ۴۷ لیږدونکي (۲۰۲۶).
  - نور ولایتونه: د UNAMA لېست (۲۰۱۶) او Wikipedia.
- **سټلایټ:** د TurkmenÄlem 52.0°E او Yahsat 52.5°E افغاني چینلونه، د
  KingOfSat له مخې (۲۰۲۶ دسمبر). فریکونسي ولیکئ (لکه `10762 H`)، نو د
  هغه ټرانسپونډر چینلونه ښکاري او پلی کېږي. ډش ته اړتیا نشته.
- **نوې څپه ثبت کړئ:** څپه، ولایت او نوم ولیکئ؛ اپ پخپله سټریم پیدا
  کوي:
  1. ستاسو لینک، که مو ورکړی وي؛
  2. په لېست کې همنومی سټېشن؛
  3. په همدې څپه کې ثبت شوی سټېشن؛
  4. د radio-browser.info آنلاین لټون.

  بیا یې سمدستي پلی کوي.
- **د RTA رسمي سټریمونه** (rta.af/live): RTA، RTA News، RTA Sport،
  RTA World، RTA Edu، او RTA Radio، Shariat Radio، RTA Edu Radio،
  Taranum Radio. ټول په 1080p او ژوندي ازمویل شوي.
- که یوه څپه غلط سټېشن پلی کړي: «سټریم بدل کړه» ووهئ او سم یې وټاکئ.

A phone or PC has no FM or satellite tuner, so the app links each
frequency to the station's internet stream: tuning 105.2 FM in Kabul or
Logar plays the national radio online. Register a frequency and the app
finds its stream itself (catalogue name match, the station already on
that frequency, then a radio-browser.info search; only a clear name match
is linked automatically).

**درېیم پړاو (v0.3.0): نور چینلونه، YouTube ژوندي خپرونې، ثبتول.**

- **۴۰ تلویزیونونه او ۲۷ راډیوګانې** (`lib/data/channels.dart`).
  - ۲۱ تلویزیونونه مستقیم HLS سټریم لري.
  - طلوع، طلوع نیوز، لمر، شمشاد، ۱TV، آریانا نیوز، خورشید، زن، کابل نیوز،
    نور، آرزو، راه فردا، BBC پښتو، VOA پښتو/دري او نور د خپلو رسمي
    **YouTube ژوندیو خپرونو** له لارې پلی کېږي (رسمي YouTube embed پلیر).
  - نوې راډیوګانې: BBC دري، BBC افغان، ازادي پښتو/دري، مشال، بورجل،
    صدای زندګي.
- **ثبتول (Recording):** همدا اوس ثبت کړئ (۱۵ دقیقې تر ۳ ساعتونو) یا یوه
  خپرونه مهالوېش کړئ. فایلونه په `Documents/TV-System Recordings` کې
  (`.ts` ویډیو، `.mp3` راډیو) ساتل کېږي او په اپ کې بېرته کتل کېږي.
  یوازې Windows او Android (براوزر اجازه نه ورکوي).
- **د خوب وخت (sleep timer)**، د سرچینې بدلول (مستقیم ⇄ YouTube)، اتومات
  بدیل که مستقیم سټریم کار ونه کړي.
- **د سټریمونو ازموینه:** په تنظیماتو کې ټول سټریمونه چک کړئ؛ ژوندي/مړه
  نښې او «یوازې ژوندي» فلټر.
- **خپل چینل اضافه کړئ** یا یو M3U لېست (URL یا متن) واردوئ.
- نوی کور: د مشهورو چینلونو کاروسېل، ۷ برخې (کور، تلویزیون، راډیو، خوښې،
  لټون، ثبتونه، تنظیمات).

What is new in v0.3:

- 40 TV channels and 27 radio stations. Channels without a public stream
  (Tolo, TOLOnews, Lemar, Shamshad, 1TV, BBC Pashto, VOA...) play their
  official YouTube live stream through YouTube's embedded player
  (iframe on web, WebView on Android, WebView2 on Windows).
- Record now or schedule a recording (Windows/Android; mpv `stream-record`,
  no re-encoding). Sleep timer. Automatic fallback to YouTube.
- Stream health check, "live only" filter, custom channels and M3U import.
- Some entries are marked `verified: false`: they did not answer from our
  test network and may work elsewhere.

## چېرته یې ازمویئ / Where to test

| | |
|---|---|
| Web | https://elyasomarcodes.github.io/TV-System/ (after merge to `main` + Settings → Pages → Source: **GitHub Actions**) |
| Android APK | Actions → latest run → artifact `tv-system-android`, or Releases → `latest`. Most phones: `tv-system-android-arm64.apk` (~33 MB); older phones: `arm32` |
| Windows | Actions → latest run → artifact `tv-system-windows`, or Releases → `latest` (needs the WebView2 runtime for YouTube channels; built into Windows 10/11) |

## چلول / Run

```bash
flutter pub get
flutter run -d chrome    # Web (browser)
flutter run              # Android
flutter run -d windows   # Windows (on a Windows machine)
```

## جوړول / Build

```bash
flutter build web --release       # Web
flutter build apk --release       # Android APK
flutter build windows --release   # Windows (on Windows)
```

GitHub Actions (`.github/workflows/build.yml`) runs tests on every pull
request and push, and builds Web, Android APK and Windows zip as
downloadable artifacts. On `main` it also deploys the web version to
GitHub Pages and updates the `latest` release with the APK and the zip.

> Note: font files (`assets/fonts/*.ttf`) and binary scaffold pieces
> (launcher icons, `gradle-wrapper.jar`, `app_icon.ico`) are not stored in
> this repository; the CI workflow restores them before building. For a
> local build, place Vazirmatn and Manrope TTFs in `assets/fonts/`.

## راتلونکي پړاوونه / Roadmap

1. ✅ UI/UX — ډیزاین
2. ✅ رښتیني سټریمونه او د چینلونو لېست — real streams and channel list
3. ژوندی لیکل (live captions) په پښتو او دري — speech-to-text under the player
4. د خپرونو مهالوېش — program guide (EPG)
   (✅ v0.3: ثبتول او د ثبت مهالوېش — recording and scheduled recording)
5. دري او English ژبې — Dari and English localization

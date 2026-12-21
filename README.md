# ټي وي سیستم — TV-System

د تلویزونونو او راډیوګانو د انلاین کتلو او اورېدلو سیستم.

Online TV and radio streaming system, written in Dart/Flutter so the same
codebase becomes a **Web app**, an **Android app** and a **Windows app**.

## په براوزر کې وګورئ / Open the web version

https://elyasomarcodes.github.io/TV-System/ — once the CI workflow below is
active and GitHub Pages is enabled (Settings → Pages → Source: GitHub Actions).

## حالت / Status

**دوهم پړاو (v0.2.0): رښتیني ژوندي تلویزیونونه او راډیوګانې.**

- ۲۰ افغاني تلویزیونونه او ۲۱ راډیوګانې، د هېواد دننه او له بهر
  (`lib/data/channels.dart`). سرچینې: [iptv-org](https://github.com/iptv-org/iptv)
  او [radio-browser.info](https://www.radio-browser.info).
- رښتینی پلیر: [media_kit](https://pub.dev/packages/media_kit) (HLS ویډیو،
  MP3/AAC راډیو) — په Windows، Android او Web.
- خوښې، وروستي چینلونه، لټونونه، تیاره بڼه او د کتنې/اورېدنې وخت
  په وسیله کې ساتل کېږي.
- ډشبورډ د مرجع ډیزاین پر بنسټ: تیاره اړخیز ریل، سپین کارتونه، پاستیل رنګونه،
  د نن ورځې حلقه او د اونۍ ګراف.

- 20 Afghan TV channels and 21 radio stations, inside the country and abroad.
- Real playback with media_kit on Windows, Android and Web.
- Stream links belong to the broadcasters and change often; re-check
  `lib/data/channels.dart` regularly. Entries with `verified: false` did
  not answer from our test network.
- Web: a stream plays in the browser only if its server allows
  cross-origin requests (CORS); most of the listed ones do.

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

GitHub Actions (`.github/workflows/build.yml`) runs on every push to
`main`: it builds the web version and deploys it to GitHub Pages
(https://elyasomarcodes.github.io/TV-System/), and builds the Windows
release zip as a downloadable artifact from the workflow run.

> Note: font files (`assets/fonts/*.ttf`) and binary scaffold pieces
> (launcher icons, `gradle-wrapper.jar`, `app_icon.ico`) are not stored in
> this repository; the CI workflow restores them before building. For a
> local build, place Vazirmatn and Manrope TTFs in `assets/fonts/`.

## راتلونکي پړاوونه / Roadmap

1. ✅ UI/UX — ډیزاین
2. ✅ رښتیني سټریمونه او د چینلونو لېست — real streams and channel list
3. ژوندی لیکل (live captions) په پښتو او دري — speech-to-text under the player
4. د خپرونو مهالوېش — program guide (EPG)
5. دري او English ژبې — Dari and English localization

# ټي وي سیستم — TV-System

د تلویزونونو او راډیوګانو د انلاین کتلو او اورېدلو سیستم.

Online TV and radio streaming system, written in Dart/Flutter so the same
codebase becomes a **Web app**, an **Android app** and a **Windows app**.

## په براوزر کې وګورئ / Open the web version

👉 **https://elyasomarcodes.github.io/TV-System/**

## حالت / Status

**لومړی پړاو (v0.1.0): یوازې UI/UX — UI sample.**

- ټول معلومات نمونه‌یي (mock) دي؛ تر اوسه رښتینی خپرېدل (streaming) نشته.
- د چینلونو او راډیوګانو نومونه یوازې د ډیزاین ښودلو لپاره دي؛ لوګو او
  رښتیني سټریم لینکونه نشته.
- All data is mock. Channel/station names are text samples only — no
  logos, no real stream URLs yet.

### په دې پړاو کې څه شته / What's included

- پښتو، RTL انټرفېس — کور، تلویزون، راډیو، خوښې، لټون او تنظیمات
- په پراخه سکرین کې تیاره اړخیز ریل (rail) او بنټو ډشبورډ؛ په موبایل کې
  ښکته ناوبریشن
- تیاره حالت (dark mode) او د رنګ ټاکنه (اصلي رنګ: هندواڼه `#A70D67`)
- نمونه‌یي پلیر او کوچنی پلیر (mini-player) — یوازې UI حالت بدلوي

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

1. **UI/UX** (دا پړاو) — ډیزاین او نمونه‌یي معلومات
2. رښتیني سټریمونه — real TV/radio streams (HLS + audio)
3. د خوښو ساتنه — favorites persistence
4. د خپرونو مهالوېش — program guide (EPG)
5. دري او English ژبې — Dari and English localization

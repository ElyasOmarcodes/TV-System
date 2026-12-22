#!/usr/bin/env bash
# Font files and binary scaffold pieces (launcher icons, gradle-wrapper.jar,
# app_icon.ico) are not stored in the repository; restore them before a build.
set -euo pipefail
mkdir -p assets/fonts android windows web
curl -fL -o assets/fonts/vazirmatn.ttf \
  "https://github.com/google/fonts/raw/main/ofl/vazirmatn/Vazirmatn%5Bwght%5D.ttf"
curl -fL -o assets/fonts/manrope.ttf \
  "https://github.com/google/fonts/raw/main/ofl/manrope/Manrope%5Bwght%5D.ttf"
tmp="$(mktemp -d)"
flutter create --platforms=android,windows,web \
  --project-name tv_system --org com.bunyancode "$tmp/scaffold" >/dev/null
# Copy only files that are missing here; never overwrite our configs.
cp -rn "$tmp/scaffold/android/." android/ || true
cp -rn "$tmp/scaffold/windows/." windows/ || true
cp -rn "$tmp/scaffold/web/." web/ || true

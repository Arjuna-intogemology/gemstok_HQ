#!/bin/bash
# Build HQ Mini (the Android phone app) and put it on the phone.
# Run from the gemstok_hq folder:   ./tool/build_mini.sh
# Phone on USB with "USB debugging" on → installs straight away. Otherwise it opens the folder with the APK.
set -e
cd "$(dirname "$0")/.."

echo "▶ Building HQ Mini…"
# one APK per phone type; modern phones use arm64 (about a third of the size of the all-in-one APK)
flutter build apk --release --split-per-abi -t lib/mobile/main_mobile.dart

APK="build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
if [ ! -f "$APK" ]; then echo "✗ Build finished but $APK isn't there — send this to Claude."; exit 1; fi

if command -v adb >/dev/null && adb devices | grep -qw "device$"; then
  echo "▶ Installing on the phone…"
  adb install -r "$APK"
  echo "✓ Done. Open \"HQ Mini\" on the phone."
else
  echo "▶ No phone on USB — opening the folder. Send app-arm64-v8a-release.apk to the phone (USB / Google Drive) and open it there."
  open "build/app/outputs/flutter-apk"
fi

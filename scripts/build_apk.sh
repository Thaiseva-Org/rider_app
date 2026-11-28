#!/usr/bin/env bash
# Builds a release APK that works on ANY Android device (sideloaded, no Play Store).
#
# The APK carries one shared App Check debug token (config/app_check.json),
# registered once in Firebase. Every install uses it, so riders can sign in
# without registering each phone.
#
# Usage: scripts/build_apk.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ ! -f config/app_check.json ]]; then
  echo "Missing config/app_check.json — copy config/app_check.example.json and add your token." >&2
  exit 1
fi

flutter build apk --release --dart-define-from-file=config/app_check.json

out=build/app/outputs/flutter-apk/app-release.apk
cp "$out" "build/app/outputs/flutter-apk/thaiseva-rider.apk"
echo
echo "✅ APK ready: build/app/outputs/flutter-apk/thaiseva-rider.apk"

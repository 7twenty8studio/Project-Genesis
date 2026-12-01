#!/usr/bin/env bash
# Builds Versely for Android for Google Play: runs the rule tests, then a
# signed release App Bundle (.aab) to upload in Play Console.
#
#   ./Scripts/android_release.sh
#
# Needs the upload key in android/local.properties (android/PLAY_SETUP.md ›
# Upload key). The build number is the date and hour (yyMMddHH), so each
# upload is higher than the last; the version people see is the iPhone's
# MARKETING_VERSION in project.yml.
set -euo pipefail

cd "$(dirname "$0")/../android"

# Android Studio's own Java, when no other is set (macOS).
if [[ -z "${JAVA_HOME:-}" && -d "/Applications/Android Studio.app/Contents/jbr/Contents/Home" ]]; then
  export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
fi

if ! grep -q '^versely.uploadKeystore=' local.properties 2>/dev/null; then
  echo "No upload key in android/local.properties."
  echo "Follow android/PLAY_SETUP.md › Upload key, then run this again."
  exit 1
fi

export VERSELY_VERSION_CODE="${VERSELY_VERSION_CODE:-$(date +%y%m%d%H)}"
echo "Build number $VERSELY_VERSION_CODE"

./gradlew :core:domain:test :core:cloud:test :app:bundleRelease

bundle="app/build/outputs/bundle/release/app-release.aab"
mkdir -p ../build/Android
out="../build/Android/Versely-$VERSELY_VERSION_CODE.aab"
cp "$bundle" "$out"
echo
echo "Ready to upload: $(cd "$(dirname "$out")" && pwd)/$(basename "$out")"
echo "Play Console › Versely › Test and release › Internal testing › Create new release › upload it."

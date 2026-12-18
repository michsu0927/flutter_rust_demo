#!/usr/bin/env bash
# Build the APK and copy it to /dist (host-mounted by docker-compose).
# BUILD_MODE: release (default), debug, or profile.
set -euo pipefail

MODE="${BUILD_MODE:-release}"
case "$MODE" in
  release|debug|profile) ;;
  *)
    echo "BUILD_MODE must be release, debug, or profile (got: $MODE)" >&2
    exit 1
    ;;
esac

cd /app
flutter pub get
flutter build apk "--${MODE}"

mkdir -p /dist
cp "build/app/outputs/flutter-apk/app-${MODE}.apk" /dist/
echo "APK copied to /dist/app-${MODE}.apk"

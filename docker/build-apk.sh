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

# Fail fast with an actionable hint if an older root-owned named volume is mounted.
for cache_dir in \
  "${PUB_CACHE:-/home/builder/.pub-cache}" \
  "${GRADLE_USER_HOME:-/home/builder/.gradle}" \
  "${CARGO_HOME:-/opt/cargo}/registry" \
  "${CARGO_HOME:-/opt/cargo}/git"
do
  if [ ! -d "$cache_dir" ] || [ ! -w "$cache_dir" ]; then
    echo "Error: cache directory '$cache_dir' is not writable by $(id -un)." >&2
    echo "If you have existing Docker named volumes from an earlier build, recreate them:" >&2
    echo "  docker compose down -v" >&2
    echo "  docker compose build" >&2
    exit 1
  fi
done

cd /app
flutter pub get
flutter build apk "--${MODE}"

mkdir -p /dist
cp "build/app/outputs/flutter-apk/app-${MODE}.apk" /dist/
echo "APK copied to /dist/app-${MODE}.apk"

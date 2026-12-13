#!/bin/sh
# Apple Watch screenshots: builds the watch app for the simulator, seeds each
# demo state with the DEBUG-only `-debugWatch` launch argument (no paired phone
# needed; seeded mirrors are discarded on the next normal launch), and captures
# the bare screen, which is what App Store Connect wants for Apple Watch.
# watchOS simulators refuse status-bar overrides, so the clock is the real one.
#
#   scripts/watch-screenshots.sh [watch-udid|booted] [out-dir] [prefix]
#
# Defaults: the booted watch, docs/screenshots/, prefix "watch-".
# Store sets: Series 46mm (416x496) and Ultra 49mm (422x514).
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

DEVICE="${1:-booted}"
OUT="${2:-docs/screenshots}"
PREFIX="${3:-watch-}"
BUNDLE=me.colinwatson.beerdebt.watchkitapp
DERIVED=build/watch-screenshots
mkdir -p "$OUT"

xcrun simctl boot "$DEVICE" 2>/dev/null || true
xcrun simctl bootstatus "$DEVICE" -b >/dev/null

xcodebuild -project BeerDebt.xcodeproj -scheme BeerDebtWatch \
  -destination 'generic/platform=watchOS Simulator' \
  -derivedDataPath "$DERIVED" -quiet build
APP="$DERIVED/Build/Products/Debug-watchsimulator/BeerDebtWatch.app"
xcrun simctl install "$DEVICE" "$APP"

for state in debt credit even setup beerAdded; do
  xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$DEVICE" "$BUNDLE" -debugWatch "$state" >/dev/null
  # Beer Added dismisses itself after 4 s; catch it settled but still up.
  if [ "$state" = beerAdded ]; then sleep 2.5; else sleep 4; fi
  xcrun simctl io "$DEVICE" screenshot "$OUT/$PREFIX$state.png" >/dev/null 2>&1
  echo "$OUT/$PREFIX$state.png"
done

# Leave the app with real (empty) books on its next launch.
xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true

#!/bin/bash
# Takes the raw App Store pictures and films a run, on simulators. Needs a Mac with Xcode.
#   scripts/screenshots/capture.sh <git ref> <output folder> [iphone|ipad ...]
# The app is built from a throwaway copy of <git ref> with the screenshot stage added, so the
# repo itself does not change. To take only a few again: GB_SCENES="menu" GB_BOSSES="" GB_RUN_FRAMES=0 in front.
# Afterwards choose the frames and run frame.mjs.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REF="${1:?git ref}"; OUT="${2:?output folder}"; shift 2
KINDS=("${@:-iphone}")
[ $# -eq 0 ] && KINDS=(iphone ipad)
BUNDLE=nl.gridbreaker.app
WORK="$(mktemp -d /tmp/gb-shots.XXXXXX)"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
SIMS=()

cleanup() {
  for id in ${SIMS[@]+"${SIMS[@]}"}; do xcrun simctl shutdown "$id" 2>/dev/null || true; xcrun simctl delete "$id" || true; done
  rm -rf "$WORK"
}
trap cleanup EXIT

mkdir "$WORK/src"
git -C "$HERE/../.." archive "$REF" | tar -x -C "$WORK/src"
python3 "$HERE/inject.py" "$WORK/src"
xcodebuild -project "$WORK/src/App/GRID_BREAKER.xcodeproj" -scheme GRID_BREAKER -sdk iphonesimulator \
  -configuration Release -destination 'generic/platform=iOS Simulator' -derivedDataPath "$WORK/dd" \
  CODE_SIGNING_ALLOWED=NO build > "$OUT/build.log" 2>&1 || { grep -E 'error:' "$OUT/build.log"; exit 1; }
APP="$(find "$WORK/dd/Build/Products" -maxdepth 2 -name 'GRID_BREAKER.app' | head -1)"

launch() { # simulator, scene
  xcrun simctl terminate "$1" $BUNDLE 2>/dev/null || true
  SIMCTL_CHILD_GB_SHOT="$2" SIMCTL_CHILD_GB_SKIP_AUDIO_INIT=1 xcrun simctl launch "$1" $BUNDLE \
    -AppleLanguages "(en-US)" -AppleLocale en_US > /dev/null    # 2,480 and not 2.480 on a Dutch Mac
}
snap() { xcrun simctl io "$1" screenshot --type=png "$2" > /dev/null 2>&1; }

for KIND in "${KINDS[@]}"; do
  case $KIND in
    iphone) TYPE="${GB_IPHONE:-com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max}" ;;         # 1320 x 2868
    ipad)   TYPE="${GB_IPAD:-com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB}" ;;    # 2064 x 2752
    *) echo "iphone or ipad"; exit 1 ;;
  esac
  SIM="$(xcrun simctl create "GB shots $KIND" "$TYPE")"; SIMS+=("$SIM")
  xcrun simctl boot "$SIM"; xcrun simctl bootstatus "$SIM" > /dev/null
  xcrun simctl install "$SIM" "$APP"
  DIR="$OUT/$KIND"; mkdir -p "$DIR"
  for SCENE in ${GB_SCENES-menu campaign daily modifiers cyberdeck cosmetics}; do
    launch "$SIM" $SCENE; sleep 5; snap "$SIM" "$DIR/$SCENE.png"
  done
  for JOB in ${GB_BOSSES-4 8 12 16}; do
    launch "$SIM" "boss:$JOB"; sleep 2
    for i in $(seq -w 1 "${GB_BOSS_FRAMES:-10}"); do snap "$SIM" "$DIR/boss$JOB-$i.png"; sleep 0.4; done
  done
  if [ "${GB_RUN_FRAMES:-90}" != 0 ]; then
    launch "$SIM" breach; sleep 2
    for i in $(seq -w 1 "${GB_RUN_FRAMES:-90}"); do snap "$SIM" "$DIR/breach-$i.png"; sleep 0.5; done
  fi
  if [ "${GB_FILM:-0}" != 0 ]; then
    launch "$SIM" breach; sleep 1
    xcrun simctl io "$SIM" recordVideo --codec=h264 --force "$DIR/film.mov" & FILM=$!
    sleep "$GB_FILM"; kill -INT $FILM; wait $FILM || true
  fi
done
echo "Raw pictures in $OUT"

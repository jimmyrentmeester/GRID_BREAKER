#!/bin/bash
# Collect the page and the app's own audio files in one folder, and serve it if asked.
#   prototypes/sound/serve.sh OUT_DIR [port]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); out=$1
mkdir -p "$out/music"
cp "$here"/{index.html,play.html,sound.js} "$out/"
cp "$here"/../../App/GRID_BREAKER/Music/*.mp3 "$out/music/"
python3 "$here/sprite.py" "$here/../../App/GRID_BREAKER/Sounds" "$out"
if [ -n "${2:-}" ]; then python3 -m http.server "$2" --directory "$out"; fi

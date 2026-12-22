#!/bin/bash
# Render the three directions into a web folder: OUT/kits/<direction>/{music/*.mp3,sfx.flac,sfx.json}
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); out=$(mkdir -p "$1" && cd "$1" && pwd)
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
python3 "$here/render.py" "$work"
for dir in "$work"/*/; do
  kit=$(basename "$dir"); mkdir -p "$out/kits/$kit/music"
  for f in "$dir"music/*.wav; do echo "$f"; done | xargs -P 4 -I{} sh -c \
    'ffmpeg -v error -y -i "$1" -c:a libmp3lame -q:a 2 "$2/$(basename "$1" .wav).mp3" </dev/null' _ {} "$out/kits/$kit/music"
  python3 "$here/../../../prototypes/sound/sprite.py" "$dir/sfx" "$out/kits/$kit"
done
du -sh "$out"/kits/*

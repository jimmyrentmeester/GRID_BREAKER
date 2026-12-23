#!/bin/bash
# Render the soundtrack and the effects, and put them where the app bundles them.
#   scripts/sound/build.sh            (needs python3 with numpy, numba, soundfile; and ffmpeg)
set -euo pipefail
cd "$(dirname "$0")"
app=../../App/GRID_BREAKER
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

python3 music.py "$work/music"
python3 sfx.py "$work/sfx"
python3 pack.py "$work"

mkdir -p "$app/Music" "$app/Sounds"
rm -f "$app"/Music/*.mp3 "$app"/Sounds/*.flac
for f in "$work"/loops/*.wav; do echo "$f"; done | xargs -P 4 -I{} sh -c \
  'ffmpeg -v error -y -i "$1" -c:a libmp3lame -q:a 2 "$2/Music/$(basename "$1" .wav).mp3" </dev/null' _ {} "$app"
for f in "$work"/sfx/*.wav; do echo "$f"; done | xargs -P 4 -I{} sh -c \
  'ffmpeg -v error -y -i "$1" -c:a flac -compression_level 12 "$2/Sounds/$(basename "$1" .wav).flac" </dev/null' _ {} "$app"
python3 music.py --beats "$app/Music/beats.json"
du -sh "$app/Music" "$app/Sounds"

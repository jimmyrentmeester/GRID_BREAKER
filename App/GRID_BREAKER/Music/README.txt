GRID_BREAKER: the soundtrack
============================

These files are generated. Do not edit them by hand: change scripts/sound/music.py and
run scripts/sound/build.sh.

Four tracks (skyline, undertow, kernel, warden) of six loops each, plus one shared danger
loop. All of them run at 126 BPM in A minor and start on the same sample, so the game can
open and close layers while you play. Every file repeats itself for 8192 frames past both
ends; the player cuts out exactly the bars in between, which is why the loops have no gap.

The names matter: App/GRID_BREAKER/Audio/Soundtrack.swift looks for <track>_<layer>.mp3.
The whole folder is bundled. The effects are in ../Sounds.

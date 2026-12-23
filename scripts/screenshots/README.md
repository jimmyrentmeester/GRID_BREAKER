# App Store pictures

The pictures come from the real app, played by a bot, and can be taken again in one go whenever a screen changes.

1. On a Mac: `scripts/screenshots/capture.sh main /tmp/gb-raw`. It builds a throwaway copy of `main` with a small stage added
   (`inject.py`, `Shot.swift`), so nothing of it ends up in the app. `GB_FILM=60` in front also films a run for the app preview.
2. Choose the best frames and save them as `docs/screenshots/2.0/raw/<iphone|ipad>/<name>.jpg`, with the names in `frame.mjs`.
3. `node scripts/screenshots/frame.mjs` puts the headlines on and writes 1320 x 2868 (iPhone) and 2064 x 2752 (iPad).
4. `node scripts/screenshots/og.mjs` redraws the link preview of the landing page from the same pictures.
5. The app preview: bring the best 27 seconds of the film to 30 fps at 886 x 1920 (iPad 1200 x 1600), then
   `python3 scripts/screenshots/preview.py iphone film.mp4 out.mp4`. It drops stalled frames and adds the sound.

If `inject.py` stops with "expected once, found 0 times", the app changed at that spot: update the hook.

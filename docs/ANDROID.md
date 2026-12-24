# The Android app

The whole of version 2.0 as a native Kotlin app (Android 8 and up), for friends. Why it is built this way: D42.

| Folder | What | Comes from |
|---|---|---|
| `app/.../core` | the rules of every mode, the save, the music's choices | `Core/`, line by line |
| `app/.../ui` | scene, screens, menus (Compose) | `UI/` |
| `app/.../sound` | mixer, effects, limiter, resampler | `Audio/LoopMixer.swift` |
| `app/.../platform` | OpenGL ES 3, speaker, haptics, files | new |
| `app/src/main/assets/shaders` | the stage | `BreachShaders.metal` |
| `desk` | runs all but `platform` on any computer | |
| `phonetest` | plays the installed app through adb | |

Sounds, music, their beats, the badges of the rap sheet and `takedown_demos.json` are taken from `App/GRID_BREAKER` during the build.

## Checking
- `cd Android/desk && gradle run --args="check <repository>"`: replays the recorded games of `scripts/breach`, the campaign
  examples, daily and Protocol games, and the tutorial. Run it after every change to the rules, on either side.
- `--args="shots <repository> <folder> [prefix]"`: draws every screen, without the stage behind it.
- `--args="listen <folder>"`: measures the mixer. The folder holds the music as raw 16-bit stereo, made with ffmpeg.
- `.github/workflows/android.yml` runs `check`, builds the APK, and has `phonetest/play.py` play it on five emulators.

## Building and signing
`cd Android && gradle :app:assembleRelease` gives an unsigned APK. Raise `versionCode` for every copy that goes out.
Sign it with `apksigner` and the one permanent key. The key is not in this repository and never may be: the repository is
public. Without that same key nobody can update without losing their progress.

# ROADMAP — GRID_BREAKER

Milestones end with a running, watchable artifact (ground-truth Part 4.5). One
scoped slice per session.

## ⏳ v2.0 — BREACH (2026-12-22)
New flagship mode, Metal world, all screens and the tutorial in one style (Runs #111–115, on a branch).
Version is 2.0 (the 1.3.3 train is closed, so its builds are refused by App Store Connect).
The campaign is TAKEDOWN (Run #125, `docs/TAKEDOWN.md`): sixteen jobs with a rule of their own, four bosses.
The shop is the Loadout (Run #129, D36): looks that show in every mode, cores to earn, and a start exploit per maxed upgrade.
Next: TestFlight build from the branch, feel pass on a real iPhone, balance, store screenshots, release.
The other modes move to BREACH in three steps (D35): 1. Daily hack (Run #128, in main), 2. run modifiers, leaderboard and
achievements to BREACH and Endless as a smaller "Classic" (Run #130, D37, in main), 3. Protocol as a run of Takedown jobs (Run #131, D38, built).
Onboarding for new and returning players: Run #134, D40.
Release preparation (Run #136): texts, picture stage and landing page are ready; final pictures wait for the last screens.
Before the release: create the leaderboards `nl.gridbreaker.lb.breach` (classic) and `nl.gridbreaker.lb.dailybreach` (recurring, daily) in App Store Connect.

## ⏳ Android for friends (2026-12-22)
The whole of 2.0 as an APK (Run #138, D42, `docs/ANDROID.md`), level with the iPhone since Run #141. Next: a first real phone, then what that turns up.
Later ideas: Google Play, online scores.

## ⏳ v1.3.3 — ASO-ronde (2026-10-04)
Store-only release: en-GB + nl-NL listings en nieuwe screenshotvolgorde (`docs/ASO-audit-2026-10.md`).
Versie staat in App Store Connect op `MANUAL`; wacht op Xcode Cloud-build → koppelen → indienen.
Daarna: nameting per land; volgende ronde en-US keywords (`whack,mole`), captions, evt. ja/es-MX.

## ✅ v1.2 — LIVE on the App Store (2026-06-22)
Shipped: PROTOCOL mode (Runs #88–95, `docs/PROTOCOL_MODE.md`), the in-game Codex, iPad
full-screen scaling, and post-launch fixes. **Game Center is fully working in v1.2**
(leaderboards + the 13 achievements verified live). Universal iPhone + iPad build.

PROTOCOL ramp numbers on main (tune in `GameConfig.protocolMode()` if play reveals issues):
- Objective gap: 5.5 s → 2.5 s floor (compression 0.010). At score 30 ≈ 4.1 s, 60 ≈ 3.0 s.
- Overrun cadence: 1.6 s → 0.75 s floor (compression 0.008). At score 50 ≈ 1.07 s.
- DAEMON SET size: always 2 at score 0; 2–3 at score 15; 2–4 at score 30.
- DMZ zone size: always 2 at score 0; 2–3 at score 20; 2–4 at score 40.

## ✅ Campaign 2.0 + growth features — BUILT (Runs #101–105)
Slices 1 to 3 were replaced by TAKEDOWN in 2.0.
All five slices from `docs/CAMPAIGN_REDESIGN.md` are built + verified (build + deterministic
`scripts/enginecheck/*`, on-device where visual):
1. **Chapters + slower pacing** — 16 cores / 4 chapters, one new mechanic per chapter.
2. **PROTOCOL bosses** — each chapter finale runs a DAEMON SET / DMZ PURGE objective.
3. **Star/mastery** — per-core ★/★★/★★★ (flawless = pure skill), shown on level select + win.
4. **Daily-share card + streak** — Wordle-style ShareLink + consecutive-day streak (growth loop).
5. **Endless run modifiers** — optional challenges → more Credits (leaderboard stays fair).

Strategy docs: `docs/CAMPAIGN_REDESIGN.md`, `docs/GROWTH_AND_INCOME.md` (marketing/income plan).

**Curve validated** (Run #106): `scripts/enginecheck/campaignsim.swift` — a multi-skill
reaction-time player-sim. STRONG/GOOD clear all 16; CASUAL clears through core 15, the finale
is a real wall. Cores 1–14 comfortable for everyone → the gentler pacing landed; challenge sits
in the finale + the ★ stars. Re-run after any `Campaign.cores` retune.

**Pending before the next App Store version:**
- On-device feel pass of the whole update; bump version; submit.
- Execute the growth plan (the priority lever — installs are dipping): the daily-share loop +
  short-form video + an Apple featuring nomination.

## ✅ M0 — Scaffold + docs (done)
- New repo, hand-authored Xcode project (iOS 17, portrait, dark).
- Core value types: `NodeType`, `GridNode`, `Cyberdeck`/`CyberdeckUpgrade`,
  `GameConfig`/`GridSize`. Engine stub with the M1 contract.
- Neon theme tokens + placeholder title screen. Builds + runs (screenshot verified).
- Vendored `GAME_GROUND_TRUTH.md` (binding) + the design brief PDF.

## ✅ M1 — Playable grid (the core loop, no juice yet) (done)
The vertical slice that proves the loop. **GridEngine is the authority.**
- `GridEngine` + `SeededRNG`: seeded spawn (position + type), per-frame
  `tick(deltaTime:)`, `handleTap(cellIndex:)`, expiry, RAM drain, score,
  exponential lifespan + spawn-cadence compression, active-node ceiling (§10.3).
- `SessionSnapshot` + `GameEvent` stream + `@MainActor @Observable` `GameViewModel`
  driven by `TimelineView(.animation)` (no UIKit display-link plumbing).
- Grid view (3×3), full-cell tap = generous hitbox; standard / armored (2-hit,
  breached state) / firewall bomb (explode-on-touch only). HUD: RAM bar + score.
  Game-over overlay (RECONNECT / JACK OUT). Title screen JACK IN → session.
- **Verified:** clean build; on-device grid + draining RAM bar + bomb sprite
  (screenshot); headless deterministic sim (seeds 42/1337/999999 run a full 60 s,
  bomb-tap → instant firewallHit, same-seed determinism confirmed).

## ✅ M2 — Game feel & juice (done)
All flourishes traced to a real `GameEvent` via `GameViewModel.process(_:)`:
- Hit-flash (white, ~2-frame) + neon particle burst on decode (cyan standard /
  gold armored); floating "+N" score pop. Breach/miss/shield/bomb each get a styled
  effect. `UI/Juice.swift`.
- Hit-stop (~80 ms) on armored kill, ~60 ms on bomb (engine advance frozen in VM).
- Screen-shake (`ShakeEffect` GeometryEffect) on firewall hit.
- Micro-haptics: light decode / medium+stop armored / rigid miss / soft breach /
  error notification on bomb+game-over.
- RAM bar ghost layer (slow trail behind fast live fill). Button press micro-dip.
- Reduced-motion gating (snaps off flash/particles/shake/hit-stop).
- **Verified:** clean build; on-device capture of an armored decode mid-burst
  (flash + gold particles + "+2", score=2, RAM refilled, bomb left untapped).
  Shake/hit-stop ride the same verified event pipeline.

## ✅ M3 — Fever Mode (done)
- Engine: combo tracking (decode +1, reset on miss/daemon-expiry), fever trigger at
  `feverComboThreshold` (8) → hazards vanish (bombs removed), golden-only dense
  spawns (`feverSpawnInterval`/`feverActiveNodes`), score ×`feverScoreMultiplier`
  (2), `feverDuration` (4 s) window then auto-end. New events `feverStarted`/
  `feverEnded`; snapshot exposes combo/threshold/feverActive/feverFraction/multiplier.
- UI: combo meter (COMBO n/8 → FEVER), HUD ×2 badge, gold `FeverAtmosphere` overlay,
  `FeverBanner` with shrinking window bar, golden bonus-node sprites, success haptic
  on fever start.
- **Verified:** clean build; headless sim (4 seeds: fever triggers 4×/45 s, each
  exactly 4.0 s, ends cleanly, ×2 lifts perfect-play score to ~130 vs ~87 baseline);
  on-device capture of full fever state (banner, ×2, gold atmosphere, gold nodes,
  score burst). No-bombs-during-fever enforced in `spawnNode`.

## ✅ Balance pass (done, between M3 and M4)
Data-driven retune of `GameConfig` (spawn cadence, node count, lifespan, RAM
economy) via the headless realistic-player sim. Fixed the sparse early game: first
fever ~5 s, lively board, ~1–2 min sessions with a skill ceiling. See D10 / Q3.

## ✅ M4 — Meta progression (done)
- `GameStore` (@Observable): authority for meta-state, persists JSON to UserDefaults.
  Credits paid once on game-over (`credits(forScore:)`), leaderboard (top 5),
  `purchase()` spends credits with deterministic geometric cost scaling.
- `SaveData`/`HighScoreEntry` with **tolerant decoding** (custom `init(from:)` +
  body `CodingKeys` → missing fields fall back to defaults; old saves survive).
- Upgrades applied to sessions: RAM capacity (ramLevel), shield charges
  (shieldLevel), extra decode time (decodeSpeedLevel → `decodeTimeBonus`).
- UI: menu hub (JACK IN / CYBERDECK / TOP RUNS + BEST), `CyberdeckView` (level pips,
  affordable/maxed buy buttons), `HighScoresView`, game-over screen shows credits
  earned + NEW HIGH SCORE.
- **Verified:** clean build; headless (economy, leaderboard cap, Codable round-trip,
  back-compat decode of an old partial save); on-device (Cyberdeck 800 CR + scores
  persisted across relaunch; game-over "+1 CR" / NEW HIGH SCORE). Temp seed/demo
  reverted.

## ✅ M5 — Audio & polish (done)
- `AudioEngine` (AVAudioEngine, asset-free synth): sharp analog SFX rendered into
  PCM buffers — decode discharge, heavier armored decode, breach tick, miss glitch,
  firewall detonation, fever sting, game-over descent, UI blip; played via a
  6-node pool so rapid hits overlap. Driving darksynth loop (~130 BPM, A-minor saw
  bass + sub + sparse arp), looped. `.ambient` session (respects silent switch).
- All SFX traced to the same `GameEvent` stream in `process(_:)` (alongside haptics).
- Persisted SOUND ON/OFF toggle (SaveData.soundEnabled, menu button); UI blips.
- Generated neon app icon (CoreGraphics 1024² — 2×2 grid, one glowing target node).
- **Verified:** clean build; engine starts on-device (`run=Y`) with non-silent
  buffers (decode/bomb/music peaks 0.42/0.59/0.19) via temp diagnostic (reverted);
  menu shows the SOUND toggle. NOTE: actual speaker output needs a human listen on
  a real device — simulator audio can't be captured via CLI.

## ✅ Vertical slice — Definition of Done
The brief's first-slice DoD is met (sans the planned web high-score backend, which
is out of hobby scope): one playable grid, 3 daemon types with distinct behavior,
HUD, fever, Credits→Cyberdeck upgrade loop, local high scores, full juice + audio.

## ✅ Campaign mode (done, post-slice)
10 hand-tuned **time-attack** data cores (reach target score before the RAM
countdown empties — decodes don't refill in campaign; the Decode-Speed upgrade is
the only refill). Difficulty scales via per-core `difficultyBias` (faster pace) +
rising targets, sim-tuned so early cores clear on a starter deck and late ones
need skill/upgrades. Shared economy (cores pay Credits; upgrades apply). Level
select with lock/clear states, in-session target HUD, CORE CRACKED / INTRUSION
FAILED screens, persisted progress. See D13.

## ✅ Balance audit + hardening (post-release-prep) (2026-06-11)
Full-codebase review + headless sim audit (D23, Run #69). Endless gains a real
late-game ceiling (drain ramp, refill decay, fever-threshold ramp — campaign/Flow
untouched), fever stays dense on the 4×4 grid, worm hop/tap races resolve in the
player's favor, plus small hardening fixes (spawn-debt clamp, dead config removed,
cached notch check, cancellable countdown, music-queue wrap). Shipped + live since v1.2.

## ✅ Game Center — global boards + achievements (LIVE in v1.2)
Report-only GameKit layer (`Services/GameCenterService.swift`, Run #75): optional auth,
endless + daily leaderboards, 13 achievements from the verified `GameEvent` stream.
**Configured in App Store Connect and verified working live in v1.2** (auth sheet,
access point, leaderboards, achievement banners).

## ✅ iPad layout — fixed in v1.2
The phone-width-column problem is resolved: the regular size class now scales content to
the full iPad canvas (GeometryReader + scaleEffect), and the App Store iPad screenshots
(`docs/screenshots/ipad-13/`) were re-shot full-screen. Universal build shipping in v1.2.

## ✅ RAM-as-environment: screen-edge containment frame (merged to main, Runs #96–100)
Optional RAM visualisation: a draining screen-edge "containment frame" that follows the
device's rounded corners — lit at full RAM, burns down by splitting at top-centre and
descending both sides to meet at the bottom at 0 (colour cyan→gold→red), re-lights a segment
on each decode, with an upward bottom glow (gold→red) from ~⅔ through the gold band and a red
pulse at critical. Toggle: SETTINGS ▸ DISPLAY ▸ "RAM BACKGROUND" (default on); the slim top
bar stays as the precise readout. Also fixed a score-block layout shift that could resize the
grid. **Pending (maintainer):** on-device feel pass + decide whether it stays default-on for
the next App Store version.

## 🔶 Android port — done (not published)
Skip (skip.tools) transpiled port at `~/GRID_BREAKER/GridBreakerSkip`, full parity within
Skip's limits (see `docs/ANDROID_PORT.md`): deterministic engine, all screens, audio +
haptics, Canvas-free tap-trails/particles. Signed release APK/AAB build. **Pending
(maintainer):** Play Store Developer account + listing + on-device audio listen before
publishing. Keystore is local + gitignored — back it up off-repo.

## ✅ Cosmetics 2.0 — BUILT (2026-07-01/02, on main; ships as the free update after v1.3)
Analysis 2026-06-27 (docs/MONETIZATION.md "Cosmetics 2.0"): the cosmetics layer is too
thin as a retention layer and as a base for any later paid tier. Slices, in order:
1. ✅ **Prestige unlocks** (built 2026-07-01; earn-only, fulfils the `Campaign.swift`
   "stars only ever unlock cosmetics" promise): 12★ Chrome trail · 24★ Circuit palette ·
   48★ Monolith Gold palette · 7-day daily-streak Daybreak trail. Pure rule = `Prestige`
   in `Campaign.swift` (checked by `enginecheck/prestige.swift`); sweep = `PrestigeUnlocks.
   sync` on launch + every menu return (retroactive, permanent — a lapsed streak never
   revokes); shop rows show a transparent goal + progress chip ("18/24★"); gold
   auto-dismissing unlock toast. Deferred from this slice: the **Monolith alternate app
   icon** (16/16 cores) — needs icon assets + Info.plist/pbxproj work — and the "animated"
   ambition for Monolith Gold (an animated-palette system touches every view; shipped as a
   rich static gold instead). 👤 on-device feel pass pending.
2. ✅ **Live palette preview** (built + sim-verified 2026-07-02): tapping any unowned
   palette re-themes the WHOLE screen (incl. RootView backdrop — also fixed the latent
   staleness where even an equip didn't recolor the backdrop until a screen change);
   a PreviewStrip explains the gap ("NEED 240 MORE CR" / prestige goal + progress) with
   an END control; affordable rows get the confirm dialog ON TOP of the live preview
   (informed purchase); trail rows give the same feedback via a transient notice.
   Preview always reverts on cancel/end/back (verified in simulator: Inferno preview +
   dialog + cancel-restore, Circuit prestige preview + goal strip + end-restore).
3. ✅ **Node glyph sets** (built + sim-verified 2026-07-02): a third CR category. A
   `GlyphSet` maps node type → glyph (SF Symbol or a mono-font text character — no
   assets); colors/rings/behavior and functional signage (fever bolt, power-ups,
   set numbers) never reskin, and the firewall glyph stays danger-shaped in every set.
   Catalog: Classic (free) · Retro LCD 700 CR (▦▣▲) · Runes 800 CR (ᚠᛟᛉ) · Neo-Tokyo
   900 CR (デ閉危 — 閉/開 closed/open shell, 危 danger). Shop swatch shows the real
   glyphs in-color. Verified in-sim: bought + equipped Neo-Tokyo, board renders デ/閉
   nodes in a live run; runes/kanji render in system font (no fallback boxes).
4. ✅ **Shop tabs + Monolith app icon** (built + sim-verified 2026-07-02): the shop now
   has PALETTES / TRAILS / GLYPHS / ICONS tabs (the catalog outgrew one scroll). The
   **Monolith Gold alternate app icon** (earn-only, 16/16 cores) ships as an
   `AppIconMonolith.appiconset` generated by the parameterized `scripts/makeicon.py`
   (`gold` style; `classic` output stays byte-identical to the shipped icon) +
   `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`. Equip state lives in iOS itself
   (`UIApplication.alternateIconName`); ownership (`ownedIconIDs`) rides the prestige
   sweep. Verified end-to-end in-sim with a campaignProgress=16 save fixture: sweep
   grants → ICONS tab shows Owned → EQUIP → iOS confirm alert → gold icon on the home
   screen. Remaining idea (explicitly out of scope): animated Monolith Gold palette.
   No rarity tiers — ever.

**👤 Pending:** an on-device feel pass over the whole Cosmetics 2.0 update (prestige
toast, live preview, glyph readability at speed, icon switch) before it ships.

## Monetization (planned — see docs/MONETIZATION.md + docs/GROWTH_AND_INCOME.md)
Free, **no ads**, no pay-to-win ever. **Small Business Program: already enrolled** (15%).
Revised sequencing (2026-06-27): **no IAP in or right after v1.3** (featuring window +
the DSA trader switch publishes a permanent public address — a €120–360/yr virtual-office
cost that dwarfs realistic tip revenue; that address gate decides the timing). Then:
Phase 1 tip jar (consumables, SPONSOR tag only — the reinstall rule) once there are real
actives and an address answer; Phase 2 = ONE restorable **Supporter Pack** (€4.99,
patronage model) instead of loose theme packs, only if tips show signal.

## Later (out of current scope)
Web-WASM demo + backend proxy for high-score sync. Optional balance follow-up: reduced
credits on daily-challenge replays (B4 — only if seed-farming shows up in the wild).

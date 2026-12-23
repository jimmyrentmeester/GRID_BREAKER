# DECISIONS — GRID_BREAKER

Design & tech decisions with rationale. Append new ones; don't rewrite history.

## D1 — Stack: iOS-first SwiftUI (not Compose Multiplatform)
**2026-06-07.** The brief recommends Compose Multiplatform (Kotlin). Overridden in
favor of native SwiftUI because the maintainer's skillset and other projects are
Swift, the budget is €0/solo, and CMP would mean learning a new language+toolchain.
Cross-platform stays possible later (Skip keeps Swift; CMP would be a rewrite) — the
`Core/` spec is kept platform-agnostic so a port reuses it (ground-truth Part 0/4).

## D2 — Brief's commercial framing treated as aspirational
**2026-06-07.** €5k/sprint, €25k cap, 2-person team, ads/IAP, marketing web demo,
backend proxy = AI-generated padding in the brief. Build at real hobby scale; revisit
only on explicit request.

## D3 — Authority is the local client engine
Per brief §10.3 and ground-truth Part 1.1: reflex gameplay can't tolerate network
latency on hit registration, so the device engine is the single source of truth. No
server in the gameplay loop. (A future web build would add a proxy only for high-score
sync — out of scope now.)

## D4 — Deterministic mechanics, seeded-procedural spawns
Mechanical properties + upgrade scaling are hardcoded for fairness/repeatability;
spawn position & type use a difficulty-seeded PRNG (brief §10.3). A seed → identical
replay, which enables free deterministic QA later (ground-truth Part 5.1).

## D5 — Firewall bombs explode only on touch
Natural expiry is always safe (brief §10.3 anti-frustration rule). Encoded in
`NodeType.firewallBomb` (requiredTaps 0, not harvestable).

## D7 — Frame loop via TimelineView(.animation), not CADisplayLink
**2026-06-07 (M1).** The engine is advanced once per frame from
`TimelineView(.animation)`'s date via `onChange` (runs outside the render pass, so
no "modifying state during update"). Chosen over a `CADisplayLink`/NSObject driver
to avoid UIKit plumbing and keep the loop pure-SwiftUI. dt is clamped to ≤1/20 s so
a stall can't teleport the simulation. Revisit only if frame pacing proves jittery.

## D8 — Generous hitbox = whole cell tappable
**2026-06-07 (M1).** Instead of a 1.2× sprite-sized hitbox, the entire grid cell is
the tap target and the sprite is drawn inset (~0.7×). Same effect as brief §10.7
(forgiving touch) with simpler, drift-free hit-testing. `GameConfig.hitboxPadding`
is retained for any future precise hit-testing.

## D9 — Juice fed only from engine events, queued via effectSeq
**2026-06-07 (M2).** All visual/haptic feedback is produced in
`GameViewModel.process(_:)` from the engine's `GameEvent` stream — never guessed in
the view (skill §5 / Part 2.5). Effects are queued and the overlay drains them on an
`effectSeq` counter change (avoids unbounded array growth and view/VM write races).
Hit-stop lives in the VM (it owns the frame loop); particles/flash/shake are pure
view. Reduced-motion snaps the motion-heavy parts off.

## D10 — Balance pass (data-driven via headless sim)
**2026-06-07.** Fixed the sparse early game (Q3) using the deterministic headless
sim with realistic-player models (reaction 0.20–0.36 s, taps most-urgent harvestable,
never bombs) over 5 seeds × 180 s (ground-truth Part 5.3). Changes in `GameConfig`:
- Spawn cadence: `baseSpawnInterval` 0.85→0.50, `minSpawnInterval` 0.30→0.20,
  `spawnCompression` 0.0035→0.0045.
- Node count: `targetActiveNodes` start 1→**2** (`max(2, min(cells-1, 2 + score/8))`).
- Lifespan: `baseNodeLifespan` 1.6→1.35, `minNodeLifespan` 0.45→0.50,
  `lifespanCompression` 0.0025→0.0030.
- Economy (skill ceiling): `bonusStandardDecode` 1.2→1.05, `bonusArmoredDecode`
  2.0→1.8.

Result: first fever ~5 s (was never reachable in casual screenshots), board density
avgNodes 1.8–2.4 for normal play (was 0.5–1.2), casual session ~78 s and good play
dies ~168 s (a real ceiling), within the brief's 60–120 s target. A perfectly
metronomic 0.20 s player still survives — acceptable (no human sustains that).

## D11 — Persistence: UserDefaults JSON + tolerant decode
**2026-06-07 (M4).** Save data (Cyberdeck + high scores) persists as JSON in
UserDefaults via `GameStore` (the meta-state authority). Not abstracted behind a
protocol seam yet — pragmatic for a single local store; revisit if a second backend
(e.g. iCloud/web sync) appears. **Gotcha:** Swift's synthesized `Codable` does NOT
apply property defaults for missing keys — an old save lacking a newer field would
fail to decode and (via `try?`) wipe progress. Fixed with custom `init(from:)` (in
extensions, to keep memberwise inits) + `CodingKeys` declared in the type body
(declaring `CodingKeys` inside the extension crashed the compiler). Verified by
decoding an old partial save → missing fields default correctly.

## D12 — Audio: synth SFX engine + MP3 music, shared singleton
**2026-06-07 (M5; music revised same day).** `AudioEngine.shared` (singleton —
audio is a global service) with `.ambient` session (respects silent switch, mixes
politely) and fully defensive start (game plays on silently on failure).
- **SFX:** synthesized into PCM buffers at launch, played via AVAudioEngine + a
  6-node pool. Asset-free (€0 ethos).
- **Music:** the player's own **MP3 files**, dropped into the bundled `Music/`
  folder (a folder *reference* in the project → any `.mp3` inside is bundled with
  no code/project change). `MusicPlayer` (AVAudioPlayer + delegate) shuffles the
  tracks on launch (random first) and advances to the next on finish, reshuffling
  after the last. (Replaced the original synth music loop on user request.)
**Caveat:** simulator speaker output can't be captured via CLI — engine start,
non-silent SFX buffers, mp3 load/play and the shuffle/advance loop are verified
programmatically; final mix quality is a human device-listen (Q6).

## D13 — Campaign is a time-attack (RAM-as-countdown), not grind
**2026-06-07.** Per the brief ("reach a target score within the time limit") and
the user's "consult ground truth" steer. First tried RAM-as-clock WITH the normal
decode refill → the headless sim showed 100% wins on every core even on a starter
deck (a competent player refills faster than RAM drains → immortal → any target is
grindable). So campaign cores use `GameConfig.campaign(timeBudget:)`: RAM is a true
countdown (no decode refill; the Decode-Speed upgrade is the only refill, keeping it
meaningful), and you race to the target. Picked over a separate second countdown
clock because two depleting bars split attention in a reflex game (game-feel: one
dominant gauge; ground-truth Part 1.4 visible-growth clarity). Difficulty per core =
`difficultyBias` (faster pace) + target + time budget, sim-tuned. Shared economy
(Credits + upgrades apply in both modes) per ground-truth's visible-growth/direction
emphasis; cores pay Credits win or lose so progress never hard-stalls.

## D14 — Dynamic Island: frame it, don't render into it
**2026-06-07.** Researched using the Dynamic Island for live score/time. Finding:
**you cannot draw app content inside the Island pill while your app is in the
foreground** — a Live Activity's compact Island presentation only appears once the
app is backgrounded (ActivityKit; Apple HIG). So live score-in-the-pill during play
is impossible. Chosen approach: lay the HUD out to *frame* the Island — SCORE (left)
and RAM time (right) pinned to the top, flanking the pill (status bar is hidden
in-game so the strip is free). Detect a real top inset (`safeAreaInsets.top >= 40`,
via the key window) → only flank on Island/notch devices; flat-top devices (e.g. SE)
keep score/RAM inline in the HUD so nothing overlaps or is lost. A between-runs Live
Activity (Option B) was considered but deferred (needs a widget extension +
entitlement, and only shows when not playing — awkward for a reflex/time-attack game).

## D15 — Flow (chill) mode: failure-free, flat-pace, calm presentation
**2026-06-07.** Designed for flow (the channel between anxiety and boredom). Removed
every anxiety source (RAM never drains → no death; no firewall bombs; no miss
penalties; no difficulty escalation; no Fever spikes) but kept engagement (3 nodes
always present, armored for variety, full juice/audio + a gentle score). No win/lose
→ you leave via pause→QUIT (time-distortion / play-as-long-as-you-like). Decoupled
from the economy (no Credits, no leaderboard) to keep it pure. Implemented entirely
via `GameConfig.chill()` + two engine hooks (`feverEnabled`, `fixedActiveNodes`) and
a `chill` UI flag (calm HUD, soft misses, slow `ChillAtmosphere`). Reuses the whole
engine — no separate game loop.

## D16 — Cosmetics: palettes via NeonTheme.current (Credit sink)
**2026-06-07.** Added buyable neon palettes to give Credits a use after upgrades cap
out. Implemented by making `NeonTheme`'s colors read from an equipped `Palette`
(`NeonTheme.current`) — every existing `NeonTheme.cyan/...` call site recolors for
free, no refactor. Palette swaps are infrequent and the screens are recreated on
navigation, so a non-observed static is fine (no Environment plumbing). `danger` and
text stay fixed (firewall must always read red). `GameStore` stays color-agnostic
(buy/equip by id+cost); the colour catalog lives in the UI (`Palettes`). Tap-trail
skins deferred — the system is extensible if wanted.

## D17 — Tap trail tracks touches via a simultaneous gesture
**2026-06-07.** The tap-trail cosmetic follows the finger via
`.simultaneousGesture(DragGesture(minimumDistance: 0))` on the GameView root. This
is the key choice: a simultaneous gesture recognizes ALONGSIDE the cells'
`.onTapGesture`, so it feeds the trail without consuming taps (verified on-device —
real taps still register with the gesture active). A `.gesture` (non-simultaneous)
drag would have stolen taps. Trail points fade over 0.45 s, pruned in the existing
frame loop; the layer is non-interactive. Skins live in the UI (`TrailSkins`), colors
resolve through the equipped palette, and `TrailSkins.equipped` is a static set at
launch + on equip (same pattern as `NeonTheme.current`, D16).
**Addendum (Run #24):** the renderer changed from isolated fading dots to a `Canvas`
beam that *connects* consecutive samples (tap→tap) into a fading "data stream" — in a
tap game, lone dots didn't read as a trail. The gesture/no-tap-stealing design above
is unchanged; only the drawing + per-skin style (`lineWidth`/`dashed`) evolved.

## D18 — Settings hub; reset wipes progress, not preferences
**2026-06-07.** Consolidated the loose menu buttons (SOUND, TUTORIAL) into a single
SETTINGS screen so the title stays clean and there's an obvious home for new options.
`resetProgress()` deliberately distinguishes **progress** (Credits, upgrades, scores,
cosmetics, campaign — wiped) from **preferences** (sound/haptics) and onboarding
state (`tutorialSeen`), which it preserves: a "reset progress" shouldn't silently
flip your audio off or re-show the tutorial. Guarded by the existing `ConfirmDialog`
(destructive, red). Haptics gained an on/off switch via a `Haptics.enabled` static —
the same shared-singleton/global pattern already used for audio (D12) and cosmetics
(`NeonTheme.current` D16 / `TrailSkins.equipped` D17), set at launch + on toggle.

## D19 — Endless grid escalates 3×3 → 4×4 mid-session (Q2)
**2026-06-08.** Endless steps the grid up once score ≥ `gridEscalationScore`
(default 40), rather than picking a size per session — the run gets a visible
late-game gear shift while the opening stays approachable (brief §10.3 "ceiling
grows with score"). Scoped to endless: campaign cores are hand-tuned for a fixed
3×3 (escalation would break their target/time tuning) and Flow stays a calm fixed
3×3 — both set `gridEscalationScore = nil`. Live nodes are **remapped** to the same
top-left cells (`old/3*4 + old%3`, preserving `id`+`hitsRemaining`) so they slide
into place as the grid grows instead of jumping; `gridSize` became `private(set) var`
and the change is a real `GameEvent` (`gridExpanded`) so the juice layer (haptic +
sting + animated resize) traces to engine truth, not a guess. Threshold lives in
`GameConfig` (one tunable place); verified via the deterministic headless sim + an
on-device visual check.

## D20 — Daily challenge: one shared seed per day, separate best
**2026-06-08.** The daily challenge is normal endless rules (all mechanics incl. the
new node types/power-ups) run on a **date-derived seed** (`y*10000+m*100+d`, mixed by
the engine's SplitMix64), so every player gets the identical board on a given day and
scores are comparable — leaning on the existing deterministic engine (D4) rather than
any backend. Tracked with its own best (`dailyBestScore` + `dailyBestDay`); a new day
resets the comparison. Replays reuse the day's seed (still "today's" board). It pays
Credits like endless (shared economy) but is kept **out of the TOP RUNS leaderboard**
(separate `recordDaily`, its own best) so the daily stays a distinct challenge. No
server needed now; a future cross-device leaderboard could sync `dailyBestScore` by
day key.

## D21 — Campaign: granular mechanic introduction + briefings (amends D13)
**2026-06-08.** Reworked the 10-core campaign so mechanics are introduced **one at a
time** up the ladder instead of all-at-once: each `DataCore` carries cumulative
feature gates (armored / bombs / fever / cache / worm / power-up kinds / 4×4) and
`GameConfig.campaign(for:)` builds the engine config from them (still the D13
time-attack base). Schedule: 1 standard → 2 armored → 3 bombs → 4 fever → 5 cache →
6 worm → 7 freeze → 8 overclock+purge → 9 grid-expansion → 10 finale. A `CoreFeature`
**briefing** explains the new mechanic before the run (the RAM clock is held until
JACK IN), shown only while the core is **uncleared** (uses `campaignProgress`, no new
persistence) so it's "explained when new," not every replay. Per the maintainer's
steer, levels are lengthened **mostly via targets** (25→200 vs the old 15→130) with
budgets sized so a realistic strong player clears within the clock — verified by the
headless gating+winnability sim (each core spawns only its unlocked types; all 10
clearable). Power-up kinds are gated via new `GameConfig.powerUpKinds`.

## D22 — Main menu information architecture
**2026-06-08.** Replaced the wall of 7 equal-weight, rainbow-colored buttons with a
hierarchy + grouping (menu best practices): a single prominent **JACK IN** primary CTA;
a **MODES** group (Campaign/Flow/Daily) and a **TERMINAL** shop group
(Cyberdeck/Cosmetics) as icon tiles; **TOP RUNS/SETTINGS** demoted to small dim utility
icons; and at-a-glance **stat chips** (Best/Daily/Credits). Color is restrained and
*meaningful* — cyan = play, gold = spend Credits, dim = utility — instead of a different
hue per button. One primary action, clear groups, less visual noise.

## D23 — Endless late-game pressure ("mastery = endless")
**2026-06-11.** A balance audit with a Python mirror of the engine (D10 player model,
5 seeds, 60 fps) found endless had **no skill ceiling**: good play (0.28 s reaction)
survived a 20-minute sim cap on every seed (~8.6k score), strong play ~23k, because
(a) decode refill at the difficulty floor (~3/s × 1.05 s) outruns the flat 1.0/s
drain, and (b) fever is self-sustaining — bombs vanish during fever, making the next
8-chain trivial (55% fever uptime for strong play). That also collapsed the economy:
one good run ≈ 8.6k CR vs the 20.2k CR full upgrade tree.

Fix: three deterministic levers in `GameConfig`, **endless-only** (campaign/Flow
keep them off):
- **Drain ramp** — RAM drain × min(2.5, 1 + 0.0007·score).
- **Refill decay** — per-node RAM bonus × max(0.75, exp(-0.0003·score)); the
  Decode-Speed upgrade's bonus never decays (upgrade stays meaningful late).
- **Fever threshold ramp** — +1 combo per fever triggered, capped at 12.

Philosophy chosen: **"mastery = endless"** — sim'd result: casual ~83 s (intent:
barely changed), good ~3.3 min (a real ceiling), a truly strong player can still go
on a legend run (sim-unbounded). The alternative ("everyone dies", harsher numbers
T8 in the audit) narrowed the casual↔good gap and was rejected. Milestones extended
to 16k/32k so long runs keep landmarks. Full audit + sim scripts vendored in
`docs/audit/`. Campaign curve re-validated unchanged: casual
walls at core 9, good clears all, strong full-clears — matches D13/D21 intent.
**Numbers are sim-validated, device feel-pass pending (Q7).**

## D24 — SFX redesigned: dark-cyberpunk synth family (amends D12)
**2026-06-11.** The maintainer judged the original FM/bell SFX set "too musical
arcade, not hacker" (the deferred Q6 real-device listen). Replaced all 11 SFX with a
**dark-cyberpunk synth family**, still 100% synthesized (€0/asset-free ethos, Q4):
detuned dual-saw stabs through a *closing* one-pole low-pass (the signature "dark
pluck"), sub-sine weight, tanh soft-clip warmth, dark minor fundamentals an octave
below the old set; noise only as attack transient. Functional contracts preserved:
decode still climbs 8 steps with the combo (now also opening the filter per step),
breach still resolves *upward* into the armored kill, fever is a riser not a
fanfare, game-over is a tape-stop power-down. Workflow: recipes were prototyped in
Python (`scripts/sfx_prototype.py`) and rendered to WAV for the maintainer's ears
*before* the Swift rewrite — synthesis math is 1:1 transliterable, so future SFX
iterations can be auditioned the same way. API unchanged
(`SFX` enum, `decodeSteps`, `play(_:step:)`).

## D6 — Hand-authored pbxproj
Mirrors the maintainer's PeuterGames convention (explicit file refs, `GB…` hex ids,
objectVersion 56) rather than file-system-synchronized groups, for predictable diffs.

## D25 — Game Center: report-only, optional, replaces the web backend idea
**2026-06-12 (Run #75).** Global leaderboards + achievements via GameKit instead of
the brief's web high-score backend (out of hobby scope since the vertical slice):
Apple-hosted, €0, no server, no accounts. Constraints that make it fit the
constitution: the service is **report-only** (observes finished snapshots + the
verified `GameEvent` stream; never feeds anything back into a session — engine
authority, Part 1.1, untouched); **auth is optional** (declining changes nothing;
the local top-5 in `GameStore` stays the offline truth); **Flow reports nothing**
(stake-free by design); achievements are earnable-only, never purchasable
(MONETIZATION.md hard rule). Score landmarks are endless/daily only — campaign
targets are hand-tuned, so its "score" isn't comparable. Known trade-off: scores
are client-reported and technically spoofable; with zero rewards attached this is
acceptable at hobby scope. `GKAccessPoint` shows on the menu hub only — nothing
may overlay the grid mid-run (Part 2.5 discipline applies to overlays too).

## D26 — Fever never spawns slower/sparser than the current pace
**2026-06-19 (Run #82, community bug #1).** Fever used the *fixed* `feverSpawnInterval`
/ `feverActiveNodes` constants. That's fine in endless (where the score-scaled pace
starts slow), but campaign cores carry a `difficultyBias`: their score-scaled cadence
is already faster and the board fuller than the flat fever constants. So on a biased
core, entering Fever *dropped* the spawn rate and emptied the board — a player-visible
slowdown exactly when Fever should feel like a flood (a reporter caught this). Fix:
during Fever take `min(feverSpawnInterval, scaledInterval)` and
`max(feverActiveNodes, scaledTarget)` — Fever is the faster + fuller of the two, never
the slower. No-op-or-better everywhere: endless early game keeps the old fever feel
(0.34 s / 4 nodes), and late-game endless now also gets a denser, faster fever instead
of a sparse 4 nodes once normal play already exceeds it.

## D27 — Negative events get a clear, global signal (not just a cell flash)
**2026-06-19 (Run #82, community bug #2).** Feedback was lopsided toward positive
events; a miss only produced a per-cell flash that was *white* (same as a hit) and
got lost on a busy board, and a daemon timing out had no visual at all + a soft
haptic. A reporter noted you can't tell when a miss happens as the tile rate climbs.
Fix, three parts: (1) the per-cell `.miss`/`.bomb` flash now renders **red**, not
white, so an error reads as an error; (2) a new `ErrorFlashBorder` paints a brief red
screen-edge pulse on every mistap/expiry — a global cue legible regardless of where
the miss landed; (3) `nodeExpired` now also queues a red cell flash + the border pulse
and its haptic is bumped soft→rigid, matching a mistap. All gated by `!chill` (Flow
stays pressure-free) and Reduce Motion (border shows a brief static tint, no animated
pulse; the per-cell flash snaps off as before). Honors the request literally —
"visual + rigid haptic on any negative condition" — while keeping rest-state calm.

## D28 — Game Center: diagnostics + retroactive backlog, not a code rewrite
**2026-06-19 (Run #83, community report).** A player reported leaderboards not working
in the App Store build. Audit found the **code, entitlement and IDs are all correct**
(`com.apple.developer.game-center` present; IDs match `appstoreconnect-walkthrough.md`
D6 exactly; auth + `reportRunEnd` wired). So the likely cause is **App Store Connect
config** — the boards weren't created, or aren't live yet under those exact IDs (the
service fails silently by design, `try?`, so nothing surfaced). Two-sided fix:
- **Code (this run):** (1) `gcLog` — Debug-only console trace so auth/submit/report
  outcomes are visible instead of swallowed; (2) `verifyLeaderboards()` — after auth,
  asks GC (`loadLeaderboards(IDs:)`) which of our board IDs actually exist in ASC and
  logs any MISSING — turns the #1 cause into a one-line console answer; (3)
  `submitBacklog(endlessBest:dailyBest:)` — re-submits the player's stored local bests
  on auth so scores earned before GC was reachable / before the boards went live appear
  retroactively (GC keeps only a player's highest, so re-submit is harmless; daily only
  if `GameStore` still considers it today's). All Debug-gated logging is a no-op in
  Release; shipping behavior (report-only, silent, optional) is unchanged.
- **ASC (maintainer, out of code):** verify both leaderboards exist + are live under the
  exact IDs, and that the recurring daily board is configured. The Debug run's
  `verifyLeaderboards` log confirms which side the problem is on. Note GC sandbox
  (Xcode/TestFlight) vs production (App Store) are separate score/player environments —
  a freshly launched app's production boards can lag before they populate.

## D29 — Onboarding: practice tutorial is optional; Campaign is the learn route
**2026-06-19 (Run #87, post-launch feedback).** Revises the locked ONBOARDING_PROPOSAL
decision ("all up front — a forced 3-level practice tutorial before real play"). Player
feedback: the separate practice felt thin on *explanation and practice*, and the campaign
already teaches the same mechanics better by doing (per-core briefings + real, gentle
play). Maintainer's call: lean on Campaign as the learn-by-doing route, keep the practice
as an *optional* revisit. New first-launch flow: grant the 150 starter Credits up front
(keyed off `starterCreditsGranted`, idempotent), leave the player on the menu with Campaign
flagged **START HERE** (Run #85 soft-steer), and *don't* force the practice tutorial — it
stays in Settings ▸ How to Play. The Codex (Run #85) covers "where do I re-read the rules".
Trade-off acknowledged: new players no longer get the guided meta-loop tour (CR → Cyberdeck
→ Cosmetics) automatically; the START HERE steer + the gold Cyberdeck tile + the Codex's
Cyberdeck section carry that weight instead. Migration is safe + a small fix: players who
skipped the old tutorial (so never got the payday) now receive their 150 CR on next launch.
Not done here (deliberate, larger): relocating the *guided shop tour* itself, and any
rework of the practice scenes' content.

## D25 — Q10 audio-crash: `GB_SKIP_AUDIO_INIT` debug escape hatch
**2026-09-17.** Root-caused the GRID_BREAKER-2026-09-16 iOS-27-simulator crash
(`EXC_CRASH`/`SIGABRT`, `abort()` → `_ReportRPCTimeout` → `AURemoteIO::Cleanup()`) as
a CoreAudio AURemoteIO RPC-timeout **in the iOS 27.0 simulator's audio daemon**
during `AVAudioEngine.start()`, not an app bug: reproduces (delayed, ~11 s vs ~1–3 s)
on iOS 26.5 too, and persists even when `engine.start()` is deferred a runloop tick —
ruling out a SwiftUI `.onAppear` race. Skipping `AudioEngine.shared.start()` entirely
keeps the app alive indefinitely with no other symptoms. Added a debug-only escape
hatch in `RootView.swift`'s `onAppear`: audio init is skipped only when the process
env var `GB_SKIP_AUDIO_INIT=1` is set (e.g. `SIMCTL_CHILD_GB_SKIP_AUDIO_INIT=1` before
`simctl launch`) — zero behavior change for normal launches since nothing sets that
var by default. This unblocked the Q10 Liquid-Glass main-menu check (no glass/contrast
issues found on the neon-cyberpunk tiles); modal-by-modal checks still pending. Kept
as a permanent, harmless debug tool rather than reverted, since the underlying
simulator regression isn't fixable from app code.

## D30 — BREACH becomes the front door; the tap modes stay
**2026-12-22.** The original loop (tap what lights up) has one verb and no choices inside a run.
BREACH adds both: how long to hold a line, and which exploit to install. The maintainer played the web
version and approved it, so JACK IN starts BREACH.
- **Tap modes keep their rules.** Campaign, Endless, Daily and Protocol have players, scores and
  achievements. They got the new look, not new numbers.
- **Metal, no engine.** One shader file and one renderer, no third-party code, so the app stays small.
  Views still decide nothing: the scene consumes engine events (ground truth 1.1, 2.5).
- **RAM moved from the screen edge to a bar above the grid**, the same place in every mode. This
  replaces the perimeter frame from v1.3.
- **A JavaScript twin of the engine** (`scripts/breach`) is where balance is simulated. Recorded runs
  are replayed by `scripts/enginecheck/breach.swift`; if the two drift, the check fails.
- **Fever is a rush, not a skip** (same day, after the maintainer dived too fast on build 18). The balance bots let go
  too early to show it; a bot that waits for long lines, as a good player does, broke 41% of its cores with one or two.
  Early cores are now tougher (480, growing 1.34 per layer instead of 260 and 1.44), Fever pays ×1.5 instead of ×2,
  overkill takes at most 20% of the next core instead of 40%, and a broken core refills 12 s of RAM instead of 8.
  That share is now 10%, and layers 4 to 6 that last five seconds or less went from 26% to 1%. Good players end at
  about the same depth, casual ones about a layer earlier in a slightly longer run. Fever still carries over to the
  next layer: ending it at a breach was tried too, but left 39% of the cores to one or two lines.
- **BREACH scores are not sent to the Endless leaderboard**: the scales differ too much.
- **No rarity, no paid exploits.** Every exploit is in every draft pool from the first run.

## D31 — The tutorial runs on the real engine (supersedes the content of D29)
**2026-12-22.** The old training imitated the rules in view code and could drift from them. The lessons
are now data (`BreachTraining`) played on `BreachEngine` with its clocks stopped. It is still optional:
the first BREACH run shows the verb with a ghost finger, the lessons are in Settings ▸ How to play.

## D32 — Slow motion lives outside the engine
**2026-12-22.** `BreachTempo` turns real seconds into game seconds before `BreachEngine.tick` sees them.
- The engine cannot tell the difference, so recorded runs stay valid and balance bots need no change.
- It does make a trace easier to dodge: the clutch window lasts about 0.9 s on the clock instead of 0.4 s.
  That is on purpose. The clutch was the best trick in the game and few hands could hit it.
- It stays on under Reduce Motion: slower is calmer. The camera zoom and most of the debris do not.
- Only big lines have a rest period (5 s). The other moments are rare by themselves.
- The tap modes do not have it; their rules and timing are unchanged.

## D34 — The campaign is TAKEDOWN, on BREACH rules (replaces the 16 tap cores)
**2026-12-22.** The maintainer wondered whether the campaign could be made interesting, and liked the web version.
- **A level asks something new of the line**, not a higher number: every job has its own rule.
- **Jobs weaken the boss.** Order is free and the boss is always open, so a stuck player has somewhere to go and a
  strong one can skip ahead. No stamina, no locks.
- **Loot stays in its corp**, weapons travel. That keeps four separate difficulty curves instead of one that breaks.
- **The Cyberdeck does not count here**: jobs are tuned for everyone, so bought upgrades cannot make them trivial.
- **The map starts empty; earned cosmetics and achievements stay.** Marking new levels as done would hide them and
  skip their loot. Progress goals count the higher of the old and the new campaign.
- **One engine.** The rules hook into `BreachEngine` instead of forking it, so a feel fix reaches both modes. BREACH
  itself is unchanged: its recorded games still replay exactly.

## D35 — The daily hack is a BREACH run (replaces the daily of D20)
**2026-12-23.** The maintainer asked which of the other modes still fit, and chose to start with the daily.
- **Same run means same run.** One random stream for spawns and drafts drifted apart as soon as two players played
  differently. Now every layer and every draft has its own seed from the date, so what you did never changes what comes.
  Within a layer the board still answers to your play.
- **A standard deck** (`BreachDeck.daily`), or bought upgrades would decide the score. It still pays Credits.
- **A rule per weekday**, so there is a reason to come back tomorrow. Five borrow the moving parts of a Takedown job,
  which also gives them an example to show; two only change what spawns.
- **As many tries as you like**, the best one counts. The streak and its cosmetic work as before.
- **A new leaderboard id** (`nl.gridbreaker.lb.dailybreach`): v1.3 still reports tap scores, which are far
  lower, to the old one. It has to be made in App Store Connect before the release; until then reports fail silently.
- It does not count toward the BREACH best: other deck, other rules.

## D38 — Protocol is a run of campaign jobs (replaces the tap Protocol)
**2026-12-23.** The tap Protocol gave orders in a game that is no longer the main one. The campaign has sixteen jobs that are
each played for half a minute and then done. In a row, with a draft in between, they make the run that BREACH itself is not:
a different question every layer.
- **HALCYON is always in**, the rest joins when beaten in the campaign, so the harder ones have had their
  briefing and the campaign has a reward that lasts. HALCYON's are explained on the start page and in the draft.
- **Shorter jobs**: 45% of the campaign goal (bosses 42%), growing 13% a layer for damage and 5% for things you count, because
  exploits do not carry packets. Pace and pieces go up one BREACH layer per job.
- **Bosses gain defences**, none for the first and one more for each next. A beaten boss gives its weapon for the rest of the run.
- **Points per job, not per hit**: 500 for the first, 100 more for each next, double for a boss, a quarter extra without a cut.
  The rules make damage incomparable (a lock counts to eight), and this way no job is worth stalling in.
- **The next job is drawn before the draft**, so picking an exploit is a choice for something.
- **Bots**: casual about 70 to 85 seconds and 4 or 5 layers, good about 205 to 225 seconds and 15 or 16.
- **No leaderboard**: what is in the pool depends on campaign progress. Three achievements count (Fever twice, ghost charge).

## D37 — Run modifiers belong to BREACH, Endless is Classic
**2026-12-23.** The main mode had no handicaps, no leaderboard and hardly an achievement; the old one had all three.
- **Four modifiers, tuned with bots** (`scripts/breach/modifiers-sim.mjs`). Each cuts a run by a fifth to almost half. The bonus
  (+40% or +50%) puts Credits per run within about 15% of a plain run, and a run is shorter, so they pay more per minute.
- **Blitz is gone.** Faster spawns give BREACH more to link, which makes it easier. Short fuse (daemons corrupt sooner) asks for
  the same haste. Double firewalls was too mild and became Firewall storm.
- **Score untouched**, so one leaderboard is fair: a modifier only makes a high score harder.
- **New ids in the save** (`breach.…`). A switch left on in the tap mode must not make someone's next BREACH run harder unasked.
- **Not in the daily**, which has to be the same for everyone.
- **Classic keeps its rules, scores and leaderboard id**, and loses only the modifiers.

## D40 — The first run is the lesson, and the menu points at one thing (revises D29 and D31)
**2026-12-23.** The maintainer asked for good onboarding before 2.0. A new player landed on a menu with ten buttons, and
the first run started at full speed with one line of help. Players of v1.3 got another game without a word about it.
- **The first run starts with an opening**: four of the tutorial's boards (draw, longer, firewalls, break the core) with the
  clocks stopped. The draft after them is a real one, and what you pick comes along into the run that follows.
  D29 dropped the forced tutorial because it stood apart from the game. This is not a separate mode, takes about a minute, and Skip
  drops you into the run at once.
- **The rest is said when it comes up**, one line each, once: RAM, low RAM, Fever, closing a loop, the Warden (`RunTip`).
  Kinds of daemons already introduced themselves. Only for players who have not reached layer 5.
- **One next step** (`GuideStep`) on the recap and as a lit menu tile: upgrade, campaign, daily, look, modifiers. It goes out once
  you have been there. Nothing is locked: friends who know the game must be able to go where they like.
- **v1.3 players get one page**, once, with what moved and what they keep. "Show me" is the same opening.
- **Classic explains tapping** before a first run, because whoever learned to draw would draw there too.
- **Game Center waits for the menu** on a first launch. Its sign-in sheet would cover the opening.
- Reset progress brings the opening back; the full tutorial of seven boards stays in Settings.

## D33 — The soundtrack is an instrument the game plays (amends D12, replaces the set of D24)
**2026-12-22.** The maintainer asked for more modern effects, and music that moves with level and intensity.
- **Made in code, not with Gemini.** A generated track is one finished mix; the documentation mentions no
  stems and warns that results vary per call. Layers that open and close need the same tempo, key and
  length to the sample. `scripts/sound` (Python) renders 4 tracks of 6 loops and 35 effects.
- **One tempo, one key.** 108 BPM makes a bar exactly 98 000 frames. Everything is in A minor and the
  effects are pentatonic, so a line you draw is always in tune with the music.
- **`MusicScore` is a pure function of the snapshot** and the playlist: track, energy, danger. The view cannot invent drama.
  Tracks used to follow depth, so a short run only ever heard Skyline; since #124 they take turns (`MusicPlaylist`).
- **One mixer, one position** (`LoopMixer`, an `AVAudioSourceNode`) instead of a player node per layer:
  layers cannot drift, a track changes on the bar line, and slow motion bends the music itself.
- **The core's pulse comes from the drum score** (#126), at the mixer's own position. So it is exactly on the kick and follows
  track changes and slow motion, without a second clock that could drift. Measuring the audio instead was too late and too smeared.
- **MP3 with a margin**: files repeat past both ends, so decoder delay never makes a gap.
- Tracks are decoded when needed (about 29 MB in memory each), effects at launch, both off the main thread.
- **Style: outrun** (same day). The first set leaned on trance: glassy plucks, major-leaning chords. The maintainer
  found it not cyberpunk enough and, after hearing three directions on the listening page (outrun, darksynth,
  noir), liked "Nightdrive" (outrun) best: pulsing octave bass, gated snare, string machine, gliding lead.
  Effects are built from the same voices as the music. The darksynth set is in commit 01e8a89.
- **Own music wins** (same day). The session mixes with other apps, so two songs could play at once. While another app
  plays, ours is silent, and Settings says so (the maintainer took it for a bug with YouTube open). The three takes of a frequent effect are played in turn, not at random: never the same twice.

## D36 — The Loadout: looks that show in every mode, and a start exploit for a finished upgrade
**2026-12-23.** The maintainer asked for a critical look at unlocks and cosmetics, tried a web prototype and approved it,
start exploit included. What was wrong in 2.0: daemon sets did nothing in BREACH and TAKEDOWN, a trail was only a colour
there, depth unlocked nothing, and the Cyberdeck listed tap-mode numbers.
- **Four things to wear, plus the icon**: Line, Daemons, Core, Colours. Each line and each set has a form of its own in the
  shaders, drawn on the same stage in every mode, so a look is never a mode's leftover.
- **A look never tells a lie.** Firewalls stay red and every kind stays recognisable in every set. Nodes with a number or a
  symbol of their own keep the plain crystal. No rule reads what you wear.
- **Try before you choose.** The Loadout is a real board on the real engine that plays itself until you touch it. A tap tries
  a look on, owned or not. Nothing on that board counts, and what you did not equip comes off when you leave.
- **Cores are only earned**: one per TAKEDOWN boss, and Singularity at layer 12. BREACH depth (your best layer) also brings a
  daemon set at 5, a line at 8 and a palette at 15.
  Prices and older goals did not change, nor did any id in the save: everyone keeps what they had, and what was already
  earned arrives at the first launch. Still no rarity, no timers, nothing for sale but for Credits.
- **The end of a run tells you.** New looks are shown there, with a button to put them on; otherwise one quiet line names the
  next one. No pop-ups in play.
- **A finished upgrade starts your BREACH runs with its exploit** (RAM: Deep buffer, decode: Leech, shield: Ghost line, fever:
  Surge, salvage: Honeypot), one at a time, your choice. In bot runs (60 each) that was worth 0 to 2 layers: a different start, not
  a different game. The campaign and the daily ignore it, and default runs replay exactly as before.

## D39 — Achievements are a rap sheet, and the game keeps it itself
**2026-12-23.** The maintainer asked to rebuild the achievements from the ground up. The thirteen of v1.3 were about the tap modes,
lived only in Game Center, and could not be seen in the game.
- **One idea holds it together**: you are a criminal to the corps, so an achievement is a charge. Each adds to a bounty, the bounty
  makes a threat level. That gives a total to care about without another currency: a bounty cannot be spent.
- **The save is the authority**, Game Center a copy. It works offline and signed out, shows progress, and never calls back into
  a run. What Game Center already had is taken over once.
- **Rewards are looks, never power or Credits**: levels 3, 5 and 6 bring a line, colours and an app icon (`Prestige.threat`).
- **A `Witness` reads engine events** and cannot change a run. Where a campaign job hands a feat to you (clutches in
  TRIPWIRE, burning in QUARANTINE), it does not count.
- **Goals come from the bots** (`scripts/breach/sim.mjs`): lines of 8, 10 and 12 fall to a hand that waits for them, layer 15 and 18 to very good
  players with a full deck, all four modifiers to layer 5 to a third to half of the good ones.
- **Paced** (revised the same day, after the maintainer got a pile of them right after the tutorial): the first run brings
  three to five, later ones about one. What everybody does in a first run is counted up over many runs instead
  (`scripts/breach/charges-pace.mjs`). No cap per run: a feat that is done but not filed would feel broken.
- **The thirteen old ids stay**, under new names, because a live achievement cannot be deleted and keeps its points. New ones get
  10 points each: players no longer see points, and 485 were left.
- **Three are sealed**, with a clue. Everything else says what to do.
- No 30-day streak and nothing that asks for a certain time of day: seven days is habit enough.

## D42 — Android is a native Kotlin app, fed by the same files
- **Why not Skip** (the June port in `GridBreakerSkip/`): it has no Metal and only part of Canvas, and 2.0 is a Metal game.
  Why not one shared engine: the iPhone app is finished and stays as it is.
- **Core** is `Core/` rewritten line by line, and proven by replaying the same recorded games. A rule changes in Swift
  first, then in `Android/app/.../core`, then `check` says whether they still agree.
- **Stage** is the Metal shaders in GLSL ES 3, with the same names and order. **Screens** are Compose, without Material.
- **Sound** is the same mixer in Kotlin. Sounds, music and the played examples are copied from the iPhone app at build time,
  so there is one set.
- `core`, `ui` and `sound` know nothing of Android, so `Android/desk` can run and draw them on any computer.
- **Left out**: Game Center, the choice of app icon, the poster of the rap sheet (it shares text), the page about what is new
  and the old tap campaign. Scores stay on the phone.
- The signing key is never in this repository, which is public. A lost key means nobody can update.

# TAKEDOWN: a campaign for BREACH (proposal, 2026-12-22)

Status: playable web prototype with two of four corps. Nothing in the app has changed yet.

## Why
The 16 cores all ask the same thing: reach a number before the clock runs out. They also still use
the tap rules, while the game now opens with BREACH. A campaign level should ask something new of
the one verb BREACH has: the line.

## The idea
- Four megacorps, each guarded by a boss with **three defences**.
- Each corp has three jobs, playable in any order. A job has its own rule, and finishing it takes
  one named defence offline. You see it break on the boss screen.
- The boss can be attacked at any moment. Early is possible, and hard.
- The first clear of a job gives one exploit out of three, kept for that corp.
- A beaten boss gives up its **weapon**. Bring one stolen weapon to any fight.

| Corp | Jobs (rule → defence it removes) | Boss | Weapon |
|---|---|---|---|
| HALCYON, surveillance | DEAD DROP: carry a packet from IN to OUT → never blinks | ARGUS: its gaze hunts your fingertip | OVERSEER: slow time at 5 links |
| | TUMBLERS: let go at exactly N links → number shield | | |
| | SEARCHLIGHT: stay out of the light, or hit inside it for double → second eye | | |
| HELIX, living code | QUARANTINE: close loops around spreading spores → venom trail | HYDRA: strip the body from the tail, then hit the heart | HYDRA FANG: lines of 4+ bite two more |
| | THE NEST: a dark floor, your line is the lamp → fights in the dark | | |
| | BROOD: trace crawling hatchlings tail first → calls its brood | | |
| AURUM, private banking | not designed in detail; pattern locks | MIDAS | open |
| KRYOS, cold storage | not designed in detail; freezing cells | ZERO | open |

## Existing players
Still 4 × 4 = 16 levels with up to 3 stars, so `campaignProgress`, `campaignStars` and every
`Prestige` goal can keep their meaning. Stars: finish, never cut, under par. To settle for the app:
whether old stars count as they are, and how `campaignProgress` (a single number) becomes a set,
now that levels are no longer done in order.

## Numbers
Tuned with `scripts/breach/takedown-sim.mjs` (40 runs per bot). Bots have no trouble aiming, so real
play decides. Goals and par times are in `JOBS` in `scripts/breach/takedown.mjs`.

## To the app
The rules are deterministic and separate from drawing, like BREACH itself. A port needs the rules in
`Core/Engine` with recorded traces as a check, four new shapes in `BreachShaders.metal`, the corp and
briefing screens, and the save migration above. The prototype still shows the daemons as they were
before their redesign on 2026-12-22.

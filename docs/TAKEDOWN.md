# TAKEDOWN: the campaign for BREACH (2026-12-22)

Status: in the app. The campaign screen opens TAKEDOWN, all four corps are playable, and the tap
campaign is gone from the screens. The web version stays as the place to try new rules.

## Why
The 16 cores all asked the same thing: reach a number before the clock runs out. They also used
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
| AURUM, private banking | COMBINATION: watch keys light up, draw them in that order → hidden combination | MIDAS: draw the combination, then hit the open vault while everything is gold | GOLDEN TOUCH: the first daemon of a line turns to gold and pays RAM |
| | INTEREST: bars grow until they vanish, cash in late → heals behind closed doors | | |
| | TRIPWIRE: let go just before a trace fires through your line → tripwires | | |
| KRYOS, cold storage | THAW: blast beside ice before it fills the floor → ice armour | ZERO: every hit heats it up and makes the next one stronger; leave it alone and it heals | STASIS: once per fight, a cut freezes and the line survives |
| | DRIFT: rows slide, a held row stands still → sliding floor | | |
| | COLD SNAP: hold still through a freeze and the line doubles → cold snaps | | |

## Existing players
Still 4 × 4 = 16 levels with up to 3 stars. Stars: finish, never cut, under par.
- The new map starts empty (`SaveData.takedown`): these are new levels, and each first clear pays an
  exploit or a weapon that an old star could not have given.
- Nothing earned is lost. `campaignProgress` and `campaignStars` of the tap campaign stay in the save, and
  every `Prestige` goal and Game Center achievement counts the higher of old and new.
- Stars only ever unlock cosmetics.

## Numbers
Tuned with `scripts/breach/takedown-sim.mjs` (40 runs per bot). Bots have no trouble aiming, so real
play decides. Goals and par times are in `JOBS` in `scripts/breach/takedown.mjs`.

## In the app
| Part | Where |
|---|---|
| Jobs, bosses, defences, weapons, loot, stars | `Core/Models/Takedown.swift` |
| The sixteen rules | `Core/Engine/TakedownRules.swift`, called from `BreachEngine` |
| Bosses and pieces | `UI/Breach/TakedownShapes.h`, `UI/Takedown/TakedownScene.swift` |
| Map, corp, briefing, result | `UI/Takedown/CampaignView.swift` |

- `takedown.mjs` is the reference. `takedown-golden.mjs` records bot games of every rule and
  `scripts/enginecheck/run.sh takedown` replays them in Swift, checking the state along the way. Change a
  rule in both and record again.
- **Explaining** (`Core/Models/TakedownGuide.swift`), because every level has a new rule:
  - Each briefing plays an example on the real engine: a recorded finger from `takedown-demos.mjs`. Below it are
    three steps, and for a boss what every defence does. The steps are in the pause menu too.
  - The first time something new happens in a fight (a blink, a shield, an open vault), time slows down and one
    line says what to do. A slip, such as the wrong length, gets its line every time.
  - Change a rule or a number and record the examples again. The check demands that every example is played right.
- Menus draw their bosses on one Metal stage: a page leaves room with a `Spot` and reports where it is
  (`StagePropKey`). A defence that goes from up to down breaks in place.
- The tap campaign's cores are still in `Core/Models/Campaign.swift`, only because the checks of the tap
  engine play them.

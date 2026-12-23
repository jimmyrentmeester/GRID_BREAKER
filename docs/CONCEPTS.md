# CONCEPTS — GRID_BREAKER vocabulary & mechanics

The shared language for the design. Mirrors the brief (§10.2–10.3); the numbers
live in `Core/Models/GameConfig.swift`.

## Fantasy
An elite netrunner cracking megacorp data cores under time pressure — overloading
security daemons and bypassing firewalls before physical detection. Every
millisecond counts. Aesthetic: **Neon Cyberpunk Terminal** (jet-black field,
cyan/purple grid, magenta/cyan daemons).

## BREACH (flagship mode)
Numbers live in `Core/Models/BreachConfig.swift`.
- **Line**: drag through daemons, let go to detonate. Each link raises the multiplier, the damage and the RAM refill.
- **Core / layer**: damage empties the core, the run dives a layer. Every fourth core is a **Warden**.
- **Cut**: a firewall or a trace touches the line. The line is lost and costs RAM.
- **Trace**: a lane lights up, then fires. **Clutch**: let go just before it does, for extra damage.
- **Closed circuit**: a line of four or more that ends where it began. Burns every firewall.
- **Overkill**: leftover damage carries into the next core, up to a cap.
- **Fever** in BREACH: more damage, no hazards, RAM drains at half speed. It carries over to the next layer. The pace to
  keep: a core takes a good player about three lines or more, also in Fever.
- **Slow motion**: time bends around a dodge, a clutch, a huge line, a breaking core and the last second of
  RAM. Numbers live in `Core/Engine/BreachTempo.swift`.
- **Kinds**, told apart by shape and movement first, colour second: *daemon* a crystal, *armored* a cube with two
  clamps, *cache* a gem with rays, *worm* a crawler that coils before it hops, *firewall* a star on stripes.
- **Exploit**: one of three after each core, stacks for the rest of the run.

## TAKEDOWN (the campaign)
BREACH with a goal per level. Design in `docs/TAKEDOWN.md`, numbers in `Core/Models/Takedown.swift`.
- **Corp**: three jobs and a boss. **Job**: one rule of its own. **Defence**: what a job takes away from the boss.
- **Loot**: one exploit of three for the first clear, only used in that corp. **Weapon**: from a beaten boss, one goes along.
- **Full alert**: a beaten boss with every defence back. **Par**: seconds for the third star.

## DAILY HACK
One BREACH run a day, the same for everyone. Rules in `Core/Models/DailyHack.swift`, reasons in D35.
- **Seeds**: every layer and every draft has its own, from the date. The deck is `BreachDeck.daily`.
- **Weekday rules**: Monday SLIDING FLOOR (rows slide, held rows stand still), Tuesday GOLD RUSH (28% caches, shorter
  lives), Wednesday SEARCHLIGHTS (light cuts a resting fingertip, lit daemons count double), Thursday WORM SWARM (45%
  worms), Friday COLD SNAP (hold still in a freeze for double), Saturday TRIPWIRES (lanes aim at your line, a clutch pays
  2.5 times), Sunday LIGHTS OUT (you see only what is near your line, plus a pulse).
- **Bots**: a casual player lasts 69 to 109 seconds on a weekday rule, a good one 133 to 190 (72 and 126 without a rule).

## Run modifiers (BREACH)
Optional handicaps, chosen on their own page and kept between runs. They multiply Credits, not score, and stack to ×2.80.
- **No Fever** (+50%): the heat never builds. **Sudden drain** (+50%): RAM drains 40% faster.
- **Firewall storm** (+40%): up to three times as many firewalls, which stay longer. **Short fuse** (+40%): daemons corrupt
  after 2.2 s instead of the usual time, and sooner in deeper layers.

## Protocol
A run of campaign jobs on BREACH rules. Three jobs, then a boss, over and over, until the RAM is gone; an exploit after each.
- **Pool**: HALCYON's jobs and ARGUS, plus every job beaten in the campaign. Each comes by once before any returns.
- **Per layer**: goals and pace go up, a finished job gives 12 seconds of RAM.
- **Bosses** start without defences and keep one more each time. Their weapon is yours until the next boss.
- **Points**: 500 for the first job, 100 more for each next, double for a boss, +25% without a cut.

## The tap mode (Classic)
Classic is the former Endless; the code still calls it that.
The sections below describe these.

## Core loop (~60–120 s sessions)
1. **Scan** the lighting 3×3 / 4×4 grid.
2. **Decode** — tap valid daemons (harvest data, top up RAM), avoid firewall bombs.
3. **Fever** — a clean combo streak triggers Fever Mode: hazards vanish, only golden
   bonus nodes spawn, score ×N, within a shrinking window.

## Entities (`NodeType`)
- **Standard Daemon** — 1 tap. +score, +RAM time.
- **Armored Daemon** — 2 taps; first tap *breaches* the shell (visual change), second
  eliminates. Bigger time bonus. Hit-pause on the kill (M2).
- **Firewall Bomb** — never tap. Explodes (instant death + screen-shake) only on
  active touch; natural expiry is safe.

## Resources
- **RAM time buffer** — central resource, drains continuously. Decodes add time;
  misses (empty-cell tap, expired daemon) subtract. Depletion = game over.
- **Credits** — earned per cracked core; spent on Cyberdeck upgrades.
- **Cyberdeck** — meta-progression: RAM Buffer, Decode Speed, Failsafe Shield
  (absorbs N erroneous taps). Deterministic cost/effect scaling.

## Difficulty model (brief §10.3)
- Node lifespan compresses exponentially with score:
  `lifespan = base · exp(−k · score)`, floored at `minNodeLifespan` (fairness).
- When score hits a multiple of 10, if active nodes < `score/10`, spawn another node
  with increased speed / higher pattern complexity.

## Win / loss
- **Loss (instant death):** RAM depleted, or an active firewall bomb is tapped.

## Touch tolerance
Hitbox = 1.2× the visual sprite (`GameConfig.hitboxPadding`) so near-misses at high
speed still register (brief §10.7 risk mitigation).

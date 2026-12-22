package nl.gridbreaker.core

import kotlin.math.*

/// Grid dimensions. Difficulty may step the grid up over a session.
enum class GridSize {
    threeByThree, fourByFour;

    val columns: Int get() = if (this == threeByThree) 3 else 4
    val rows: Int get() = columns
    val cellCount: Int get() = columns * columns
}

/// Central tuning table — every balance number in one deterministic place
/// (ground-truth Part 1.1 / Part 0 "spec is reusable"). The engine reads
/// these; nothing here depends on UI. Treat as the single source of balance.
data class GameConfig(
    // MARK: RAM time buffer (the core resource, brief 10.3)
    /// Base RAM capacity in seconds before Cyberdeck upgrades.
    var baseRAMSeconds: Double = 20.0,
    /// Extra seconds added per RAM upgrade level.
    var ramSecondsPerLevel: Double = 4.0,
    /// Passive drain of the RAM buffer per second of play.
    var ramDrainPerSecond: Double = 1.0,
    // MARK: Time bonuses / penalties
    var bonusStandardDecode: Double = 1.05,
    var bonusArmoredDecode: Double = 1.8,
    var bonusCacheDecode: Double = 2.5,     // a data cache also refills more RAM
    /// Tapping an empty cell or letting a daemon expire costs buffer time.
    var penaltyMiss: Double = 1.5,
    var penaltyExpiredDaemon: Double = 1.0,
    // MARK: Node lifespan & difficulty scaling (brief 10.3)
    /// Initial display duration of an active node, in seconds.
    var baseNodeLifespan: Double = 1.35,
    /// Compression coefficient: lifespan = base * exp(-k * score).
    /// Higher = more aggressive difficulty ramp.
    var lifespanCompression: Double = 0.0030,
    /// Shortest a node lifespan may ever shrink to (fairness floor).
    var minNodeLifespan: Double = 0.50,
    // MARK: Spawn cadence (how fast new nodes appear)
    /// Seconds between spawns at score 0.
    var baseSpawnInterval: Double = 0.50,
    /// Spawn interval compresses with score (more frequent over time).
    var spawnCompression: Double = 0.0045,
    /// Fastest the spawn cadence may ever get (fairness floor).
    var minSpawnInterval: Double = 0.20,
    // MARK: Score payouts
    var scoreStandard: Int = 1,
    var scoreArmored: Int = 2,
    var scoreCache: Int = 5,            // bonus "data cache" — a points spike
    var scoreWorm: Int = 2,             // a worm is harder to catch → worth a bit more
    // MARK: Meta progression
    /// Credits earned per point of decode score at session end.
    var creditsPerScore: Double = 1.0,
    /// Extra RAM time per decode, per Decode-Speed upgrade level.
    var decodeBonusPerLevel: Double = 0.15,
    /// Extra Fever-Mode seconds per Fever-Capacitor upgrade level.
    var feverBonusPerLevel: Double = 0.5,
    /// Extra fraction of Credits earned per Salvage-Protocol upgrade level.
    var salvageBonusPerLevel: Double = 0.10,
    // MARK: Fever mode (brief 10.2)
    /// Consecutive clean hits required to trigger Fever Mode.
    var feverComboThreshold: Int = 8,
    var feverDuration: Double = 4.0,
    var feverScoreMultiplier: Int = 2,
    /// Whether Fever Mode can trigger at all (off in Flow/chill mode).
    var feverEnabled: Boolean = true,
    /// During fever: faster spawns + a fuller grid of golden bonus nodes.
    var feverSpawnInterval: Double = 0.34,
    var feverActiveNodes: Int = 4,
    /// Fever density on the escalated 4×4 grid (4/16 cells read sparse vs 4/9 —
    /// keep late-game fever a gold flood). Used only after grid escalation.
    var feverActiveNodes4x4: Int = 7,
    /// The combo threshold rises by this much per fever already triggered this
    /// session (0 = off), capped at `feverThresholdMax`. Stops fever from being
    /// self-sustaining in long runs: bombs vanish during fever, making the next
    /// 8-chain trivial — uptime hit 55% for strong play in the audit sim (D23).
    var feverThresholdRampPerFever: Int = 0,
    var feverThresholdMax: Int = 8,
    // MARK: Late-game pressure (endless skill ceiling, D23)
    /// RAM drain is multiplied by min(`drainRampCap`, 1 + score·ramp). At the
    /// difficulty floor a competent player's decode refill (~3/s × 1.05s) outruns
    /// the flat 1.0/s drain forever; this restores a ceiling. 0 = off.
    var drainRampPerScore: Double = 0.0,
    var drainRampCap: Double = 1.0,
    /// Decode RAM refill is multiplied by max(`refillDecayFloor`,
    /// exp(-decay·score)). Applies to the per-node bonuses only — the Decode-Speed
    /// upgrade's bonus never decays, so the upgrade stays meaningful late. 0 = off.
    var refillDecayPerScore: Double = 0.0,
    var refillDecayFloor: Double = 1.0,
    // MARK: Input tolerance (brief 10.7 anti-frustration)
    /// A tap landing on the cell a worm just vacated (within this window) still
    /// counts as the worm hit, not a miss — the hop/tap race shouldn't cost
    /// 1.5s RAM + the streak (audit C7). 0 = off.
    var wormTapGrace: Double = 0.08,
    // MARK: Endless progression (score milestones + clean-streak multiplier)
    /// Score thresholds that fire a milestone (flash + chime + a small RAM top-up).
    /// Empty = disabled (campaign/flow); Endless sets an escalating list.
    var milestoneScores: List<Int> = listOf(),
    /// RAM seconds granted on reaching a milestone (capped at capacity).
    var milestoneRAMBonus: Double = 0.0,
    /// Clean-decode counts at which the *base* score multiplier steps up (×2, ×3, …),
    /// rewarding sustained clean play on top of Fever. A miss/expiry resets the streak.
    /// Empty = no streak multiplier.
    var streakTierThresholds: List<Int> = listOf(),
    /// If set, the active-node ceiling is fixed (no score-based escalation) — used
    /// by Flow mode to keep a flat, calm pace.
    var fixedActiveNodes: Int? = null,
    /// Endless only: once the score reaches this, the grid grows 3×3 → 4×4 for a
    /// late-game escalation (nil = never; disabled in campaign/Flow). brief §10.3 /
    /// QUESTIONS Q2.
    var gridEscalationScore: Int? = 40,
    // MARK: Spawn mix (procedural selection, brief 10.3)
    var armoredSpawnChance: Double = 0.20,
    var firewallSpawnChance: Double = 0.15,
    /// Chance a spawn is a bonus data cache. It also lives a fraction of the normal
    /// lifespan (`cacheLifespanFactor`) so it's a quick reflex grab.
    var cacheSpawnChance: Double = 0.05,
    var cacheLifespanFactor: Double = 0.65,
    /// Chance a spawn is a worm. It hops to an adjacent free cell every
    /// `wormHopInterval` seconds, and lives a touch longer (`wormLifespanFactor`)
    /// so it gets to move before timing out.
    var wormSpawnChance: Double = 0.08,
    var wormHopInterval: Double = 0.55,
    var wormLifespanFactor: Double = 1.25,
    /// Chance a spawn is a power-up pickup (a random `PowerUpKind`). Short-lived.
    var powerUpSpawnChance: Double = 0.04,
    var powerLifespanFactor: Double = 0.8,
    /// Which power-up kinds may spawn (campaign gates these in gradually).
    var powerUpKinds: List<PowerUpKind> = PowerUpKind.entries,
    // MARK: Power-up effects
    var freezeDuration: Double = 3.0,      // time-freeze window
    var overclockDuration: Double = 4.0,   // bonus-multiplier window
    var overclockMultiplier: Int = 2,            // ×N during overclock (stacks w/ fever)
    // MARK: PROTOCOL objectives — shared scheduler
    /// Seconds of gap between objectives (timer only runs while no objective is
    /// on the board). Enabled objectives alternate (DAEMON SET ↔ DMZ PURGE).
    var objectiveInterval: Double = 5.5,
    /// Exponential compression applied to the objective gap as score climbs
    /// (mirrors spawnCompression). 0 = no ramp (stable gap).
    var objectiveIntervalCompression: Double = 0.010,
    /// Minimum objective gap regardless of score (fairness floor).
    var minObjectiveInterval: Double = 2.5,
    // MARK: DAEMON SET objective (PROTOCOL mode, issue #3)
    /// Whether ordered DAEMON SET chains spawn (off everywhere except PROTOCOL).
    var daemonSetEnabled: Boolean = false,
    var daemonSetMinSize: Int = 2,
    var daemonSetMaxSize: Int = 4,
    /// Score delta at which the effective max set size grows by 1 (starting from
    /// daemonSetMinSize at score 0, reaching daemonSetMaxSize when score ≥
    /// (maxSize − minSize) × this value). 0 = no ramp (max is always daemonSetMaxSize).
    var daemonSetSizeRampScore: Int = 15,
    /// Completing a set grants ×N on the *next* decode (a score reward).
    var daemonSetReward: Int = 4,
    /// How much longer a Fever lasts when a DAEMON SET *completion* is what triggers
    /// it (×N of the base window). A rare, climactic reward in campaign bosses (where
    /// sets are infrequent). Kept separate from `daemonSetReward` because in PROTOCOL
    /// sets are the *core loop*: a large value there chained near-permanent Fever
    /// (59% uptime), so `protocolMode()` sets this to 1 — the set still pays its ×N
    /// score reward, but no longer inflates Fever into a steady state.
    var setFeverDurationMult: Int = 4,
    // MARK: DMZ PURGE objective (PROTOCOL mode, issue #4)
    /// Whether DMZ PURGE zones spawn (off everywhere except PROTOCOL).
    var dmzEnabled: Boolean = false,
    /// Zone size range (contiguous cells spawned full of intrusion to clear).
    var dmzMinSize: Int = 2,
    var dmzMaxSize: Int = 4,
    /// Score delta at which the effective max DMZ zone size grows by 1 (same pattern as
    /// daemonSetSizeRampScore — starts small, reaches max at score ≥ (max−min)×this).
    var dmzSizeRampScore: Int = 20,
    /// Seconds between overrun creeps: while a DMZ is active, an intrusion node fills
    /// a random free cell *outside* the zone on this cadence. If none is free when it
    /// fires, the system is overrun → game over. Tapping creeps buys time.
    var dmzOverrunInterval: Double = 1.6,
    /// Exponential compression applied to the overrun cadence as score climbs
    /// (faster creep = harder zone; mirrors objectiveIntervalCompression).
    var dmzOverrunCompression: Double = 0.008,
    /// Minimum overrun cadence regardless of score (fairness floor).
    var minDmzOverrunInterval: Double = 0.75,
    /// Flat score per intrusion cleared (no combo/fever interaction — DMZ is defense).
    var scoreIntrusion: Int = 1,
    /// Small RAM granted per intrusion cleared (defensive value of keeping the creep down).
    var dmzClearRefill: Double = 0.35,
    /// RAM relief granted when the whole zone is purged (the payoff).
    var dmzPurgeBonus: Double = 4.0,
) {
    /// Deterministic effective RAM capacity for a given Cyberdeck.
    fun ramCapacity(deck: Cyberdeck): Double {
        return baseRAMSeconds + ramSecondsPerLevel * deck.ramLevel.toDouble()
    }

    /// Extra RAM time added to each decode by the Decode-Speed upgrade.
    fun decodeTimeBonus(deck: Cyberdeck): Double {
        return decodeBonusPerLevel * deck.decodeSpeedLevel.toDouble()
    }

    /// Fever-Mode duration after the Fever-Capacitor upgrade.
    fun feverDuration(deck: Cyberdeck): Double {
        return feverDuration + feverBonusPerLevel * deck.feverLevel.toDouble()
    }

    /// Credits awarded for a score (deterministic, paid once on game over).
    fun credits(score: Int): Int {
        return max(0, (score.toDouble() * creditsPerScore).toInt())
    }

    /// Deterministic node lifespan at a given score (exponential compression).
    fun nodeLifespan(score: Int): Double {
        val scaled = baseNodeLifespan * exp(-lifespanCompression * score.toDouble())
        return max(minNodeLifespan, scaled)
    }

    /// Deterministic spawn interval at a given score (exponential compression).
    fun spawnInterval(score: Int): Double {
        val scaled = baseSpawnInterval * exp(-spawnCompression * score.toDouble())
        return max(minSpawnInterval, scaled)
    }

    /// Effective gap between PROTOCOL objectives at the given score (shrinks as the
    /// run heats up, same exponential shape as spawnInterval/nodeLifespan).
    fun objectiveGap(score: Int): Double {
        if (objectiveIntervalCompression <= 0) return objectiveInterval
        val scaled = objectiveInterval * exp(-objectiveIntervalCompression * score.toDouble())
        return max(minObjectiveInterval, scaled)
    }

    /// Effective DAEMON SET size range at the given score: min stays fixed, max
    /// steps up by 1 for every daemonSetSizeRampScore points, capped at daemonSetMaxSize.
    /// Early runs are always 2-node sets; late runs can be 2–4.
    fun daemonSetSizeRange(score: Int): IntRange {
        val step = if (daemonSetSizeRampScore > 0) score / daemonSetSizeRampScore else daemonSetMaxSize - daemonSetMinSize
        val rampedMax = min(daemonSetMaxSize, daemonSetMinSize + step)
        return daemonSetMinSize..max(daemonSetMinSize, rampedMax)
    }

    /// Effective DMZ zone size range at the given score (same stepping pattern as sets).
    fun dmzSizeRange(score: Int): IntRange {
        val step = if (dmzSizeRampScore > 0) score / dmzSizeRampScore else dmzMaxSize - dmzMinSize
        val rampedMax = min(dmzMaxSize, dmzMinSize + step)
        return dmzMinSize..max(dmzMinSize, rampedMax)
    }

    /// Effective DMZ overrun cadence at the given score (creep accelerates as score climbs).
    fun dmzOverrunPace(score: Int): Double {
        if (dmzOverrunCompression <= 0) return dmzOverrunInterval
        val scaled = dmzOverrunInterval * exp(-dmzOverrunCompression * score.toDouble())
        return max(minDmzOverrunInterval, scaled)
    }

    /// Fever's active-node ceiling for a given grid (denser on 4×4 so the gold
    /// flood keeps its density after escalation).
    fun feverActiveNodes(gridSize: GridSize): Int {
        return if (gridSize == fourByFour) feverActiveNodes4x4 else feverActiveNodes
    }

    /// How many nodes may be active at once at a given score (brief §10.3:
    /// active-node ceiling grows with score). Starts at 2 so the board feels
    /// alive from the first second; always leaves one free cell.
    fun targetActiveNodes(score: Int, gridSize: GridSize): Int {
        val fixed = fixedActiveNodes; if (fixed != null) {
            return max(1, min(gridSize.cellCount - 1, fixed))
        }
        return max(2, min(gridSize.cellCount - 1, 2 + score / 8))
    }

    companion object {
        val standard: GameConfig get() = GameConfig()

        /// Config for **Endless (JACK IN)** and the Daily challenge. A calmer opening, a
        /// longer and more gradual difficulty ramp, the grid grows later, and the
        /// acceleration plateaus at a still-hittable floor — so a long run is about endurance
        /// and avoiding mistakes (a stray bomb / mistap) rather than hitting an impossible
        /// wall. Isolated from the default so campaign/flow tuning is unaffected.
        fun endless(): GameConfig {
            val c = GameConfig()
            c.baseSpawnInterval   = 0.72   // calmer start (was 0.50)
            c.spawnCompression    = 0.0032 // gentler ramp (was 0.0045)
            c.minSpawnInterval    = 0.26   // higher floor → stays hittable (was 0.20)
            c.baseNodeLifespan    = 1.70   // more reaction time early (was 1.35)
            c.lifespanCompression = 0.0021 // gentler shrink (was 0.0030)
            c.minNodeLifespan     = 0.62   // higher floor (was 0.50)
            c.gridEscalationScore = 80     // grid grows later (was 40)
            // Progression: landmark milestones (with a small RAM top-up) + a clean-streak
            // base multiplier so long, clean survival is rewarded exponentially.
            c.milestoneScores = listOf(50, 100, 250, 500, 1000, 2000, 4000, 8000, 16000, 32000)
            c.milestoneRAMBonus = 2.5
            c.streakTierThresholds = listOf(12, 30, 60, 120)   // ×2, ×3, ×4, ×5
            // Late-game pressure (D23, "mastery = endless"): the audit sim showed good
            // play surviving indefinitely on the old flat drain (refill outran it at the
            // difficulty floor) and fever self-sustaining at 31–55% uptime. These ramps
            // restore a ~3–4 min ceiling for good play while leaving the casual opening
            // (~80–100 s) intact; a truly strong player can still go on a legend run.
            c.drainRampPerScore = 0.0007   // ×2 drain at score ~1430
            c.drainRampCap = 2.5
            c.refillDecayPerScore = 0.0003
            c.refillDecayFloor = 0.75
            c.feverThresholdRampPerFever = 1   // 8, 9, 10, … per fever triggered
            c.feverThresholdMax = 12
            return c
        }
        /// Config for **Flow (chill) mode**: no failure, no clock, no hazards, a flat
        /// gentle pace. RAM never drains (no death), no firewall bombs, no miss
        /// penalties, no difficulty escalation, no Fever. Just a calm, endless tap
        /// rhythm you leave when you want.
        fun chill(): GameConfig {
            val c = GameConfig()
            c.ramDrainPerSecond = 0.0          // RAM never drains → can't fail
            c.penaltyMiss = 0.0
            c.penaltyExpiredDaemon = 0.0
            c.bonusStandardDecode = 0.0
            c.bonusArmoredDecode = 0.0
            c.firewallSpawnChance = 0.0        // no hazards
            c.armoredSpawnChance = 0.22      // light variety
            c.baseSpawnInterval = 0.9        // calm, constant cadence
            c.minSpawnInterval = 0.9
            c.spawnCompression = 0.0
            c.baseNodeLifespan = 2.2         // generous, constant
            c.minNodeLifespan = 2.2
            c.lifespanCompression = 0.0
            c.fixedActiveNodes = 3
            c.feverEnabled = false
            c.wormSpawnChance = 0.0            // no chasing targets — Flow stays calm
            c.powerUpSpawnChance = 0.0         // no power-ups — Flow stays calm
            c.gridEscalationScore = null      // Flow stays a calm, fixed 3×3
            return c
        }
        /// Config for **PROTOCOL** — the objective-driven mode that replaces Flow. A real
        /// challenge (RAM clock + fail state), but its score/RAM come mostly from completing
        /// hack objectives (DAEMON SET / DMZ PURGE), not endless landmarks. Built on the
        /// tuned endless base; objective scheduling + the two mechanics layer on top
        /// (see docs/PROTOCOL_MODE.md). This is the skeleton tuning — it diverges as the
        /// objectives land.
        fun protocolMode(): GameConfig {
            val c = GameConfig.endless()
            c.milestoneScores = listOf()           // objectives replace endless score landmarks
            c.milestoneRAMBonus = 0.0
            c.gridEscalationScore = null      // PROTOCOL stays 3×3 (DMZ zones need a stable grid)
            c.daemonSetEnabled = true        // ordered-chain objective (issue #3)
            c.dmzEnabled = true              // zone-purge objective (issue #4) — alternates with sets
            c.powerUpSpawnChance = 0.0         // no random relief valves — objectives are the pressure
            // Sets are PROTOCOL's core loop, so the ×4 set-Fever duration bonus chained
            // near-permanent Fever (59% uptime). Here a set-triggered Fever lasts the
            // normal window; the set still pays its ×daemonSetReward score bonus.
            c.setFeverDurationMult = 1
            return c
        }
    }
}

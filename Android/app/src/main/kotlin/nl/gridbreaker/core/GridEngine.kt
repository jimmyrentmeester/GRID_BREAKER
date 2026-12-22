package nl.gridbreaker.core

import kotlin.math.*

// MARK: - Deterministic RNG

/// SplitMix64 — a small, fast, seedable RNG. A given seed replays identically,
/// which is what makes spawn sequences reproducible for QA (ground-truth Part 5.1)
/// while keeping mechanics deterministic (brief §10.3).
class SeededRNG {
    private var state: ULong
    constructor(seed: ULong) {  this.state = seed }

    fun next(): ULong {
        state += 0x9E3779B97F4A7C15uL
        var z = state
        z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9uL
        z = (z xor (z shr 27)) * 0x94D049BB133111EBuL
        return z xor (z shr 31)
    }

    /// 0..<1 from the top 53 bits, the same number the JavaScript reference gets.
    fun unit(): Double = (next() shr 11).toDouble() / 9007199254740992.0
    fun index(count: Int): Int = min(count - 1, (unit() * count.toDouble()).toInt())

    // The three draws below take the same steps as Swift's standard library, so the board of
    // the day and every other seeded run come out the same as on the iPhone.

    /// 0..<count, as `Int.random(in:using:)` draws it.
    fun below(count: Int): Int {
        val range = count.toULong()
        var random = next()
        var low = random * range
        if (low < range) {
            val limit = (0uL - range) % range
            while (low < limit) {
                random = next()
                low = random * range
            }
        }
        return Math.unsignedMultiplyHigh(random.toLong(), range.toLong()).toInt()
    }

    /// 0..<1, as `Double.random(in:using:)` draws it.
    fun fraction(): Double = (next() and 0x1FFFFFFFFFFFFFuL).toDouble() / 9007199254740992.0

    fun <T> pick(list: List<T>): T? = if (list.isEmpty()) null else list[below(list.size)]

    fun <T> shuffled(list: List<T>): List<T> {
        val out = list.toMutableList()
        for ((at, left) in (list.size downTo 2).withIndex()) {
            val other = at + below(left)
            out[at] = out[other].also { out[other] = out[at] }
        }
        return out
    }
}

// MARK: - Events & outcomes

/// Why a session ended.
enum class GameOverReason {
    ramDepleted, // the RAM time buffer ran out
    firewallHit, // the player tapped an active firewall bomb
    coreCracked, // campaign: reached the target score (a WIN)
    dmzOverrun; // PROTOCOL: a DMZ PURGE creep filled the grid before the purge
}

/// Things that happened during a tick/tap. The shell turns these into juice
/// (M2) — every flourish traces back to one of these real events (Part 2.5).
sealed interface GameEvent {
    data class NodeDecoded(val value: NodeType, val cell: Int) : GameEvent // a daemon fully cleared
    data class NodeBreached(val cell: Int) : GameEvent // armored daemon's shell cracked (1st tap)
    data class NodeExpired(val value: NodeType, val cell: Int) : GameEvent // a daemon timed out (penalty)
    data class EmptyMiss(val cell: Int) : GameEvent // tapped an empty cell (penalty)
    data class MissAbsorbed(val cell: Int) : GameEvent // a miss eaten by the Failsafe Shield
    data class FirewallDefused(val cell: Int) : GameEvent // bomb tapped but eaten by the Shield
    data class FirewallExploded(val cell: Int) : GameEvent // bomb tapped → game over
    data object FeverStarted : GameEvent // combo hit threshold → Fever Mode
    data object FeverEnded : GameEvent // Fever Mode window elapsed
    data object RamCritical : GameEvent // RAM dipped below the danger line (once per dip)
    data object GridExpanded : GameEvent // grid grew 3×3 → 4×4 (endless escalation)
    data class PowerUpCollected(val value: PowerUpKind) : GameEvent // a power-up pickup was tapped
    data class MilestoneReached(val value: Int) : GameEvent // score crossed a landmark (endless)
    data class DaemonSetSpawned(val size: Int) : GameEvent // an ordered DAEMON SET chain appeared (PROTOCOL)
    data class DaemonSetAdvanced(val cell: Int) : GameEvent // correct next node in the set was decoded
    data class DaemonSetCompleted(val cell: Int) : GameEvent // whole set cleared → ×N reward armed
    data class DaemonSetWrongOrder(val cell: Int) : GameEvent // tapped a set node out of order (a miss)
    data class DmzSpawned(val cells: List<Int>) : GameEvent // a DMZ PURGE zone appeared, full of intrusion
    data class IntrusionCleared(val cell: Int) : GameEvent // an intrusion node was tapped away
    data class DmzOverrunSpawned(val cell: Int) : GameEvent // the creep added an intrusion outside the zone
    data object DmzPurged : GameEvent // the whole zone was cleared → DMZ dismissed
    data class GameOver(val value: GameOverReason) : GameEvent
}

// MARK: - Snapshot (what the view renders)

/// Immutable view of the session at one instant. The view renders this and
/// nothing else — it never computes mechanics (ground-truth Part 1.1).
data class SessionSnapshot(
    var gridSize: GridSize,
    var nodes: List<GridNode>,
    var score: Int,
    var ramRemaining: Double,
    var ramCapacity: Double,
    var shieldCharges: Int,
    var combo: Int,
    var comboThreshold: Int,
    var cleanStreak: Int,               // current clean-decode chain (streak multiplier)
    var streakMultiplier: Int,          // base ×N from the clean streak (1 = none)
    var feverActive: Boolean,
    var feverFraction: Double,          // remaining fever window, 0…1
    var scoreMultiplier: Int,           // combined fever × overclock multiplier
    var freezeActive: Boolean,             // time-freeze power-up running
    var overclockActive: Boolean,          // overclock power-up running
    var targetScore: Int? = null,              // campaign goal (nil in endless)
    var isGameOver: Boolean,
    var gameOverReason: GameOverReason? = null,
    var elapsed: Double,          // session clock (run recap)
    var bestCleanStreak: Int,           // longest clean chain this run (run recap)
    var mistakes: Int,                  // player mistakes this run (campaign flawless star)
    var feversTriggered: Int,           // fevers this run (run recap)
    var nextMilestone: Int? = null,            // next score landmark (nil = none/disabled)
    var dmzZone: Set<Int>,              // PROTOCOL: cells outlined as the active DMZ (empty = none)
) {
    /// Campaign win.
    val didWin: Boolean get() = gameOverReason == coreCracked

    /// Progress toward the campaign target, 0…1 (for the goal bar).
    val targetProgress: Double get() {
        val t = targetScore; if (!(t != null && t > 0)) return 0.0
        return min(1.0, score.toDouble() / t.toDouble())
    }

    val ramFraction: Double get() {
        if (ramCapacity <= 0) return 0.0
        return min(1.0, max(0.0, ramRemaining / ramCapacity))
    }

    /// Progress toward the next fever trigger, 0…1 (for the combo meter).
    val comboProgress: Double get() {
        if (comboThreshold <= 0) return 0.0
        return min(1.0, combo.toDouble() / comboThreshold.toDouble())
    }
}

// MARK: - Engine (the authority)

/// Deterministic authority over a single play session.
///
/// Owns all mechanics: spawning, expiry, hit resolution, RAM, score, game-over.
/// The view forwards raw taps and renders `snapshot`; it never mutates state
/// directly (ground-truth Part 1.1). Hits register locally with no latency.
class GridEngine {
    val config: GameConfig
    /// May grow 3×3 → 4×4 mid-session in endless (score-based escalation).
    var gridSize: GridSize
    /// Campaign target score (nil = endless). Reaching it wins the core.
    val targetScore: Int?
    /// Difficulty offset: scaling is computed from `score + difficultyBias`, so a
    /// campaign core can start at a faster pace without inflating the score.
    val difficultyBias: Int

    private val rng: SeededRNG
    private var clock: Double = 0.0          // accumulated session seconds
    private var timeSinceLastSpawn: Double = 0.0
    /// PROTOCOL: gap timer between objectives (runs only while no objective is active).
    private var timeSinceLastObjective: Double = 0.0
    /// PROTOCOL: rotates through the enabled objectives so they alternate (set ↔ DMZ).
    private var objectiveCursor: Int = 0
    /// PROTOCOL: ×N multiplier armed for the *next* decode after a set completes (1 = none).
    private var nextDecodeBonus: Int = 1
    /// PROTOCOL: if the next Fever is triggered by a set completion, it lasts ×daemonSetReward.
    private var pendingFeverBonus: Boolean = false
    /// PROTOCOL (DMZ PURGE): the cells of the active zone (empty = no DMZ active).
    private var dmzZone: Set<Int> = setOf()
    /// PROTOCOL (DMZ PURGE): overrun creep timer (runs only while a DMZ is active).
    private var timeSinceLastOverrun: Double = 0.0

    var score: Int = 0
    var ramRemaining: Double
    private val ramCapacity: Double
    var shieldCharges: Int
    private val decodeTimeBonus: Double
    private val feverDurationEff: Double   // base + Fever-Capacitor upgrade
    var nodes: MutableList<GridNode> = mutableListOf()
    var combo: Int = 0
    /// Clean-decode chain (resets on a miss/expiry) driving the base streak multiplier.
    var cleanStreak: Int = 0
    /// Longest clean chain this session (run recap).
    var bestCleanStreak: Int = 0
    /// Player mistakes this session (mistap / expired daemon / wrong set order) — drives
    /// the campaign "flawless" star. A firewall hit ends the run, so it isn't counted here.
    var mistakes: Int = 0
    /// Whether the low-RAM warning has fired for the current dip (hysteresis:
    /// re-arms once RAM recovers above the re-arm line, so it never spams).
    private var ramWarned: Boolean = false
    /// Index of the next score milestone to award.
    private var nextMilestoneIndex: Int = 0
    var feverActive: Boolean = false
    private var feverRemaining: Double = 0.0
    /// Fevers triggered this session — drives the rising threshold (D23).
    var feversTriggered: Int = 0
    /// The cell a worm most recently vacated (+ when, + which worm) — a tap landing
    /// there within `wormTapGrace` still counts as the worm hit (audit C7).
    private var lastWormVacated: Vacated? = null
    private class Vacated(val cell: Int, val at: Double, val nodeID: Int)
    private var powerFreezeRemaining: Double = 0.0     // time-freeze window
    private var powerOverclockRemaining: Double = 0.0  // bonus-multiplier window
    var isGameOver: Boolean = false
    var gameOverReason: GameOverReason? = null

    constructor(config: GameConfig = GameConfig(), deck: Cyberdeck = Cyberdeck(), gridSize: GridSize = GridSize.threeByThree, seed: ULong,
        targetScore: Int? = null, difficultyBias: Int = 0) {
        this.config = config
        this.gridSize = gridSize
        this.targetScore = targetScore
        this.difficultyBias = difficultyBias
        this.rng = SeededRNG(seed = seed)
        this.ramCapacity = config.ramCapacity(deck)
        this.ramRemaining = config.ramCapacity(deck)
        this.shieldCharges = deck.shieldLevel
        this.decodeTimeBonus = config.decodeTimeBonus(deck)
        this.feverDurationEff = config.feverDuration(deck)
    }

    val snapshot: SessionSnapshot get() {
        return SessionSnapshot(gridSize = gridSize, nodes = nodes.map { it.copy() }, score = score, ramRemaining = ramRemaining,
            ramCapacity = ramCapacity, shieldCharges = shieldCharges, combo = combo, comboThreshold = feverThresholdEff,
            cleanStreak = cleanStreak, streakMultiplier = streakMultiplier, feverActive = feverActive,
            feverFraction = (if (feverActive && feverDurationEff > 0) max(0.0,
                feverRemaining / feverDurationEff) else 0.0), scoreMultiplier = effectiveMultiplier,
            freezeActive = powerFreezeRemaining > 0, overclockActive = powerOverclockRemaining > 0,
            targetScore = targetScore, isGameOver = isGameOver, gameOverReason = gameOverReason,
            elapsed = clock, bestCleanStreak = bestCleanStreak, mistakes = mistakes,
            feversTriggered = feversTriggered,
            nextMilestone = (if (nextMilestoneIndex < config.milestoneScores.size) config.milestoneScores[nextMilestoneIndex] else null), dmzZone = dmzZone )
    }

    /// PROTOCOL: the objectives enabled for this run, in alternation order.
    private enum class Objective { daemonSet, dmz }
    private val enabledObjectives: List<Objective> get() {
        var out: MutableList<Objective> = mutableListOf()
        if (config.daemonSetEnabled) { out.add(daemonSet) }
        if (config.dmzEnabled) { out.add(dmz) }
        return out
    }
    /// PROTOCOL: true while any objective occupies the board (a set chain or a DMZ).
    private val objectiveActive: Boolean get() {
        return dmzZone.isEmpty() == false || nodes.any { it.isSetMember }
    }

    /// Base multiplier from the clean-decode streak (×1, then +1 per tier crossed).
    val streakMultiplier: Int get() {
        if (config.streakTierThresholds.isEmpty()) return 1
        return 1 + config.streakTierThresholds.count { cleanStreak >= it }
    }

    /// Combined score multiplier: streak × fever × overclock (each ×N while active).
    private val effectiveMultiplier: Int get() {
        return streakMultiplier * (if (feverActive) config.feverScoreMultiplier else 1) * (if (powerOverclockRemaining > 0) config.overclockMultiplier else 1)
    }

    /// Score used for difficulty scaling (campaign cores can start faster).
    private val scaledScore: Int get() = score + difficultyBias

    /// Effective fever threshold: rises per fever already triggered (D23), so a
    /// long run has to *earn* each successive fever. Static when the ramp is off.
    val feverThresholdEff: Int get() {
        if (config.feverThresholdRampPerFever <= 0) return config.feverComboThreshold
        return min(config.feverThresholdMax,
            config.feverComboThreshold + feversTriggered * config.feverThresholdRampPerFever)
    }

    /// Effective RAM drain multiplier at the current score (1 when the ramp is off).
    private val drainMultiplier: Double get() {
        if (config.drainRampPerScore <= 0) return 1.0
        return min(config.drainRampCap, 1 + score.toDouble() * config.drainRampPerScore)
    }

    /// Effective decode-refill factor at the current score (1 when decay is off).
    /// Applies to the per-node bonuses only — never to the Decode-Speed upgrade.
    private val refillFactor: Double get() {
        if (config.refillDecayPerScore <= 0) return 1.0
        return max(config.refillDecayFloor, exp(-config.refillDecayPerScore * score.toDouble()))
    }

    // MARK: Per-frame update

    /// Advance the simulation by `deltaTime` seconds. Returns the events that
    /// occurred (for the juice layer). Safe to call with any positive dt.
    fun tick(deltaTime: Double): List<GameEvent> {
        if (!(!isGameOver && deltaTime > 0)) return listOf()
        var events: MutableList<GameEvent> = mutableListOf()

        // Power-up timers run in real time. Time-freeze stops the simulation clock,
        // which pauses node expiry + worm hops automatically; RAM drain and the fever
        // countdown are paused explicitly below. Spawns continue → a safe burst window.
        val frozen = powerFreezeRemaining > 0
        if (powerFreezeRemaining > 0) { powerFreezeRemaining = max(0.0, powerFreezeRemaining - deltaTime) }
        if (powerOverclockRemaining > 0) { powerOverclockRemaining = max(0.0, powerOverclockRemaining - deltaTime) }
        if (!frozen) { clock += deltaTime }

        // 0. Fever window countdown (paused while frozen).
        if (feverActive && !frozen) {
            feverRemaining -= deltaTime
            if (feverRemaining <= 0) {
                feverActive = false
                feverRemaining = 0.0
                combo = 0
                events.add(GameEvent.FeverEnded)
            }
        }

        // 1. Drain the RAM buffer (paused while frozen). The drain ramps with
        // score in endless (D23) so late-game survival is a real fight.
        if (!frozen) { ramRemaining -= config.ramDrainPerSecond * drainMultiplier * deltaTime }

        // 2. Expire timed-out nodes. Daemons penalize + break combo; bombs vanish safely.
        val expired = nodes.filter { !it.isPersistent
                && clock >= it.expiresAt }   // set + intrusion nodes wait for the player
        for (node in expired) { if (!node.type.penalizesOnExpiry) continue
            ramRemaining -= config.penaltyExpiredDaemon
            combo = 0
            cleanStreak = 0       // falling behind breaks the streak multiplier
            mistakes += 1         // expired daemon = a mistake (campaign flawless star)
            events.add(GameEvent.NodeExpired(node.type, cell = node.cellIndex))
        }
        if (!expired.isEmpty()) {
            val goneIDs = expired.map { it.id }.toSet()
            nodes.removeAll { goneIDs.contains(it.id) }
        }

        // 3. Spawn new nodes on cadence. Fever: faster + fuller, golden-only.
        // Fever must never spawn *slower* or *sparser* than the current non-fever
        // pace would. On difficulty-biased campaign cores the score-scaled cadence
        // is already faster (and the board fuller) than the fixed fever constants,
        // so taking the plain fever values made Fever read as a slowdown (issue #1).
        // Take the faster interval and the fuller node ceiling of the two.
        // The normal daemon stream pauses while a DMZ PURGE is active — the board
        // belongs entirely to the zone + its overrun creep then (§3.6).
        timeSinceLastSpawn += deltaTime
        val scaledInterval = config.spawnInterval(scaledScore)
        val scaledTarget = config.targetActiveNodes(scaledScore, gridSize)
        val interval = if (feverActive) min(config.feverSpawnInterval, scaledInterval) else scaledInterval
        val target = if (feverActive) min(gridSize.cellCount,
            max(config.feverActiveNodes(gridSize), scaledTarget)) else scaledTarget
        if (dmzZone.isEmpty()) {
            while (timeSinceLastSpawn >= interval && nodes.size < target) {
                val node = spawnNode() ?: break
                nodes.add(node)
                timeSinceLastSpawn -= interval
            }
        }
        // Don't bank spawn debt while the board is at its ceiling — otherwise
        // freeing cells after a saturated stretch dumps a burst of simultaneous
        // spawns in one tick (audit C1).
        timeSinceLastSpawn = min(timeSinceLastSpawn, interval)

        // 3.4 PROTOCOL objective scheduler: on a gap timer, drop the next objective when
        // none is on the board. Enabled objectives alternate (DAEMON SET ↔ DMZ PURGE).
        // The timer only advances while no objective is active and not frozen, so the gap
        // is "time since the last objective cleared". No new objective starts mid-Fever.
        if (!enabledObjectives.isEmpty() && !frozen && !feverActive) {
            if (objectiveActive) {
                timeSinceLastObjective = 0.0
            } else {
                timeSinceLastObjective += deltaTime
                if (timeSinceLastObjective >= config.objectiveGap(scaledScore)) {
                    val next = enabledObjectives[objectiveCursor % enabledObjectives.size]
                    val spawned = if ((next == daemonSet)) spawnDaemonSet() else spawnDMZ()
                    if (!spawned.isEmpty()) {                 // retry next tick if no room
                        events += spawned
                        timeSinceLastObjective = 0.0
                        objectiveCursor += 1
                    }
                }
            }
        }

        // 3.6 DMZ PURGE overrun (PROTOCOL): while a zone is active, an intrusion node
        // creeps into a random free cell *outside* the zone on a cadence. If there's no
        // room left outside the zone when it fires, the system is overrun → game over.
        if (!dmzZone.isEmpty() && !frozen) {
            timeSinceLastOverrun += deltaTime
            if (timeSinceLastOverrun >= config.dmzOverrunPace(scaledScore)) {
                timeSinceLastOverrun = 0.0
                val occupied = nodes.map { it.cellIndex }.toSet()
                val freeOutside = (0..<gridSize.cellCount).filter { !dmzZone.contains(it) && !occupied.contains(it) }
                val cell = rng.pick(freeOutside); if (cell != null) {
                    nodes.add(GridNode(cellIndex = cell, type = intrusion, lifespan = Double.POSITIVE_INFINITY, spawnedAt = clock))
                    events.add(GameEvent.DmzOverrunSpawned(cell = cell))
                } else {
                    events.add(endGame(GameOverReason.dmzOverrun))
                }
            }
        }

        // 3.5 Worms scuttle to an adjacent free cell on their hop timer.
        for (i in nodes.indices) { if (nodes[i].type != wormDaemon) continue
            val next = nodes[i].nextHopAt; if (!(next != null && clock >= next)) continue
            val occupied = nodes.map { it.cellIndex }.toSet()
            val dests = adjacentCells(nodes[i].cellIndex).filter { !occupied.contains(it) }
            val dest = rng.pick(dests); if (dest != null) {
                // Remember the vacated cell briefly — a tap racing the hop still
                // lands (audit C7, brief §10.7 anti-frustration).
                lastWormVacated = Vacated(nodes[i].cellIndex, clock, nodes[i].id)
                nodes[i].cellIndex = dest
            }
            nodes[i].nextHopAt = clock + config.wormHopInterval   // reschedule even if boxed in
        }

        // 4. Low-RAM warning (once per dip), then depletion ends the run.
        events += checkRAMWarning()
        if (ramRemaining <= 0) {
            ramRemaining = 0.0
            events.add(endGame(ramDepleted))
        }
        return events
    }

    /// Fire `.ramCritical` once when RAM crosses below 25% of capacity, re-arming
    /// only after it recovers above 35% — a tension cue (Part 2.1: tension before
    /// reveal), never a spam. Inert in Flow (RAM never drains there).
    private fun checkRAMWarning(): List<GameEvent> {
        if (!(ramCapacity > 0 && !isGameOver)) return listOf()
        val fraction = ramRemaining / ramCapacity
        if (ramWarned) {
            if (fraction >= 0.35) { ramWarned = false }   // recovered → re-arm
            return listOf()
        }
        if (!(fraction <= 0.25 && fraction > 0)) return listOf()
        ramWarned = true
        return listOf(GameEvent.RamCritical)
    }

    // MARK: Input

    /// Resolve a tap on a grid cell. Returns the resulting events.
    fun handleTap(cellIndex: Int): List<GameEvent> {
        if (isGameOver) return listOf()

        val idx = nodes.indexWhere { it.cellIndex == cellIndex }; if (idx == null) {
            // A tap racing a worm's hop: if the worm vacated this cell within the
            // grace window and is still alive, credit the hit (audit C7).
            val v = lastWormVacated?.takeIf { it.cell == cellIndex && clock - it.at <= config.wormTapGrace }
            val wormIdx = v?.let { nodes.indexWhere { node -> node.id == v.nodeID } }
            if (wormIdx != null) {
                lastWormVacated = null   // one redemption per hop
                return listOf(decode(wormIdx)) + checkFever() + checkTarget() + checkGridEscalation() + checkMilestone()
            }
            // Empty cell — a miss, unless the shield absorbs it.
            mistakes += 1         // a mistap counts even if absorbed → flawless stays pure skill
            if (shieldCharges > 0) {
                shieldCharges -= 1
                return listOf(GameEvent.MissAbsorbed(cell = cellIndex))
            }
            combo = 0
            cleanStreak = 0       // a mistap breaks the streak multiplier
            ramRemaining -= config.penaltyMiss
            var events: MutableList<GameEvent> = mutableListOf(GameEvent.EmptyMiss(cell = cellIndex))
            events += checkRAMWarning()
            if (ramRemaining <= 0) { ramRemaining = 0.0; events.add(endGame(ramDepleted)) }
            return events
        }

        // DAEMON SET nodes (PROTOCOL) enforce tap order before normal resolution.
        if (nodes[idx].isSetMember) { return handleSetTap(idx) }

        when (nodes[idx].type) {
            intrusion -> {
                // DMZ PURGE node (PROTOCOL): a defensive clear, outside the combo/fever system —
                // but its score still counts, so the win / grid-escalation thresholds must be
                // checked here too (a boss-core target crossed on an intrusion clear is a win
                // NOW, not on the next daemon decode while the RAM clock keeps draining).
                return clearIntrusion(idx) + checkTarget() + checkGridEscalation()

            }
            firewallBomb -> {
                val cell = nodes[idx].cellIndex
                nodes.removeAt(idx)
                // The Failsafe Shield eats a bomb tap (your worst mistake), no game over.
                if (shieldCharges > 0) {
                    shieldCharges -= 1
                    mistakes += 1     // tapping a firewall is a mistake even when defused
                    return listOf(GameEvent.FirewallDefused(cell = cell))
                }
                return listOf(GameEvent.FirewallExploded(cell = cell), endGame(firewallHit))

            }
            standardDaemon, dataCache, wormDaemon -> {
                return listOf(decode(idx)) + checkFever() + checkTarget() + checkGridEscalation() + checkMilestone()

            }
            powerUp -> {
                val kind = nodes[idx].powerKind ?: timeFreeze
                nodes.removeAt(idx)
                return applyPowerUp(kind)

            }
            armoredDaemon -> {
                if (nodes[idx].hitsRemaining > 1) {
                    nodes[idx].hitsRemaining -= 1   // breach the shell
                    return listOf(GameEvent.NodeBreached(cell = nodes[idx].cellIndex))
                } else {
                    return listOf(decode(idx)) + checkFever() + checkTarget() + checkGridEscalation() + checkMilestone()
                }
            }
        }
    }

    /// Resolve a tap on a DAEMON SET node (PROTOCOL). Only the lowest remaining order is
    /// the valid next target. Correct → decode + advance; completing the chain arms a ×N
    /// bonus for the *next* decode (and a ×N-duration Fever if the completion triggers it).
    /// Out of order → a miss (RAM penalty + combo break); the set is unchanged, not failed.
    private fun handleSetTap(idx: Int): List<GameEvent> {
        val order = nodes[idx].setOrder ?: 1
        val required = nodes.mapNotNull { it.setOrder }.minOrNull() ?: order
        if (order != required) {
            val cell = nodes[idx].cellIndex
            combo = 0
            cleanStreak = 0
            mistakes += 1         // wrong set order = a mistake (flawless star)
            ramRemaining -= config.penaltyMiss
            var events: MutableList<GameEvent> = mutableListOf(GameEvent.DaemonSetWrongOrder(cell = cell))
            events += checkRAMWarning()
            if (ramRemaining <= 0) { ramRemaining = 0.0; events.add(endGame(ramDepleted)) }
            return events
        }
        // Correct next node → decode it (normal multiplier; the ×N reward is for AFTER the set).
        val cell = nodes[idx].cellIndex
        var events: MutableList<GameEvent> = mutableListOf(decode(idx))
        val setComplete = !nodes.any { it.setOrder != null }
        if (setComplete) {
            nextDecodeBonus = config.daemonSetReward    // ×N on the next decode
            pendingFeverBonus = true                    // ×N Fever if this completion triggers it
            events.add(GameEvent.DaemonSetCompleted(cell = cell))
        } else {
            events.add(GameEvent.DaemonSetAdvanced(cell = cell))
        }
        return events + checkFever() + checkTarget() + checkGridEscalation() + checkMilestone()
    }

    /// Spawn an ordered DAEMON SET chain of N (config range) on random free cells, orders
    /// 1…N. Returns no event (and spawns nothing) if the board lacks N free cells.
    private fun spawnDaemonSet(): List<GameEvent> {
        val n = config.daemonSetSizeRange(scaledScore).let { it.first + rng.below(it.count()) }
        val occupied = nodes.map { it.cellIndex }.toSet()
        val free = (0..<gridSize.cellCount).filter { !occupied.contains(it) }
        if (free.size < n) return listOf()   // not enough room now; retry next tick
        val order = rng.shuffled(free).asReversed()
        val life = config.nodeLifespan(scaledScore)   // expiry is skipped for set nodes
        for (step in 1..n) {
            val cell = order[step - 1]
            nodes.add(GridNode(cellIndex = cell, type = standardDaemon, lifespan = life, spawnedAt = clock,
                setOrder = step, setSize = n))
        }
        return listOf(GameEvent.DaemonSetSpawned(size = n))
    }

    /// Spawn a DMZ PURGE zone (PROTOCOL, issue #4): a contiguous block of free cells,
    /// filled with `intrusion` nodes. The player must clear every cell in the zone before
    /// the overrun creep (§3.6 in tick) fills the rest of the grid. Returns no event (and
    /// spawns nothing) if no contiguous free block of the rolled size exists right now.
    private fun spawnDMZ(): List<GameEvent> {
        val size = config.dmzSizeRange(scaledScore).let { it.first + rng.below(it.count()) }
        val occupied = nodes.map { it.cellIndex }.toSet()
        val candidates = candidateZones(size).filter { zone ->
            zone.all { !occupied.contains(it) }
        }
        val zone = rng.pick(candidates) ?: return listOf()
        dmzZone = zone.toSet()
        timeSinceLastOverrun = 0.0
        for (cell in zone) {
            nodes.add(GridNode(cellIndex = cell, type = intrusion, lifespan = Double.POSITIVE_INFINITY, spawnedAt = clock))
        }
        return listOf(GameEvent.DmzSpawned(cells = zone))
    }

    /// Resolve a tap on a DMZ PURGE `intrusion` node (PROTOCOL): clear it for a flat score +
    /// a little RAM (kept out of the combo/fever system — DMZ is defense, not a combo). When
    /// the last *in-zone* intrusion is cleared the zone is purged: the overrun is swept, the
    /// zone dismissed, and a RAM relief granted → back to the daemon stream.
    private fun clearIntrusion(idx: Int): List<GameEvent> {
        val cell = nodes[idx].cellIndex
        val inZone = dmzZone.contains(cell)
        score += config.scoreIntrusion
        ramRemaining = min(ramCapacity, ramRemaining + config.dmzClearRefill)
        nodes.removeAt(idx)
        var events: MutableList<GameEvent> = mutableListOf(GameEvent.IntrusionCleared(cell = cell))
        if (inZone) {
            val zoneStillHeld = nodes.any { it.type == intrusion && dmzZone.contains(it.cellIndex) }
            if (!zoneStillHeld) {
                nodes.removeAll { it.type == intrusion }   // sweep the overrun creep
                dmzZone = setOf()
                ramRemaining = min(ramCapacity, ramRemaining + config.dmzPurgeBonus)
                events.add(GameEvent.DmzPurged)
            }
        }
        return events
    }

    /// All axis-aligned rectangular cell blocks of `size` on the current grid (the shapes a
    /// DMZ zone can take): size 2 → 1×2 / 2×1, size 3 → 1×3 / 3×1, size 4 → 2×2 (plus 1×4 /
    /// 4×1 once the grid is wide enough). Deterministic enumeration; the caller filters to
    /// fully-free blocks and picks one with the seeded RNG.
    private fun candidateZones(size: Int): List<List<Int>> {
        val cols = gridSize.columns; val rows = gridSize.rows
        fun cell(r: Int, c: Int): Int = r * cols + c
        var out: MutableList<List<Int>> = mutableListOf()
        // Horizontal 1×size and vertical size×1 runs.
        if (size <= cols) {
            for (r in 0..<rows) { for (c in 0..(cols - size)) {
                out.add((0..<size).map { cell(r, c + it) })
                } }
        }
        if (size <= rows) {
            for (c in 0..<cols) { for (r in 0..(rows - size)) {
                out.add((0..<size).map { cell(r + it, c) })
                } }
        }
        // Square 2×2 (size 4).
        if (size == 4) {
            for (r in 0..(rows - 2)) { for (c in 0..(cols - 2)) {
                out.add(listOf(cell(r, c), cell(r, c + 1), cell(r + 1, c), cell(r + 1, c + 1)))
                } }
        }
        return out
    }

    /// Endless: award score milestones (a small RAM top-up + a celebration event) as the
    /// score crosses each landmark. Disabled when `milestoneScores` is empty.
    private fun checkMilestone(): List<GameEvent> {
        if (isGameOver) return listOf()
        var events: MutableList<GameEvent> = mutableListOf()
        while (nextMilestoneIndex < config.milestoneScores.size
            && score >= config.milestoneScores[nextMilestoneIndex]) {
            val value = config.milestoneScores[nextMilestoneIndex]
            ramRemaining = min(ramCapacity, ramRemaining + config.milestoneRAMBonus)
            events.add(GameEvent.MilestoneReached(value))
            nextMilestoneIndex += 1
        }
        return events
    }

    /// Apply a tapped power-up's effect. Pickups carry no score — the effect is the
    /// reward. (No combo/decode bump: a power-up isn't a daemon decode.)
    private fun applyPowerUp(kind: PowerUpKind): List<GameEvent> {
        when (kind) {
            timeFreeze -> powerFreezeRemaining = config.freezeDuration
            overclock -> powerOverclockRemaining = config.overclockDuration
            purge -> nodes.removeAll { it.type == firewallBomb }
        }
        return listOf(GameEvent.PowerUpCollected(kind))
    }

    /// Campaign win: reaching the target score cracks the core.
    private fun checkTarget(): List<GameEvent> {
        val target = targetScore; if (!(!isGameOver && target != null && score >= target)) return listOf()
        return listOf(endGame(coreCracked))
    }

    /// Endless escalation: at the threshold, grow the grid 3×3 → 4×4. Existing nodes
    /// keep their top-left position (remapped to the larger grid) so they slide into
    /// place rather than jumping as a 4th column/row appears around them.
    private fun checkGridEscalation(): List<GameEvent> {
        val threshold = config.gridEscalationScore ?: return listOf()
        if (isGameOver || gridSize != GridSize.threeByThree || score < threshold) return listOf()
        gridSize = fourByFour
        for (i in nodes.indices) {                   // keep top-left layout as the grid grows
            nodes[i].cellIndex = (nodes[i].cellIndex / 3) * 4 + (nodes[i].cellIndex % 3)
        }
        // Remap every other cell-index the engine holds, or they go stale against the
        // remapped nodes. The Monolith runs DMZ + escalation together: an unmapped zone
        // could never be purged (its indices no longer match any intrusion), which also
        // kept normal spawns paused → an unwinnable, soft-locked run.
        dmzZone = dmzZone.map { (it / 3) * 4 + (it % 3) }.toSet()
        lastWormVacated = null                      // its 3×3 index is stale; drop the grace
        return listOf(GameEvent.GridExpanded)
    }

    /// Start Fever Mode if a fresh decode pushed the combo to threshold.
    /// On trigger: hazards vanish (bombs removed safely), window resets, and the
    /// next threshold rises (D23) so fever stays a *moment*, not a steady state.
    private fun checkFever(): List<GameEvent> {
        if (!(config.feverEnabled && !feverActive && combo >= feverThresholdEff)) {
            pendingFeverBonus = false   // a DAEMON SET completion only boosts the Fever it triggers
            return listOf()
        }
        feverActive = true
        // A set completion that triggers this Fever lengthens it by setFeverDurationMult
        // (a rare climactic reward in campaign; 1 = no bonus in PROTOCOL, where sets are
        // constant and the bonus otherwise chained near-permanent Fever). issue #3 / fever fix.
        val durationMult = if (pendingFeverBonus) config.setFeverDurationMult.toDouble() else 1.0
        pendingFeverBonus = false
        feverRemaining = feverDurationEff * durationMult
        combo = 0
        feversTriggered += 1
        nodes.removeAll { it.type == firewallBomb }
        return listOf(GameEvent.FeverStarted)
    }

    // MARK: Helpers

    /// Fully clear the daemon at `idx`: bump combo, award score (×fever) + RAM, remove.
    /// The per-node RAM bonus decays with score in endless (D23); the Decode-Speed
    /// upgrade's `decodeTimeBonus` never decays, so the upgrade stays meaningful late.
    private fun decode(idx: Int): GameEvent {
        val node = nodes[idx]
        combo += 1
        cleanStreak += 1
        bestCleanStreak = max(bestCleanStreak, cleanStreak)
        // A completed DAEMON SET arms a one-shot ×N bonus for this next decode (issue #3).
        val multiplier = effectiveMultiplier * nextDecodeBonus
        if (nextDecodeBonus > 1) { nextDecodeBonus = 1 }   // consumed
        val refill = refillFactor
        when (node.type) {
            standardDaemon -> {
                score += config.scoreStandard * multiplier
                ramRemaining = min(ramCapacity, ramRemaining + config.bonusStandardDecode * refill + decodeTimeBonus)
            }
            armoredDaemon -> {
                score += config.scoreArmored * multiplier
                ramRemaining = min(ramCapacity, ramRemaining + config.bonusArmoredDecode * refill + decodeTimeBonus)
            }
            dataCache -> {
                score += config.scoreCache * multiplier
                ramRemaining = min(ramCapacity, ramRemaining + config.bonusCacheDecode * refill + decodeTimeBonus)
            }
            wormDaemon -> {
                score += config.scoreWorm * multiplier
                ramRemaining = min(ramCapacity, ramRemaining + config.bonusStandardDecode * refill + decodeTimeBonus)
            }
            firewallBomb, powerUp, intrusion -> {} // never decoded (power-ups → applyPowerUp, intrusion → clearIntrusion)
        }
        nodes.removeAt(idx)
        return GameEvent.NodeDecoded(node.type, cell = node.cellIndex)
    }

    /// Orthogonal in-bounds neighbors of a flattened cell index (for worm hops).
    private fun adjacentCells(index: Int): List<Int> {
        val cols = gridSize.columns; val rows = gridSize.rows
        val r = index / cols; val c = index % cols
        var out: MutableList<Int> = mutableListOf()
        if (r > 0) { out.add(index - cols) }
        if (r < rows - 1) { out.add(index + cols) }
        if (c > 0) { out.add(index - 1) }
        if (c < cols - 1) { out.add(index + 1) }
        return out
    }

    /// Procedurally pick a free cell + a node type (seeded). Nil if grid full.
    /// During fever only golden bonus daemons (standard) spawn — no hazards.
    private fun spawnNode(): GridNode? {
        val occupied = nodes.map { it.cellIndex }.toSet()
        val free = (0..<gridSize.cellCount).filter { !occupied.contains(it) }
        val cell = rng.pick(free) ?: return null

        val type: NodeType
        if (feverActive) {
            type = standardDaemon
        } else {
            val roll = rng.fraction()
            if (roll < config.firewallSpawnChance) {
                type = firewallBomb
            } else if (roll < config.firewallSpawnChance + config.armoredSpawnChance) {
                type = armoredDaemon
            } else if (roll < config.firewallSpawnChance + config.armoredSpawnChance + config.cacheSpawnChance) {
                type = dataCache
            } else if (roll < config.firewallSpawnChance + config.armoredSpawnChance + config.cacheSpawnChance + config.wormSpawnChance) {
                type = wormDaemon
            } else if (roll < config.firewallSpawnChance + config.armoredSpawnChance + config.cacheSpawnChance + config.wormSpawnChance + config.powerUpSpawnChance) {
                type = powerUp
            } else {
                type = standardDaemon
            }
        }

        // Cache + power-ups live briefly (grab fast); a worm lives a touch longer and
        // gets a hop schedule; a power-up carries a random kind.
        val baseLife = config.nodeLifespan(scaledScore)
        val lifespan: Double
        var nextHop: Double? = null
        var kind: PowerUpKind? = null
        when (type) {
            dataCache -> lifespan = baseLife * config.cacheLifespanFactor
            wormDaemon -> { lifespan = baseLife * config.wormLifespanFactor; nextHop = clock + config.wormHopInterval }
            powerUp -> { lifespan = baseLife * config.powerLifespanFactor; kind = rng.pick(config.powerUpKinds)
                    ?: timeFreeze }
            else -> lifespan = baseLife
        }
        return GridNode(cellIndex = cell, type = type, lifespan = lifespan, spawnedAt = clock, nextHopAt = nextHop,
            powerKind = kind)
    }

    private fun endGame(reason: GameOverReason): GameEvent {
        isGameOver = true
        gameOverReason = reason
        // End fever too, so the fever atmosphere/banner doesn't stick on the
        // game-over screen (ending mid-fever otherwise froze the visuals — tick()
        // returns early once the game is over and never clears it).
        feverActive = false
        feverRemaining = 0.0
        dmzZone = setOf()           // drop the zone outline so it doesn't stick on game-over
        return GameEvent.GameOver(reason)
    }
}

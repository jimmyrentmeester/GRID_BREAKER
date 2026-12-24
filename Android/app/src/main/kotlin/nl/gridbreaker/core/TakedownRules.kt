package nl.gridbreaker.core

import kotlin.math.*

// The sixteen rules of TAKEDOWN, on top of the BREACH engine. A rule sees every touch
// first, turns each detonation into progress, and runs its own clock. It mirrors
// scripts/breach/takedown.mjs step by step, including the order of random draws;
// scripts/enginecheck/takedown.swift replays recorded games to prove it.

/// What a rule reports, next to the events every BREACH game has.
sealed interface JobEvent {
    /// STASIS caught a cut.
    data class Stasis(val cell: Int?) : JobEvent
    // HALCYON
    data class PacketDropped(val cell: Int) : JobEvent
    data class Delivered(val value: Int) : JobEvent
    data class Click(val value: Int) : JobEvent
    data object Jammed : JobEvent
    data object Blinked : JobEvent
    data object EyeOpened : JobEvent
    data object ShieldDown : JobEvent
    data object ShieldUp : JobEvent
    // HELIX
    data object Ping : JobEvent
    data class Overrun(val cells: List<Int>) : JobEvent
    data class Hatched(val cell: Int) : JobEvent
    data class Clanked(val cell: Int) : JobEvent
    data object Slithered : JobEvent
    data class Exposed(val round: Int) : JobEvent
    data class Regrown(val round: Int) : JobEvent
    data object Fed : JobEvent
    // AURUM
    data class KeyShown(val cell: Int, val step: Int) : JobEvent
    /// nil when the finger left with the code half drawn.
    data class WrongKey(val cell: Int?) : JobEvent
    data object VaultOpened : JobEvent
    data object VaultShut : JobEvent
    // KRYOS
    data class Froze(val cell: Int) : JobEvent
    data class Chipped(val cell: Int) : JobEvent
    data class Melted(val cell: Int) : JobEvent
    data object Drifted : JobEvent
    data object Chill : JobEvent
    data object Snapped : JobEvent
    data class Thawed(val held: Boolean) : JobEvent
    data class Burned(val heat: Int) : JobEvent
    data class Cooled(val heat: Int) : JobEvent
    /// A boss reached its next stage.
    data class Stage(val value: Int) : JobEvent
    data object Won : JobEvent
}

/// The state of a rule: plain values, so the view can read all of it from a snapshot.
class JobRule private constructor(
    val job: TakedownJob,
    val weapon: StolenWeapon?,
    /// Boss defences that are online.
    val up: Set<BossDefence>,
) {
    data class Light(
        var x: Double,
        var y: Double,
        var tx: Double = 0.0,
        var ty: Double = 0.0,
        var speed: Double,
        var radius: Double,
        var chases: Boolean = false,
        var on: Boolean = true,
    )

    /// Lights that catch a fingertip.
    data class Lights(
        var list: MutableList<Light> = mutableListOf(),
        /// Seconds a fingertip may stay in one.
        var patience: Double,
        /// 0…1: how close it is to catching you.
        var seen: Double = 0.0,
    ) {
        fun covers(x: Double, y: Double): Boolean {
            return list.any { it.on && ((it.x - x) * (it.x - x) + (it.y - y) * (it.y - y)).let(::sqrt) < it.radius }
        }
    }

    /// A body that crawls over the grid, tail first in `ids`.
    data class Snake(
        var ids: MutableList<Int> = mutableListOf(),
        var head: Int? = null,
        var step: Double,
        var timer: Double = -0.5,
        /// Leaves a firewall behind every so many moves; 0 is never.
        var trail: Int = 0,
        var moves: Int = 0,
        var length: Int,
        var age: Double = 0.0,
        /// Hydra's own body, not a hatchling.
        var isMain: Boolean = false,
    )

    /// Keys that must be drawn in the order they lit up.
    data class Lock(
        var hides: Boolean,
        var ids: List<Int> = listOf(),
        var timer: Double = 0.0,
        var pace: Double = 0.34,
    ) {
        val lit: Int get() = if (timer >= 0) min(ids.size, 1 + (timer / pace).toInt()) else 0
        val isShown: Boolean get() = !hides || timer < pace * ids.size.toDouble() + 0.7
    }

    /// Traces that aim at your line.
    data class Wires(var every: Double, var timer: Double = 0.0)

    /// Blocks that fill the floor and only break from a blast beside them.
    data class Ice(var every: Double, var limit: Int, var timer: Double = 0.0)

    /// Rows that slide, neighbours in opposite directions.
    data class Floor(
        var every: Double,
        var timer: Double = 0.0,
        var direction: Int = 0,
    ) {
        fun way(row: Int): Int = if ((row + direction) % 2 == 0) 1 else -1
    }

    /// Freezes that punish any movement of a held line.
    data class Cold(
        var every: Double,
        var timer: Double = 0.0,
        var state: State = State.calm,
        var from: Touch? = null,
        var multiplier: Int = 1,
    ) {
        enum class State { calm, warning, frozen }
    }

    /// OVERSEER: seconds of slowed time this line has used.
    var focus: Double = 0.0
    var stasisReady: Boolean = weapon == StolenWeapon.stasis
    /// Healing builds up in whole points, so the core stays an integer.
    var healing: Double = 0.0

    var lights: Lights? = null
    var snakes: MutableList<Snake> = mutableListOf()
    var lock: Lock? = null
    var wires: Wires? = null
    var ice: Ice? = null
    var floor: Floor? = null
    var cold: Cold? = null

    // Plain counters; each rule uses the few it needs.
    var timer: Double = 0.0
    var done: Int = 0
    var stage: Int = 0
    var stageTimer: Double = 0.0
    var heat: Int = 0
    /// Seconds a boss is open for: a blink, a bare heart, an open vault.
    var open: Double = 0.0
    var delivering: Boolean = false
    var sequence: MutableList<Int> = mutableListOf()
    var shieldOn: Boolean = false
    var shieldWant: Int = 0
    var shieldTimer: Double = 0.0
    var blink: Double = 0.0
    var ping: Double = 9.0
    var call: Double = 0.0
    var usualCache: Double = 0.0

    constructor(job: TakedownJob, loadout: TakedownLoadout) : this(job, loadout.weapon, loadout.defences)

    /// For a snapshot: nothing in it moves along with the fight.
    fun copy(): JobRule {
        val from = this
        return JobRule(job, weapon, up).apply {
            focus = from.focus
            stasisReady = from.stasisReady
            healing = from.healing
            lights = from.lights?.run { copy(list = list.map { it.copy() }.toMutableList()) }
            snakes = from.snakes.map { it.copy(ids = it.ids.toMutableList()) }.toMutableList()
            lock = from.lock?.run { copy(ids = ids.toList()) }
            wires = from.wires?.copy()
            ice = from.ice?.copy()
            floor = from.floor?.copy()
            cold = from.cold?.copy()
            timer = from.timer
            done = from.done
            stage = from.stage
            stageTimer = from.stageTimer
            heat = from.heat
            open = from.open
            delivering = from.delivering
            sequence = from.sequence
            shieldOn = from.shieldOn
            shieldWant = from.shieldWant
            shieldTimer = from.shieldTimer
            blink = from.blink
            ping = from.ping
            call = from.call
            usualCache = from.usualCache
        }
    }

    // What the view needs to know.
    /// The number of links the lock or the shield asks for; 0 is any.
    val want: Int get() {
        when (job.rule) {
            tumbler -> return if (sequence.indices.contains(done)) sequence[done] else 0
            argus -> return if (shieldOn) shieldWant else 0
            else -> return 0
        }
    }
    val isDark: Boolean get() = job.rule == dark || (job.rule == hydra && up.contains(dark))
    /// ZERO: what its heat adds to every hit.
    val power: Double get() = 1 + 0.5 * heat.toDouble()
    val zeroHold: Double get() = 4.6 - 0.5 * stage.toDouble()

    companion object {
        val barTop: Int = 8
        val barStep: Double = 0.55
        val sporeLimit: Int = 12
    }
}

private val forever: Double = 1e9

/// Pieces of a rule stay until the rule takes them away.
val BreachNode.isEndless: Boolean get() = maxLife >= 1e8

/// An engine that plays a job of the campaign.
fun BreachEngine(job: TakedownJob, loadout: TakedownLoadout, seed: ULong): BreachEngine =
    BreachEngine(seed, config = job.config).apply { take(job, loadout) }

private fun BreachEngine.take(job: TakedownJob, loadout: TakedownLoadout) {
    exploits = loadout.exploits.filter { it.value > 0 }.toMutableMap()
    ramMax += 5.0 * level(buffer).toDouble()
    ram = ramMax
    start(job, loadout)
}

/// Puts a job on the board. RAM, exploits and heat stay as they are, so a run can go on to the next one.
fun BreachEngine.start(job: TakedownJob, loadout: TakedownLoadout) {
    layer = job.tier
    columns = job.columns
    cooldowns = MutableList(cellCount) { 0.0 }
    layerGhosts = level(ghost)
    coreMax = job.goal
    core = job.goal
    rule = JobRule(job = job, loadout = loadout)
    setUpRule(job.rule)
}

// MARK: Board pieces

private fun BreachEngine.node(id: Int): BreachNode? = nodes.firstOrNull { it.id == id }

/// Puts a piece of the rule on a cell, over whatever was there.

private fun BreachEngine.piece(cell: Int, kind: BreachKind, value: Int = 0): Int {
    clear(cell)
    val id = nextID
    nextID += 1
    nodes.add(BreachNode(id = id, cell = cell, kind = kind, life = forever, maxLife = forever, shell = false,
        hop = forever, isFixed = true, value = value))
    return id
}

private fun BreachEngine.clear(cell: Int) {
    val i = indexAt(cell) ?: return
    val id = nodes[i].id
    chain.removeAll { it == id }
    nodes.removeAt(i)
}

private fun BreachEngine.looseWall(cell: Int, life: Double) {
    nodes.add(BreachNode(id = nextID, cell = cell, kind = firewall, life = life, maxLife = life, shell = false,
        hop = 9.0))
    nextID += 1
}

/// A random cell with nothing on it.
private fun BreachEngine.vacant(): Int? {
    val free = (0..<cellCount).filter { indexAt(it) == null }
    return if (free.isEmpty()) null else free[randomInt(free.size)]
}

private fun BreachEngine.addSweep(axis: BreachSweep.Axis, index: Int): BreachEvent {
    sweeps.add(BreachSweep(axis = axis, index = index))
    return BreachEvent.SweepWarning(axis = axis, index = index)
}

/// Takes the loose pieces of the rule off the board, so no exploit or loop can eat them.
fun BreachEngine.shelter(): List<BreachNode> {
    val kept = nodes.filter { it.isFixed && !it.linked }
    nodes.removeAll { it.isFixed && !it.linked }
    return kept
}

private fun BreachEngine.mend(amount: Double) {
    rule!!.healing += amount
    val whole = rule!!.healing.toInt()
    rule!!.healing -= whole.toDouble()
    core = min(coreMax, core + whole)
}

private fun BreachEngine.topUp(seconds: Double) { ram = min(ramMax, ram + seconds) }

/// The line falls apart, but nobody caught you: no cost.
private fun BreachEngine.dropLine() {
    for (id in chain) { val i = indexOf(id); if (i != null) { nodes[i].linked = false } }
    chain = mutableListOf()
    holding = false
}

// MARK: Set-up

private fun BreachEngine.setUpRule(kind: TakedownJob.Rule) {
    when (kind) {
        courier -> {
            placePorts()
        }
        tumbler -> {
            val wave = listOf(3, 4, 3, 5, 4, 6, 5, 6)
            for (i in 0..<coreMax) { rule!!.sequence.add(wave[i % wave.size] + (if (randomUnit() < 0.25) 1 else 0)) }
        }
        lights -> {
            rule!!.lights = JobRule.Lights(patience = 0.38)
            addLight(1.5, 0.95)
            addLight(1.9, 0.8)
        }
        argus -> {
            rule!!.lights = JobRule.Lights(patience = 0.62)
            addLight(1.7, 0.85, true)
            if (rule!!.up.contains(secondEye)) { addLight(1.7, 0.8) }
            rule!!.shieldOn = rule!!.up.contains(shield)
            rule!!.shieldWant = 3 + randomInt(3)
        }
        dark -> {
            rule!!.ping = 1.2
        }
        infection -> {
            for (n in 0..<3) {
                val cell = randomInt(cellCount)
                if (indexAt(cell) == null) { looseWall(cell, forever) }
            }
        }
        brood -> {
            growSnake(3 + randomInt(3), 0.7)
        }
        hydra -> {
            growHydra()
            rule!!.ping = 1.2
        }
        pattern -> {
            rule!!.lock = JobRule.Lock(true)
            dealKeys(3)
        }
        interest -> {
            rule!!.timer = 0.5
        }
        tripwire -> {
            rule!!.wires = JobRule.Wires(2.1)
        }
        midas -> {
            rule!!.lock = JobRule.Lock(rule!!.up.contains(hidden))
            if (rule!!.up.contains(tripwires)) { rule!!.wires = JobRule.Wires(4.2) }
            rule!!.usualCache = config.cacheChance
            dealKeys(4)
        }
        thaw -> {
            rule!!.ice = JobRule.Ice(0.95, 13)
            for (n in 0..<3) { addIce() }
        }
        drift -> {
            rule!!.floor = JobRule.Floor(1.15, direction = randomInt(2))
        }
        snap -> {
            rule!!.cold = JobRule.Cold(3.4)
        }
        zero -> {
            val direction = randomInt(2)
            if (rule!!.up.contains(armour)) { rule!!.ice = JobRule.Ice(2.1, 9) }
            if (rule!!.up.contains(drift)) { rule!!.floor = JobRule.Floor(2.2, direction = direction) }
            if (rule!!.up.contains(snaps)) { rule!!.cold = JobRule.Cold(6.0) }
            rule!!.wires = JobRule.Wires(4.6)
        }
    }
}

// MARK: Hooks, called by the engine

/// OVERSEER slows everything while a long line is held, for a short budget per line.
fun BreachEngine.ruleTime(dt: Double): Double {
    if (!holding) { rule!!.focus = 0.0 }
    if (!isSlowed) return dt
    rule!!.focus += dt * 0.35
    return dt * 0.35
}

val BreachEngine.isSlowed: Boolean get() {
    val rule = rule ?: return false
    return rule.weapon == overseer && holding && chain.size >= 5 && rule.focus < 0.8
}

/// Pieces of the rule do not count as daemons, so the board stays equally full.
val BreachEngine.ruleTarget: Int get() = if (rule == null) 0 else nodes.filter { it.isFixed && it.kind != firewall }.size

/// True when the rule dealt with the cell itself.
fun BreachEngine.ruleEnter(i: Int, events: MutableList<BreachEvent>): Boolean {
    val node = nodes[i]
    when (node.kind) {
        packet -> {
            return !chain.isEmpty()
        }
        port -> {
            if (!isCarrying) return true
            rule!!.delivering = true
            resolve(false, events)
            rule!!.delivering = false
            return true
        }
        key -> {
            val ids = rule!!.lock?.ids; if (!(!node.linked && ids != null)) return false
            val at = drawnKeys
            if (!(ids.indices.contains(at) && ids[at] == node.id)) {
                dropLine()
                ram -= 1.0
                rule!!.lock!!.timer = -0.2
                events.add(BreachEvent.Job(JobEvent.WrongKey(cell = node.cell)))
                return true
            }
            enterPlain(node.cell, events)
            if (at == ids.size - 1) { resolve(false, events) }
            return true
        }
        segment -> {
            val snake = rule!!.snakes.firstOrNull { it.ids.contains(node.id) }; if (!(!node.linked
                    && snake != null)) return false
            if (tail(snake) == node.id) { return false }
            events.add(BreachEvent.Job(JobEvent.Clanked(cell = node.cell)))
            return true
        }
        ice -> {
            return true
        }
        firewall -> {          // Hydra's head
            if (!node.isFixed) return false
            cut(bite, node.cell, events)
            return true
        }
        else -> {
            return false
        }
    }
}

/// What letting go would take off the core, for the dial.
fun BreachEngine.pending(damage: Double, line: List<BreachNode>): Double {
    if (twist != null) return damage * twistFactor(line)
    val rule = rule ?: return damage
    if (!rule.job.countsDamage) return 0.0
    when (rule.job.rule) {
        argus -> {
            return if (rule.shieldOn && line.size != rule.shieldWant) 0.0 else damage * (if (rule.open > 0
                    && !rule.shieldOn) 2.0 else 1.0)
        }
        lights -> {
            return damage * (1 + (line.filter { isLit(it.cell) }.size).toDouble() / max(1, line.size).toDouble())
        }
        hydra -> return if (rule.open > 0) damage * 2.0 else 0.0
        midas -> return if (rule.open > 0) damage else 0.0
        tripwire -> return damage * (if (isClutch(line)) 1.6 * config.clutchMult else 0.2)
        snap -> return damage * (rule.cold?.multiplier ?: 1).toDouble()
        zero -> {
            return damage * rule.power * max(0.4, 1 - 0.1 * iceCount.toDouble()) * (rule.cold?.multiplier ?: 1).toDouble()
        }
        else -> return damage
    }
}

/// A line in the campaign: the rule may stop it, and decides what it is worth.
fun BreachEngine.ruleResolve(circuit: Boolean, events: MutableList<BreachEvent>) {
    ruleBefore(events)
    if (chain.isEmpty()) {
        holding = false
        return
    }
    val i = indexOf(chain[0]); if (rule!!.weapon == touch && i != null && nodes[i].kind == daemon) {
        nodes[i].kind = cache
        topUp(1.0)
    }
    val hit = chain.mapNotNull(::node)
    bonusArcs = if (rule!!.weapon == fang && hit.size >= 4) 2 else 0
    val left = core
    core = forever.toInt()             // only the rule may finish the job
    val kept = shelter()
    val at = events.size
    detonate(circuit, events)
    nodes += kept
    core = left
    bonusArcs = 0

    val blast = (events[at] as? BreachEvent.Detonated)?.value?.copy() ?: return
    val result = ruleHit(blast, hit, events)
    blast.gain = max(0, min(core, result.gain.rounded().toInt()))
    blast.note = result.note
    blast.good = result.good ?: (blast.gain > 0)
    events[at] = BreachEvent.Detonated(blast)
    core -= blast.gain
    if (core > 0) {
        countContract()
        return
    }
    core = 0
    phase = breach
    phaseTimer = 0.0
    nodes = mutableListOf()
    sweeps = mutableListOf()
    val bonus = finishContract()
    events.add(BreachEvent.Breached(layer = contract?.depth ?: layer, bonus = bonus))
}

/// Before a line goes off. An empty chain afterwards means nothing detonates.
fun BreachEngine.ruleBefore(events: MutableList<BreachEvent>) {
    if (isCarrying && !rule!!.delivering) {
        // Letting go too early: the packet jumps back, the daemons still count for RAM.
        val id = chain.removeAt(0)
        val i = indexOf(id) ?: return
        nodes[i].linked = false
        events.add(BreachEvent.Job(JobEvent.PacketDropped(cell = nodes[i].cell)))
    }
    val ids = rule!!.lock?.ids; if (ids != null && drawnKeys > 0 && drawnKeys < ids.size) {
        for (id in ids) { val i = indexOf(id); if (i != null) { nodes[i].linked = false } }
        chain.removeAll { ids.contains(it) }
        rule!!.lock!!.timer = -0.2
        events.add(BreachEvent.Job(JobEvent.WrongKey(cell = null)))
    }
}

/// What a line was worth. Without a verdict it is good as soon as it gains something.
data class Hit(val gain: Double, val note: String, val good: Boolean? = null)

/// A body that lost parts to a line.
private class Cut(val snake: JobRule.Snake, val taken: Int, val dead: Boolean, val whole: Boolean)

private class Thaw(val gone: Int, val hurt: Int)

/// Turns a detonation into progress.
fun BreachEngine.ruleHit(blast: BreachDetonation, hit: List<BreachNode>,
    events: MutableList<BreachEvent>): Hit {
    val damage = blast.damage.toDouble(); val count = blast.count
    when (rule!!.job.rule) {
        courier -> {
            if (!rule!!.delivering) return Hit(0.0, "NO PACKET", false)
            placePorts()
            events.add(BreachEvent.Job(JobEvent.Delivered(count)))
            return Hit(count.toDouble(), "DELIVERED +$count")

        }
        tumbler -> {
            val want = rule!!.want
            if (!(blast.circuit || count == want)) {
                events.add(BreachEvent.Job(JobEvent.Jammed))
                return Hit(0.0, (if (count < want) "TOO SHORT" else "TOO LONG"), false)
            }
            rule!!.done += 1
            events.add(BreachEvent.Job(JobEvent.Click(rule!!.done)))
            return Hit(1.0, "CLICK")

        }
        lights -> {
            val lit = blast.cells.filter(::isLit).size
            return Hit(damage * (1 + lit.toDouble() / count.toDouble()), (if (lit > 0) "$lit IN THE LIGHT" else ""))

        }
        argus -> {
            if (rule!!.shieldOn) {
                if (!(blast.circuit || count == rule!!.shieldWant)) {
                    events.add(BreachEvent.Job(JobEvent.Jammed))
                    return Hit(0.0, "SHIELDED", false)
                }
                rule!!.shieldOn = false
                rule!!.shieldTimer = 9.0
                events.add(BreachEvent.Job(JobEvent.ShieldDown))
                return Hit(damage, "")
            }
            val gain = damage * (if (rule!!.open > 0) 2 else 1)
            if (advanceStage(gain, events)) { rule!!.lights!!.list[0].speed = 1.7 + 0.35 * rule!!.stage.toDouble() }
            return Hit(gain, (if (rule!!.open > 0) "BLIND HIT ×2" else ""))

        }
        dark, drift -> {
            return Hit(damage, "")

        }
        infection -> {
            if (!blast.circuit) return Hit(0.0, "CLOSE THE LOOP", false)
            val burned = blast.burned.size
            return Hit(burned.toDouble(), (if (burned > 0) "$burned BURNED" else "NOTHING TO BURN"), burned > 0)

        }
        brood -> {
            val cuts = settleSnakes(hit)
            val gain = cuts.sumOf { it.taken * (if (it.whole) 2 else 1) }
            return Hit(gain.toDouble(),
                (if (cuts.any { it.whole }) "WHOLE BODY ×2" else (if (cuts.isEmpty()) "NO TAIL" else "")), gain > 0)

        }
        hydra -> {
            val cuts = settleSnakes(hit)
            if (cuts.any { it.snake.isMain && it.dead }) {
                rule!!.open = 7.0
                events.add(BreachEvent.Job(JobEvent.Exposed(round = rule!!.done)))
                return Hit(damage, "")
            }
            if (rule!!.open > 0) { return Hit(damage * 2, "HEART HIT ×2", null) }
            val taken = cuts.sumOf { it.taken }
            return Hit(0.0, (if (cuts.isEmpty()) "ARMORED" else "−$taken SEGMENTS"), !cuts.isEmpty())

        }
        pattern -> {
            val keys = takeKeys(hit)
            if (keys <= 0) return Hit(0.0, "", false)
            val wave = listOf(3, 3, 4, 4, 5, 5, 6)
            rule!!.done += 1
            topUp(2.0)
            dealKeys(wave[min(rule!!.done, wave.size - 1)])
            events.add(BreachEvent.Job(JobEvent.Click(rule!!.done)))
            return Hit(keys.toDouble(), "OPEN +$keys")

        }
        interest -> {
            val bars = hit.filter { it.kind == bar }
            val sum = bars.sumOf { it.value } * (if (bars.size >= 3) 2 else 1)
            return Hit(sum.toDouble(), (if (sum > 0) "+$sum GOLD" else "NO GOLD"), sum > 0)

        }
        tripwire -> {
            if (!blast.clutch) return Hit(damage * 0.2, "TOO SAFE", false)
            topUp(1.0)
            return Hit(damage * 1.6, "JUST IN TIME")

        }
        midas -> {
            if (takeKeys(hit) > 0) {
                rule!!.open = 7.5
                config.cacheChance = 0.45
                for (i in nodes.indices) { if (!(nodes[i].kind == daemon
                        && !nodes[i].linked)) continue; nodes[i].kind = cache }
                events.add(BreachEvent.Job(JobEvent.VaultOpened))
                return Hit(damage, "")
            }
            if (rule!!.open <= 0) return Hit(0.0, "LOCKED", false)
            advanceStage(damage, events)
            return Hit(damage, "")

        }
        thaw -> {
            val r = blastIce(blast, events)
            return Hit(r.gone.toDouble(),
                (if (r.gone > 0) "${r.gone} MELTED" else (if (r.hurt > 0) "CRACKED" else "NO ICE NEAR")),
                r.gone + r.hurt > 0)

        }
        snap -> {
            val m = takeColdBonus()
            return Hit(damage * m.toDouble(), (if (m > 1) "FROZEN SOLID ×$m" else ""))

        }
        zero -> {
            if (rule!!.ice != null) { blastIce(blast, events) }
            val soak = max(0.4, 1 - 0.1 * iceCount.toDouble()); val m = takeColdBonus()
            val gain = damage * (1 + 0.5 * rule!!.heat.toDouble()) * soak * m.toDouble()
            if (count >= 3) {
                rule!!.heat = min(4, rule!!.heat + 1)
                rule!!.timer = 0.0
                events.add(BreachEvent.Job(JobEvent.Burned(heat = rule!!.heat)))
            }
            advanceStage(gain, events)
            return Hit(gain,
                (if (soak < 1) "ICE SOAKS ${(100 - soak * 100).rounded().toInt()}%" else (if (m > 1) "FROZEN SOLID ×$m" else "")), null)
        }
    }
}

/// The rule's own clock, after the board has moved.
fun BreachEngine.ruleTick(dt: Double, events: MutableList<BreachEvent>) {
    when (rule!!.job.rule) {
        courier, tumbler -> {}
        lights -> {
            tickLights(dt, events)
        }
        argus -> {
            tickArgus(dt, events)
        }
        dark -> {
            tickPing(dt, events)
        }
        infection -> {
            tickSpores(dt, events)
        }
        brood -> {
            rule!!.timer += dt
            var born: Int? = null
            if (rule!!.snakes.size < 2 && rule!!.timer > 1.1) {
                rule!!.timer = 0.0
                born = growSnake(3 + randomInt(3), 0.7)
            }
            tickSnakes(dt, events)
            val node = born?.let(::node)
            if (node != null) { events.add(BreachEvent.Job(JobEvent.Hatched(cell = node.cell))) }
        }
        hydra -> {
            tickHydra(dt, events)
        }
        pattern -> {
            tickLock(dt, events)
        }
        interest -> {
            tickBars(dt, events)
        }
        tripwire -> {
            tickWires(dt, events)
        }
        midas -> {
            if (rule!!.open > 0) {
                rule!!.open -= dt
                if (rule!!.open <= 0) {
                    rule!!.open = 0.0
                    config.cacheChance = rule!!.usualCache
                    dealKeys(4 + rule!!.stage)
                    events.add(BreachEvent.Job(JobEvent.VaultShut))
                }
            } else {
                tickLock(dt, events)
                if (rule!!.up.contains(interest)) { mend(coreMax.toDouble() * 0.006 * dt) }
            }
            tickWires(dt, events)
        }
        thaw -> {
            tickIce(dt, events)
        }
        drift -> {
            tickFloor(dt, events)
        }
        snap -> {
            tickCold(dt, events)
        }
        zero -> {
            rule!!.timer += dt
            if (rule!!.heat > 0 && rule!!.timer >= rule!!.zeroHold) {
                rule!!.timer = 0.0
                rule!!.heat -= 1
                events.add(BreachEvent.Job(JobEvent.Cooled(heat = rule!!.heat)))
            }
            if (rule!!.heat == 0 && rule!!.timer > 2) { mend(coreMax.toDouble() * 0.008 * dt) }
            tickIce(dt, events)
            tickFloor(dt, events)
            tickCold(dt, events)
            if (rule!!.stage > 0) { tickWires(dt, events) }
        }
    }
}

/// A boss turns nastier at two thirds and one third of its core.
private fun BreachEngine.advanceStage(gain: Double, events: MutableList<BreachEvent>): Boolean {
    val left = core.toDouble() - gain; val full = coreMax.toDouble()
    val next = if (left < full * 0.33) 2 else (if (left < full * 0.66) 1 else 0)
    if (!(next > rule!!.stage && left > 0)) return false
    rule!!.stage = next
    topUp(4.0)
    events.add(BreachEvent.Job(JobEvent.Stage(next)))
    return true
}

// MARK: DEAD DROP

val BreachEngine.isCarrying: Boolean get() = chain.firstOrNull()?.let(::node)?.kind == packet

private fun BreachEngine.placePorts() {
    for (cell in nodes.filter { it.isFixed }.map { it.cell }) { clear(cell) }
    val n = columns; val last = n - 1
    val side = randomInt(4); val a = randomInt(n); val b = randomInt(n)
    val ends = listOf(a * n to b * n + last, a * n + last to b * n, a to last * n + b, last * n + a to b)[side]
    piece(ends.first, packet)
    piece(ends.second, port)
}

// MARK: Lights

fun BreachEngine.addLight(speed: Double, radius: Double, chases: Boolean = false) {
    val x = randomUnit() * columns.toDouble(); val y = randomUnit() * columns.toDouble()
    rule!!.lights!!.list.add(JobRule.Light(x, y, speed = speed, radius = radius, chases = chases))
    aimLight(rule!!.lights!!.list.size - 1)
}

private fun BreachEngine.aimLight(i: Int) {
    val span = columns.toDouble() - 0.8
    val x = 0.4 + randomUnit() * span
    rule!!.lights!!.list[i].tx = x
    rule!!.lights!!.list[i].ty = 0.4 + randomUnit() * span
}

fun BreachEngine.isLit(cell: Int): Boolean {
    return rule?.lights?.covers((cell % columns).toDouble() + 0.5, (cell / columns).toDouble() + 0.5) ?: false
}

private fun BreachEngine.tickLights(dt: Double, events: MutableList<BreachEvent>) {
    val live = holding && !chain.isEmpty()
    for (i in rule!!.lights!!.list.indices) {
        val light = rule!!.lights!!.list[i]
        if (!light.on) continue
        val chasing = light.chases && live
        if (chasing) { light.tx = finger.x; light.ty = finger.y }
        val away = distance(light.x - light.tx, light.y - light.ty)
        val step = light.speed * (if (light.chases && !live) 0.55 else 1.0) * dt
        if (away > step) {
            light.x += (light.tx - light.x) / away * step
            light.y += (light.ty - light.y) / away * step
        }
        if (away <= step && !chasing) { aimLight(i) }
    }
    if (!(live && fever <= 0 && rule!!.lights!!.covers(finger.x, finger.y))) {
        rule!!.lights!!.seen = max(0.0, rule!!.lights!!.seen - dt * 2.5)
        return
    }
    rule!!.lights!!.seen += dt / rule!!.lights!!.patience
    if (rule!!.lights!!.seen < 1) return
    rule!!.lights!!.seen = 0.0
    cut(BreachEvent.CutReason.light, null, events)
}

private fun BreachEngine.tickArgus(dt: Double, events: MutableList<BreachEvent>) {
    if (rule!!.open > 0) {
        rule!!.open -= dt
        if (rule!!.open <= 0) {
            rule!!.open = 0.0
            rule!!.lights!!.list[0].on = true
            events.add(BreachEvent.Job(JobEvent.EyeOpened))
        }
    } else if (!rule!!.up.contains(unblinking)) {
        rule!!.blink += dt
        if (rule!!.blink >= 6) {
            rule!!.blink = 0.0
            rule!!.open = 2.4
            rule!!.lights!!.list[0].on = false
            events.add(BreachEvent.Job(JobEvent.Blinked))
        }
    }
    if (!rule!!.shieldOn && rule!!.up.contains(shield)) {
        rule!!.shieldTimer -= dt
        if (rule!!.shieldTimer <= 0) {
            rule!!.shieldOn = true
            rule!!.shieldWant = 3 + randomInt(3)
            events.add(BreachEvent.Job(JobEvent.ShieldUp))
        }
    }
    if (rule!!.stage > 0 && fever <= 0) {
        rule!!.stageTimer += dt
        if (rule!!.stageTimer >= (if (rule!!.stage == 1) 5.0 else 3.8)) {
            rule!!.stageTimer = 0.0
            var at = finger
            if (!holding) {
                at = Touch(randomUnit() * columns.toDouble(), randomUnit() * columns.toDouble())
            }
            fun lane(v: Double): Int = max(0, min(columns - 1, v.let(::floor).toInt()))
            val vertical = randomInt(2) == 1
            events.add(addSweep(if (vertical) column else row, lane(if (vertical) at.x else at.y)))
            if (rule!!.stage == 2) { events.add(addSweep(if (vertical) row else column,
                lane(if (vertical) at.y else at.x))) }
        }
    }
    tickLights(dt, events)
}

// MARK: Darkness and spores

private fun BreachEngine.tickPing(dt: Double, events: MutableList<BreachEvent>) {
    rule!!.ping += dt
    if (rule!!.ping < 3.4) return
    rule!!.ping = 0.0
    if (rule!!.isDark) { events.add(BreachEvent.Job(JobEvent.Ping)) }
}

val BreachEngine.sporeCount: Int get() = nodes.filter { it.kind == firewall }.size

private fun BreachEngine.tickSpores(dt: Double, events: MutableList<BreachEvent>) {
    for (i in nodes.indices) { if (nodes[i].kind != firewall) continue
        nodes[i].life = forever
        nodes[i].maxLife = forever
    }
    rule!!.timer += dt
    if (rule!!.timer >= 1.15) {
        rule!!.timer = 0.0
        val from = nodes.filter { it.kind == firewall }
        var pool: MutableList<Int> = mutableListOf()
        for (cell in if (from.isEmpty()) (0..<cellCount).toList() else from.flatMap { adjacent(it.cell) }) {
            if (indexAt(cell) == null && !pool.contains(cell)) { pool.add(cell) }
        }
        if (!pool.isEmpty()) {
            val cell = pool[randomInt(pool.size)]
            looseWall(cell, forever)
            events.add(BreachEvent.Corrupted(cell = cell))
        }
    }
    if (sporeCount < JobRule.sporeLimit) return
    overrun(firewall, events)
}

/// The board is lost: everything of that kind goes, and so do six seconds.
private fun BreachEngine.overrun(kind: BreachKind, events: MutableList<BreachEvent>) {
    val cells = nodes.filter { it.kind == kind }.map { it.cell }
    nodes.removeAll { it.kind == kind }
    ram -= 6.0
    if (!chain.isEmpty()) { cut(BreachEvent.CutReason.overrun, null, events) }
    events.add(BreachEvent.Job(JobEvent.Overrun(cells = cells)))
}

// MARK: Snakes

private fun BreachEngine.isBlocked(cell: Int): Boolean {
    return indexAt(cell)?.let { nodes[it].isFixed || nodes[it].linked } ?: false
}

/// Lays a body on a free path. Returns the id of its tail.

private fun BreachEngine.growSnake(length: Int, step: Double, head: Boolean = false, trail: Int = 0,
    isMain: Boolean = false): Int? {
    val total = length + (if (head) 1 else 0)
    for (n in 0..<40) {
        val path = mutableListOf(randomInt(cellCount))
        if (isBlocked(path[0])) { continue }
        while (path.size < total) {
            val open = adjacent(path[path.size - 1]).filter { !path.contains(it) && !isBlocked(it) }
            if (open.isEmpty()) { break }
            path.add(open[randomInt(open.size)])
        }
        if (path.size < total) { continue }
        val snake = JobRule.Snake(step = step, trail = trail, length = length, isMain = isMain)
        for ((i, cell) in path.withIndex()) {
            if (head && i == length) { snake.head = piece(cell,
                firewall) } else { snake.ids.add(piece(cell, segment)) }
        }
        rule!!.snakes.add(snake)
        return snake.ids[0]
    }
    return null
}

fun BreachEngine.tail(snake: JobRule.Snake): Int? = snake.ids.firstOrNull { node(it)?.linked == false }

private fun BreachEngine.tickSnakes(dt: Double, events: MutableList<BreachEvent>) {
    for (s in rule!!.snakes.indices) {
        rule!!.snakes[s].age += dt
        val snake = rule!!.snakes[s]
        val ids = snake.ids + listOfNotNull(snake.head)
        val parts = ids.mapNotNull(::node)
        if (parts.any { it.linked }) { continue }
        rule!!.snakes[s].timer += dt
        if (rule!!.snakes[s].timer < snake.step) { continue }
        rule!!.snakes[s].timer = 0.0
        val lead = parts.lastOrNull() ?: continue
        val open = adjacent(lead.cell).filter { cell ->
            val i = indexAt(cell) ?: return@filter true
            !nodes[i].isFixed && !nodes[i].linked && nodes[i].kind != firewall
        }
        val cells = parts.map { it.cell }
        if (open.isEmpty()) {
            if (parts.size > 1) { place(ids, cells.reversed()) }
            continue
        }
        val to = open[randomInt(open.size)]; val left = cells[0]
        clear(to)
        place(ids, cells.drop(1) + to)
        rule!!.snakes[s].moves += 1
        if (snake.trail > 0 && rule!!.snakes[s].moves % snake.trail == 0 && indexAt(left) == null) {
            looseWall(left, config.firewallLife)
            events.add(BreachEvent.Corrupted(cell = left))
        }
        events.add(BreachEvent.Job(JobEvent.Slithered))
    }
}

private fun BreachEngine.place(ids: List<Int>, cells: List<Int>) {
    for ((id, cell) in ids.zip(cells)) { val i = indexOf(id); if (i != null) { nodes[i].cell = cell } }
}

/// After a detonation: which bodies lost parts, and which are gone.
private fun BreachEngine.settleSnakes(hit: List<BreachNode>): List<Cut> {
    val gone = hit.filter { it.kind == segment }.map { it.id }.toSet()
    val out = mutableListOf<Cut>()
    for (s in rule!!.snakes.indices) {
        val taken = rule!!.snakes[s].ids.filter(gone::contains).size
        if (taken <= 0) continue
        rule!!.snakes[s].ids.removeAll(gone)
        val snake = rule!!.snakes[s]
        out.add(Cut(snake, taken, dead = snake.ids.isEmpty(), whole = taken == snake.length))
    }
    for (cut in out) { if (!cut.dead) continue; val head = cut.snake.head; if (head != null) { nodes.removeAll { it.id == head } } }
    rule!!.snakes.removeAll { it.ids.isEmpty() }
    return out
}


private fun BreachEngine.growHydra(): Boolean {
    rule!!.open = 0.0
    val round = rule!!.done + 1
    val grown = growSnake(min(8, 4 + round), max(0.42, 0.72 - 0.07 * round.toDouble()), true,
        (if (rule!!.up.contains(venom)) 3 else 0), true)
    if (grown != null) { rule!!.done = round }
    return grown != null
}

private fun BreachEngine.tickHydra(dt: Double, events: MutableList<BreachEvent>) {
    tickPing(dt, events)
    if (rule!!.open > 0) {
        rule!!.open -= dt
        if (rule!!.open <= 0 && growHydra()) { events.add(BreachEvent.Job(JobEvent.Regrown(round = rule!!.done))) }
    } else if (!rule!!.snakes.any { it.isMain }) {
        if (growHydra()) { events.add(BreachEvent.Job(JobEvent.Regrown(round = rule!!.done))) }
    } else if (rule!!.up.contains(brood)) {
        rule!!.call += dt
        if (rule!!.call >= 6 && rule!!.snakes.size < 2) {
            rule!!.call = 0.0
            val node = growSnake(2, 0.8)?.let(::node)
            if (node != null) { events.add(BreachEvent.Job(JobEvent.Hatched(cell = node.cell))) }
        }
        // A hatchling left alone feeds the body.
        val kid = rule!!.snakes.firstOrNull { !it.isMain && it.age > 7 }
        if (kid != null && !kid.ids.any { node(it)?.linked == true }) {
            for (id in kid.ids) { val cell = node(id)?.cell; if (cell != null) { clear(cell) } }
            rule!!.snakes.removeAll { it == kid }
            mend(coreMax.toDouble() * 0.05)
            events.add(BreachEvent.Job(JobEvent.Fed))
    }
}
    tickSnakes(dt, events)
}

// MARK: Keys

/// How many keys of the code the line holds.
val BreachEngine.drawnKeys: Int get() = rule?.lock?.ids?.count { node(it)?.linked == true } ?: 0

private fun BreachEngine.dealKeys(length: Int) {
    for (id in rule!!.lock!!.ids) { val cell = node(id)?.cell; if (cell != null) { clear(cell) } }
    rule!!.lock!!.ids = listOf()
    rule!!.lock!!.timer = -0.35
    for (n in 0..<60) {
        val path = mutableListOf(randomInt(cellCount))
        while (path.size < length) {
            val open = (0..<cellCount).filter { isNear(path[path.size - 1], it) && !path.contains(it) }
            if (open.isEmpty()) { break }
            path.add(open[randomInt(open.size)])
        }
        if (path.size != length) continue
        rule!!.lock!!.ids = path.map { piece(it, key) }
        return
    }
}

private fun BreachEngine.takeKeys(hit: List<BreachNode>): Int {
    val keys = hit.filter { it.kind == key }.size
    if (keys > 0) { rule!!.lock!!.ids = listOf() }
    return keys
}

private fun BreachEngine.tickLock(dt: Double, events: MutableList<BreachEvent>) {
    val before = rule!!.lock!!.lit
    rule!!.lock!!.timer += dt
    val now = rule!!.lock!!.lit
    if (now <= before) return
    val node = node(rule!!.lock!!.ids[now - 1]) ?: return
    events.add(BreachEvent.Job(JobEvent.KeyShown(cell = node.cell, step = now)))
}

// MARK: Gold bars and tripwires

private fun BreachEngine.tickBars(dt: Double, events: MutableList<BreachEvent>) {
    rule!!.timer += dt
    for (id in nodes.filter { it.kind == bar }.map { it.id }) {
        val i = indexOf(id); if (!(i != null && !nodes[i].linked)) continue
        nodes[i].age += dt
        nodes[i].value = min(JobRule.barTop, 1 + (nodes[i].age / JobRule.barStep).toInt())
        if (nodes[i].age >= JobRule.barStep * (JobRule.barTop + 1).toDouble()) {
            val cell = nodes[i].cell
            clear(cell)
            events.add(BreachEvent.Faded(cell = cell))
        }
    }
    if (!(rule!!.timer >= 0.75 && nodes.filter { it.kind == bar }.size < 6)) return
    rule!!.timer = 0.0
    val cell = vacant() ?: return
    piece(cell, bar, 1)
    events.add(BreachEvent.Spawned(cell = cell, kind = bar))
}

private fun BreachEngine.tickWires(dt: Double, events: MutableList<BreachEvent>) {
    if (!(rule!!.wires != null && fever <= 0)) return
    rule!!.wires!!.timer += dt
    if (rule!!.wires!!.timer < rule!!.wires!!.every) return
    rule!!.wires!!.timer = 0.0
    val axis: BreachSweep.Axis = if (randomInt(2) == 0) row else column
    val cell = if (chain.isEmpty()) randomInt(cellCount) else node(chain[randomInt(chain.size)])?.cell ?: 0
    events.add(addSweep(axis, (if (axis == row) cell / columns else cell % columns)))
}

// MARK: Ice, floor and cold

val BreachEngine.iceCount: Int get() = nodes.filter { it.kind == ice }.size

private fun BreachEngine.addIce(): Int? {
    val cell = vacant() ?: return null
    piece(cell, ice, 2)
    return cell
}

private fun BreachEngine.tickIce(dt: Double, events: MutableList<BreachEvent>) {
    if (rule!!.ice == null) return
    rule!!.ice!!.timer += dt
    if (rule!!.ice!!.timer < rule!!.ice!!.every) return
    rule!!.ice!!.timer = 0.0
    if (iceCount >= rule!!.ice!!.limit) return overrun(BreachKind.ice, events)
    val cell = addIce(); if (cell != null) { events.add(BreachEvent.Job(JobEvent.Froze(cell = cell))) }
}

private fun BreachEngine.blastIce(blast: BreachDetonation, events: MutableList<BreachEvent>): Thaw {
    var gone = 0; var hurt = 0
    for (block in nodes.filter { block -> block.kind == ice && blast.cells.any { isNear(it, block.cell) } }) {
        val i = indexOf(block.id) ?: continue
        nodes[i].value -= if (blast.count >= 5) 2 else 1
        if (nodes[i].value <= 0) {
            gone += 1
            clear(block.cell)
            events.add(BreachEvent.Job(JobEvent.Melted(cell = block.cell)))
        } else {
            hurt += 1
            events.add(BreachEvent.Job(JobEvent.Chipped(cell = block.cell)))
        }
    }
    return Thaw(gone, hurt)
}

private fun BreachEngine.tickFloor(dt: Double, events: MutableList<BreachEvent>) {
    if (rule!!.floor == null) return
    rule!!.floor!!.timer += dt
    if (rule!!.floor!!.timer < rule!!.floor!!.every) return
    rule!!.floor!!.timer = 0.0
    val n = columns; val held = chain.mapNotNull(::node).map { it.cell / n }.toSet()
    for (i in nodes.indices) {
        val row = nodes[i].cell / n
        if (!held.contains(row)) { nodes[i].cell = row * n + (nodes[i].cell % n + rule!!.floor!!.way(row) + n) % n }
    }
    events.add(BreachEvent.Job(JobEvent.Drifted))
}

fun BreachEngine.takeColdBonus(): Int {
    val m = rule!!.cold?.multiplier ?: return 1
    rule!!.cold!!.multiplier = 1
    return m
}

private fun BreachEngine.tickCold(dt: Double, events: MutableList<BreachEvent>) {
    val cold = rule!!.cold ?: return
    val live = holding && !chain.isEmpty(); val at = finger
    cold.timer += dt
    if (!live) {
        cold.multiplier = 1
        cold.from = null
    }
    when (cold.state) {
        calm -> {
            if (cold.timer < cold.every) return
            cold.timer = 0.0
            cold.state = warning
            events.add(BreachEvent.Job(JobEvent.Chill))
        }
        warning -> {
            if (cold.timer < 1) return
            cold.timer = 0.0
            cold.state = frozen
            cold.from = if (live) at else null
            events.add(BreachEvent.Job(JobEvent.Snapped))
        }
        frozen -> {
            // Nothing ages while it is frozen.
            for (i in nodes.indices) { if (nodes[i].isFixed) continue; nodes[i].life += dt }
            if (live) {
                val from = cold.from ?: at
                cold.from = from
                if (distance(from.x - at.x, from.y - at.y) > 0.35) {
                    cold.from = at
                    cut(BreachEvent.CutReason.cold, null, events)
                    return
                }
            }
            if (cold.timer < 1.2) return
            cold.timer = 0.0
            cold.state = calm
            if (live) { cold.multiplier = min(4, cold.multiplier * 2) }
            events.add(BreachEvent.Job(JobEvent.Thawed(held = live)))
        }
    }
}
// }

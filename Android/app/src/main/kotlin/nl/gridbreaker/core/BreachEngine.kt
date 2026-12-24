package nl.gridbreaker.core

import kotlin.math.*

// BREACH: draw one line through the daemons, let go, and the chain detonates into the
// data core. This file is the only authority on what happened; the view forwards raw
// touches in grid units and renders what the engine reports.

data class BreachNode(
    val id: Int,
    var cell: Int,
    var kind: BreachKind,
    var life: Double,
    var maxLife: Double,
    var linked: Boolean = false,
    /// Armored only: the shell is still closed.
    var shell: Boolean,
    var hop: Double,
    /// Put there by a campaign rule, which is also the only one to take it away.
    var isFixed: Boolean = false,
    /// Gold bar: what it is worth. Ice: blasts it can still take.
    var value: Int = 0,
    var age: Double = 0.0,
) {
    val lifeFraction: Double get() = max(0.0, life / maxLife)
}

/// Where the finger is, in cells.
data class Touch(val x: Double, val y: Double)

/// A trace that telegraphs a row or column and then severs any line crossing it.
data class BreachSweep(
    val axis: Axis,
    val index: Int,
    var time: Double = 0.0,
    var fired: Boolean = false,
) {
    enum class Axis { row, column }
}

data class BreachStats(
    var bestChain: Int = 0,
    var links: Int = 0,
    var circuits: Int = 0,
    var fevers: Int = 0,
    var cuts: Int = 0,
    var clutches: Int = 0,
)

enum class BreachPhase { play, breach, draft, over, won }

data class BreachDetonation(
    var cells: List<Int>,
    var kinds: List<BreachKind>,
    var arcs: List<Int>,
    var burned: List<Int>,
    var damage: Int,
    var circuit: Boolean,
    var clutch: Boolean,
    var refill: Double,
    /// What it took off the core. The damage in a run; in the campaign the rule decides.
    var gain: Int = 0,
    /// A word from the rule in play, such as TOO SHORT.
    var note: String = "",
    var good: Boolean = true,
) {
    val count: Int get() = cells.size
}

sealed interface BreachEvent {
    enum class CutReason { wall, sweep, light, bite, overrun, cold }

    data class Spawned(val cell: Int, val kind: BreachKind) : BreachEvent
    data class Faded(val cell: Int) : BreachEvent
    data class Corrupted(val cell: Int) : BreachEvent
    data class Hopped(val id: Int, val from: Int, val to: Int) : BreachEvent
    data class Linked(val cell: Int, val kind: BreachKind, val count: Int) : BreachEvent
    data class Cracked(val cell: Int) : BreachEvent
    data class Ghosted(val cell: Int) : BreachEvent
    data class Cut(val reason: CutReason, val cell: Int?, val cells: List<Int>) : BreachEvent
    data class Detonated(val value: BreachDetonation) : BreachEvent
    data class SweepWarning(val axis: BreachSweep.Axis, val index: Int) : BreachEvent
    data class SweepFired(val axis: BreachSweep.Axis, val index: Int) : BreachEvent
    data object FeverStarted : BreachEvent
    data object FeverEnded : BreachEvent
    data object Rebooted : BreachEvent
    data class Breached(val layer: Int, val bonus: Int) : BreachEvent
    data object DraftReady : BreachEvent
    data class LayerStarted(val layer: Int) : BreachEvent
    data object GameOver : BreachEvent
    data class Job(val value: JobEvent) : BreachEvent
}

/// Everything a view may know about a run at one instant.
data class BreachSnapshot(
    val phase: BreachPhase,
    val layer: Int,
    val isBoss: Boolean,
    val columns: Int,
    val score: Int,
    val ram: Double,
    val ramMax: Double,
    val heat: Double,
    val fever: Double,
    val feverMax: Double,
    val core: Int,
    val coreMax: Int,
    val nodes: List<BreachNode>,
    /// Cells of the line in the order they were linked.
    val chain: List<Int>,
    val multiplier: Double,
    /// What letting go right now would do to the core, before arcs and circuits.
    val pendingDamage: Double,
    val circuitMin: Int,
    val sweeps: List<BreachSweep>,
    val sweepWarn: Double,
    val sweepLive: Double,
    /// Letting go at this very instant would be a clutch.
    val clutchOpen: Boolean,
    val holding: Boolean,
    val draft: List<BreachExploit>,
    val exploits: Map<BreachExploit, Int>,
    val ghostCharges: Int,
    val stats: BreachStats,
    /// The rule in play and everything it keeps track of: a campaign job, or the rule of the day.
    val rule: JobRule? = null,
    /// PROTOCOL only.
    val contract: ProtocolRun? = null,
    /// Daily only.
    val twist: DailyTwist? = null,
    val isSlowed: Boolean = false,
) {
    /// The job being played, in the campaign or in PROTOCOL; null in a run, also when the daily borrows a rule from one.
    val job: TakedownJob? get() = if (twist == null) rule?.job else null

    val ramFraction: Double get() = max(0.0, min(1.0, ram / ramMax))
    val coreFraction: Double get() = if (coreMax > 0) core.toDouble() / coreMax.toDouble() else 0.0
    fun nodeAt(cell: Int): BreachNode? = nodes.firstOrNull { it.cell == cell }
    /// QUARANTINE: spores on the grid. At `JobRule.sporeLimit` they take over.
    val sporeCount: Int get() = nodes.count { it.kind == firewall }
    /// DEAD DROP: the line starts on the packet.
    val carriesPacket: Boolean get() = chain.firstOrNull()?.let(::nodeAt)?.kind == packet
}

/// The campaign adds its rules in TakedownRules.kt, PROTOCOL in ProtocolRules.kt and the daily in DailyRules.kt,
/// which is why nothing here is private.
/// Views never hold an engine: they get a snapshot.
class BreachEngine {
    var config: BreachConfig
    val deck: BreachDeck

    var phase: BreachPhase = play
    var layer: Int = 0
    var columns: Int = 4
    var score: Int = 0
    var ram: Double
    var ramMax: Double
    var heat: Double = 0.0
    var fever: Double = 0.0
    var core: Int = 0
    var coreMax: Int = 0
    var nodes: MutableList<BreachNode> = mutableListOf()
    var sweeps: MutableList<BreachSweep> = mutableListOf()
    var draft: List<BreachExploit> = listOf()
    var exploits: MutableMap<BreachExploit, Int> = mutableMapOf()
    var stats: BreachStats = BreachStats()
    var holding: Boolean = false
    /// Seconds of actual play, without the breach and draft pauses.
    var clock: Double = 0.0
    /// Node ids of the line, in link order.
    var chain: MutableList<Int> = mutableListOf()

    var rng: SeededRNG
    var nextID: Int = 1
    var cooldowns: MutableList<Double> = mutableListOf()
    var finger = Touch(0.0, 0.0)
    /// The cell the finger last entered; only *entering* a cell can link or cut.
    var inside: Int = -1
    var spawnTimer: Double = 0.0
    var sweepTimer: Double = 0.0
    var phaseTimer: Double = 0.0
    var layerGhosts: Int = 0
    var deckGhosts: Int
    var rebootUsed: Boolean = false
    var overkill: Int = 0
    /// A campaign job, or the moving parts of the daily rule.
    var rule: JobRule? = null
    /// PROTOCOL only: the run that the job on the board is part of.
    var contract: ProtocolRun? = null
    /// Daily only: the date as a number, and its rule.
    var day: ULong? = null
    var twist: DailyTwist? = null
    /// Extra daemons this one blast arcs to (HYDRA FANG).
    var bonusArcs: Int = 0

    constructor(seed: ULong, deck: BreachDeck = BreachDeck(), config: BreachConfig = BreachConfig()) {
        this.config = config
        this.deck = deck
        rng = SeededRNG(seed = seed)
        ramMax = config.ramBase + deck.ramBonus
        ram = ramMax
        deckGhosts = deck.ghosts
        // Like in the draft: no Surge in a run without Fever.
        deck.start?.let { if (!(it == surge && config.heatPerLink == 0.0)) { install(it) } }
        enterLayer()
    }

    // MARK: Derived

    fun level(exploit: BreachExploit): Int = exploits[exploit] ?: 0
    /// The job being played, in the campaign or in PROTOCOL; null in every other run.
    val job: TakedownJob? get() = if (twist == null) rule?.job else null
    val isBoss: Boolean get() = job?.isBoss ?: (layer % config.bossEvery == 0)
    val cellCount: Int get() = columns * columns
    val feverMax: Double get() = config.feverTime + deck.feverBonus

    fun multiplier(links: Int): Double {
        return 1 + (config.multPerLink + config.ampPerLevel * level(amp).toDouble()) * max(0,
            links - 1 + level(primer)).toDouble()
    }

    val circuitMin: Int get() = max(3, config.circuitMin - (if (level(circuit) > 0) 1 else 0))

    val snapshot: BreachSnapshot get() {
        val line = chain.mapNotNull { id -> nodes.firstOrNull { it.id == id } }
        val mult = multiplier(line.size)
        val sum = line.sumOf { config.points(it.kind) }
        return BreachSnapshot(phase = phase, layer = contract?.depth ?: layer, isBoss = isBoss, columns = columns, score = score,
            ram = ram, ramMax = ramMax, heat = heat, fever = fever, feverMax = feverMax, core = core, coreMax = coreMax,
            nodes = nodes.map { it.copy() }, chain = line.map { it.cell }, multiplier = mult,
            pendingDamage = pending(sum.toDouble() * mult * (if (fever > 0) config.feverMult else 1.0), line),
            circuitMin = circuitMin, sweeps = sweeps.map { it.copy() }, sweepWarn = config.sweepWarn,
            sweepLive = config.sweepLive, clutchOpen = isClutch(line), holding = holding, draft = draft,
            exploits = exploits.toMap(), ghostCharges = layerGhosts + deckGhosts, stats = stats.copy(),
            rule = rule?.copy(), contract = contract?.copy(), twist = twist, isSlowed = isSlowed)
    }

    fun indexOf(id: Int): Int? = nodes.indexWhere { it.id == id }
    fun indexAt(cell: Int): Int? = nodes.indexWhere { it.cell == cell }

    /// Integer power as plain multiplication, so every platform agrees to the last bit.
    fun power(base: Double, exponent: Int): Double {
        var result = 1.0
        for (n in 0..<max(0, exponent)) { result *= base }
        return result
    }

    fun distance(x: Double, y: Double): Double = (x * x + y * y).let(::sqrt)

    // MARK: Randomness

    fun randomUnit(): Double = rng.unit()
    fun randomInt(count: Int): Int = rng.index(count)

    // MARK: Difficulty curves

    private val life: Double get() {
        return max(config.minLife, config.baseLife * power(config.lifeDecay, layer - 1))
    }

    private val drainFactor: Double get() {
        val l = (layer - 1).toDouble()
        return 1 + config.drainPerLayer * l + config.drainAccel * l * l
    }

    private val spawnInterval: Double get() {
        val interval = max(config.minSpawn, config.spawn * power(config.spawnDecay, layer - 1))
        return if (fever > 0) min(interval, 0.2) else interval
    }

    private val targetCount: Int get() {
        val target = (config.targetBase + config.targetPerLayer * (layer - 1).toDouble()).toInt()
        return min((cellCount.toDouble() * 0.62).toInt(), (if (fever > 0) target + 3 else target)) + ruleTarget
    }

    // MARK: Layers

    fun enterLayer() {
        layer += 1
        day?.let { rng = SeededRNG(seed = DailyHack.layerSeed(it, layer)) }
        columns = if (layer >= config.gridGrowLayer) 5 else 4
        coreMax = (config.coreBase * power(config.coreGrowth,
            layer - 1) * (if (isBoss) config.bossFactor else 1.0)).rounded().toInt()
        core = coreMax - min(overkill, (coreMax.toDouble() * config.carryMax).toInt())
        overkill = 0
        nodes = mutableListOf()
        cooldowns = MutableList(cellCount) { 0.0 }
        chain = mutableListOf()
        holding = false
        inside = -1
        sweeps = mutableListOf()
        spawnTimer = 0.0
        sweepTimer = 0.0
        layerGhosts = level(ghost)
        phase = play
        phaseTimer = 0.0
        setUpTwist()
    }

    fun rollDraft(): List<BreachExploit> {
        day?.let { return dailyDraft(it) }
        val pool = BreachExploit.entries.filter {
            level(it) < it.maxLevel && !(it == reboot && rebootUsed)
                && !(it == surge && config.heatPerLink == 0.0)     // a run without Fever
        }.toMutableList()
        var picks: MutableList<BreachExploit> = mutableListOf()
        while (picks.size < 3 && !pool.isEmpty()) {
            picks.add(pool.removeAt(randomInt(pool.size)))
        }
        return picks
    }

    /// Install one of the offered exploits and dive. Once every exploit is maxed out the
    /// draft is empty, and any index simply dives.
    fun pick(index: Int): List<BreachEvent> {
        if (!(phase == BreachPhase.draft && draft.isEmpty() || draft.indices.contains(index))) return listOf()
        if (!draft.isEmpty()) {
            install(draft[index])
        }
        draft = listOf()
        if (contract == null) { enterLayer() } else { nextContract() }
        return listOf(BreachEvent.LayerStarted(layer = contract?.depth ?: layer))
    }

    fun install(exploit: BreachExploit) {
        exploits[exploit] = level(exploit) + 1
        if (exploit != buffer) return
        ramMax += 5.0
        ram = min(ramMax, ram + 5)
    }

    // MARK: Time

    fun tick(dt: Double): List<BreachEvent> {
        if (!(dt > 0 && phase == play || phase == breach)) return listOf()
        if (phase == breach) {
            phaseTimer += dt
            if (phaseTimer < config.breachTime) return listOf()
            if (job != null && contract == null) {
                phase = BreachPhase.won
                return listOf(BreachEvent.Job(JobEvent.Won))
            }
            phase = BreachPhase.draft
            draft = rollDraft()
            if (contract != null) { planContract() }
            return listOf(BreachEvent.DraftReady)
        }

        var events: MutableList<BreachEvent> = mutableListOf()
        val dt = if (rule == null) dt else ruleTime(dt)
        clock += dt
        val lineHeld = holding && !chain.isEmpty()
        // COLD BOOT slows the grid, never the RAM clock.
        val world = if (lineHeld) dt * (1 - 0.22 * level(cold).toDouble()) else dt
        if (fever > 0) {
            fever -= dt
            if (fever <= 0) {
                fever = 0.0
                heat = 0.0
                events.add(BreachEvent.FeverEnded)
            }
        }
        ram -= dt * (config.drain * drainFactor + (if (lineHeld) config.holdDrain else 0.0)) * (if (fever > 0) 0.5 else 1.0)
        for (i in cooldowns.indices) { if (cooldowns[i] <= 0) continue; cooldowns[i] -= world }

        ageNodes(world, events)
        spawnNodes(world, events)
        runSweeps(world, events)
        checkRAM(events)
        if (rule != null && phase == play) {
            ruleTick(dt, events)
            checkRAM(events)
        }
        return events
    }

    /// A daemon you ignore corrupts into a firewall. Linked nodes do not age.
    fun ageNodes(world: Double, events: MutableList<BreachEvent>) {
        for (id in nodes.map { it.id }) {
            val i = indexOf(id); if (!(i != null && !nodes[i].linked)) continue
            nodes[i].life -= world
            if (nodes[i].life <= 0) {
                when (nodes[i].kind) {
                    daemon, armored, worm -> {
                        if (fever > 0) {
                            nodes[i].life = 0.5
                        } else {
                            nodes[i].kind = firewall
                            nodes[i].shell = false
                            nodes[i].life = config.firewallLife
                            nodes[i].maxLife = config.firewallLife
                            events.add(BreachEvent.Corrupted(cell = nodes[i].cell))
                        }
                    }
                    else -> {
                        events.add(BreachEvent.Faded(cell = nodes[i].cell))
                        nodes.removeAt(i)
                    }
                }
                continue
            }
            if (nodes[i].kind != worm) continue
            nodes[i].hop -= world
            if (nodes[i].hop > 0) continue
            nodes[i].hop = config.wormHop
            val from = nodes[i].cell
            val open = adjacent(from).filter { indexAt(it) == null && cooldowns[it] <= 0 }
            if (!open.isEmpty()) {
                nodes[i].cell = open[randomInt(open.size)]
                events.add(BreachEvent.Hopped(id = id, from = from, to = nodes[i].cell))
            }
        }
    }

    fun spawnNodes(world: Double, events: MutableList<BreachEvent>) {
        spawnTimer += world
        val interval = spawnInterval
        var live = nodes.filter { it.kind != firewall }.size
        while (spawnTimer >= interval && live < targetCount) {
            val node = spawn() ?: break
            spawnTimer -= interval
            live += 1
            events.add(BreachEvent.Spawned(cell = node.cell, kind = node.kind))
        }
        spawnTimer = min(spawnTimer, interval)
    }

    fun spawn(): BreachNode? {
        val free = (0..<cellCount).filter { cooldowns[it] <= 0 && indexAt(it) == null }
        if (free.isEmpty()) return null
        val cell = free[randomInt(free.size)]
        val roll = randomUnit()
        var kind = BreachKind.daemon
        if (fever <= 0) {
            val wall = min(config.firewallMax, config.firewallChance + config.firewallPerLayer * (layer - 1).toDouble())
            val cache = config.cacheChance * (1 + level(honeypot)).toDouble()
            val armored = if (layer >= config.armoredFrom) config.armoredChance else 0.0
            val worm = if (layer >= config.wormFrom) config.wormChance else 0.0
            if (roll < wall) { kind = BreachKind.firewall }
            else if (roll < wall + cache) { kind = BreachKind.cache }
            else if (roll < wall + cache + armored) { kind = BreachKind.armored }
            else if (roll < wall + cache + armored + worm) { kind = BreachKind.worm }
        }
        val span: Double
        when (kind) {
            firewall -> span = config.firewallLife
            cache -> span = life * 0.75
            armored -> span = life * 1.25
            else -> span = life
        }
        val node = BreachNode(id = nextID, cell = cell, kind = kind, life = span, maxLife = span,
            shell = kind == armored, hop = config.wormHop)
        nextID += 1
        nodes.add(node)
        return node
    }

    fun runSweeps(world: Double, events: MutableList<BreachEvent>) {
        if (layer >= config.sweepFrom && fever <= 0) {
            sweepTimer += world
            val every = if (isBoss) config.sweepBoss else max(4.5,
                config.sweepEvery - 0.25 * (layer - config.sweepFrom).toDouble())
            if (sweepTimer >= every) {
                sweepTimer = 0.0
                val axis: BreachSweep.Axis = if (randomInt(2) == 0) row else column
                val index = randomInt(columns)
                sweeps.add(BreachSweep(axis = axis, index = index))
                events.add(BreachEvent.SweepWarning(axis = axis, index = index))
            }
        }
        for (i in sweeps.indices) {
            sweeps[i].time += world
            if (!(!sweeps[i].fired && sweeps[i].time >= config.sweepWarn)) continue
            sweeps[i].fired = true
            val sweep = sweeps[i]
            events.add(BreachEvent.SweepFired(axis = sweep.axis, index = sweep.index))
            val severed = holding && chain.any { id ->
                nodes.any { it.id == id && isOn(sweep, it.cell) }
            }
            if (severed) { cut(BreachEvent.CutReason.sweep, null, events) }
        }
        val lifetime = config.sweepWarn + config.sweepLive
        sweeps.removeAll { it.time >= lifetime }
    }

    fun isOn(sweep: BreachSweep, cell: Int): Boolean {
        return (if (sweep.axis == row) cell / columns else cell % columns) == sweep.index
    }

    /// The last instant before a trace severs the line: letting go there pays extra.
    fun isClutch(line: List<BreachNode>): Boolean {
        val from = config.sweepWarn - config.clutchWindow
        return sweeps.any { sweep ->
            !sweep.fired && sweep.time >= from && line.any { isOn(sweep, it.cell) }
        }
    }

    fun adjacent(cell: Int): List<Int> {
        val row = cell / columns; val col = cell % columns
        var out: MutableList<Int> = mutableListOf()
        if (row > 0) { out.add(cell - columns) }
        if (row < columns - 1) { out.add(cell + columns) }
        if (col > 0) { out.add(cell - 1) }
        if (col < columns - 1) { out.add(cell + 1) }
        return out
    }

    fun isNear(a: Int, b: Int): Boolean {
        return a != b && abs(a / columns - b / columns) <= 1 && abs(a % columns - b % columns) <= 1
    }

    fun checkRAM(events: MutableList<BreachEvent>) {
        if (!(ram <= 0 && phase == play)) return
        val kept = if (rule == null) listOf() else shelter()
        if (level(reboot) > 0 && !rebootUsed) {
            rebootUsed = true
            ram = min(ramMax, 10.0)
            nodes.removeAll { it.kind == firewall }
            nodes += kept
            events.add(BreachEvent.Rebooted)
            return
        }
        ram = 0.0
        phase = BreachPhase.over
        holding = false
        chain = mutableListOf()
        nodes += kept
        events.add(BreachEvent.GameOver)
    }

    // MARK: Touch, in grid units (0…columns on both axes)

    /// A press claims the whole cell it lands in.
    fun press(x: Double, y: Double): List<BreachEvent> {
        if (phase != play) return listOf()
        holding = true
        chain = mutableListOf()
        for (i in nodes.indices) { nodes[i].linked = false }
        finger = Touch(x, y)
        val cell = cellIndex(x, y); if (cell == null) {
            inside = -1
            return listOf()
        }
        inside = cell
        var events: MutableList<BreachEvent> = mutableListOf()
        enter(cell, events)
        return events
    }

    /// A drag links a cell only when it passes near the centre, and firewalls are
    /// smaller still, so slipping between two of them diagonally is a fair move.
    fun move(x: Double, y: Double): List<BreachEvent> {
        if (!(holding && phase == play)) return listOf()
        var events: MutableList<BreachEvent> = mutableListOf()
        val from = finger
        val steps = max(1, (distance(x - from.x, y - from.y) / 0.12).let(::ceil).toInt())
        for (i in 1..steps) {
            if (!holding) break
            val px = from.x + (x - from.x) * i.toDouble() / steps.toDouble()
            val py = from.y + (y - from.y) * i.toDouble() / steps.toDouble()
            val cell = cellIndex(px, py); if (cell == null) {
                inside = -1
                continue
            }
            if (cell == inside) { continue }
            val offset = distance(px - (cell % columns).toDouble() - 0.5, py - (cell / columns).toDouble() - 0.5)
            val isWall = nodes.any { it.cell == cell && it.kind == firewall }
            if (offset <= (if (isWall) config.wallRadius else config.linkRadius)) {
                inside = cell
                enter(cell, events)
            } else if (inside >= 0) {
                val away = distance(px - (inside % columns).toDouble() - 0.5, py - (inside / columns).toDouble() - 0.5)
                if (away > 0.62) { inside = -1 }
            }
        }
        finger = Touch(x, y)
        return events
    }

    /// Letting go is the trigger: the whole line detonates.
    fun release(): List<BreachEvent> {
        if (!(phase == play && holding)) return listOf()
        if (chain.isEmpty()) {
            holding = false
            return listOf()
        }
        var events: MutableList<BreachEvent> = mutableListOf()
        resolve(false, events)
        return events
    }

    fun cellIndex(x: Double, y: Double): Int? {
        if (!(x >= 0 && y >= 0 && x < columns.toDouble() && y < columns.toDouble())) return null
        return y.toInt() * columns + x.toInt()
    }

    fun enter(cell: Int, events: MutableList<BreachEvent>) {
        val i = indexAt(cell) ?: return
        if (rule != null && ruleEnter(i, events)) { return }
        enterPlain(cell, events)
    }

    /// What a cell does by itself, without a campaign rule in between.
    fun enterPlain(cell: Int, events: MutableList<BreachEvent>) {
        val i = indexAt(cell) ?: return
        if (nodes[i].kind == firewall) {
            nodes.removeAt(i)
            cooldowns[cell] = config.cooldown
            if (layerGhosts > 0) {
                layerGhosts -= 1
                events.add(BreachEvent.Ghosted(cell = cell))
            } else if (deckGhosts > 0) {
                deckGhosts -= 1
                events.add(BreachEvent.Ghosted(cell = cell))
            } else {
                cut(wall, cell, events)
            }
            return
        }
        if (nodes[i].linked) {
            if (nodes[i].id == chain.firstOrNull() && chain.size >= circuitMin) {
                resolve(true, events)
            }
            return
        }
        if (nodes[i].shell && chain.size < 2) {
            nodes[i].shell = false
            nodes[i].life = max(nodes[i].life, 1.2)
            events.add(BreachEvent.Cracked(cell = cell))
            return
        }
        nodes[i].shell = false
        nodes[i].linked = true
        chain.add(nodes[i].id)
        events.add(BreachEvent.Linked(cell = cell, kind = nodes[i].kind, count = chain.size))
    }

    fun cut(reason: BreachEvent.CutReason, cell: Int?, events: MutableList<BreachEvent>) {
        if (rule?.stasisReady == true) {
            rule!!.stasisReady = false
            events.add(BreachEvent.Job(JobEvent.Stasis(cell = cell)))
            return
        }
        var cells: MutableList<Int> = mutableListOf()
        for (id in chain) {
            val i = indexOf(id) ?: continue
            cells.add(nodes[i].cell)
            nodes[i].linked = false
            nodes[i].life = max(nodes[i].life, 0.8)
        }
        chain = mutableListOf()
        holding = false
        ram -= config.cutCost
        if (fever <= 0) { heat *= 0.5 }
        stats.cuts += 1
        events.add(BreachEvent.Cut(reason = reason, cell = cell, cells = cells))
        checkRAM(events)
    }

    fun resolve(circuit: Boolean, events: MutableList<BreachEvent>) {
        if (job == null) { detonate(circuit, events) } else { ruleResolve(circuit, events) }
    }

    fun detonate(circuit: Boolean, events: MutableList<BreachEvent>) {
        val hit = chain.mapNotNull { id -> nodes.firstOrNull { it.id == id } }
        val count = hit.size
        val arcs = nodes.filter { node ->
            !node.linked && node.kind != firewall && hit.any { isNear(it.cell, node.cell) }
        }.take(level(fork) + bonusArcs)
        var burned: List<BreachNode> = listOf()
        if (circuit) {
            burned = nodes.filter { it.kind == firewall }
        } else if (level(burner) > 0 && count >= 5) {
            burned = nodes.filter { node ->
                node.kind == firewall && hit.any { isNear(it.cell, node.cell) }
            }
        }

        val sum = (hit + arcs).sumOf { config.points(it.kind) } + burned.size * 10
        val clutch = isClutch(hit)
        val twisted = twistBonus(hit, clutch)
        val mult = multiplier(count) * (if (fever > 0) config.feverMult else 1.0) * (if (circuit) config.circuitMult + 0.5 * level(BreachExploit.circuit).toDouble() else 1.0) * (if (clutch) config.clutchMult else 1.0) * twisted.factor
        val damage = (sum.toDouble() * mult).rounded().toInt()
        score += damage
        core -= damage

        val links = count.toDouble()
        val refill = (if (count > 1) config.refillLink else config.refillSolo) * links + (deck.linkBonus + 0.13 * level(leech).toDouble()) * links + config.refillLong * max(0, count - 2).toDouble()
        ram = min(ramMax, ram + refill)

        val gone = (hit + arcs + burned).map { it.id }.toSet()
        for (node in nodes) { if (!gone.contains(node.id)) continue
            cooldowns[node.cell] = config.cooldown + 0.05 * links
        }
        nodes.removeAll { gone.contains(it.id) }
        chain = mutableListOf()
        holding = false
        stats.bestChain = max(stats.bestChain, count)
        stats.links += count
        if (circuit) { stats.circuits += 1 }
        if (clutch) { stats.clutches += 1 }
        events.add(BreachEvent.Detonated(BreachDetonation(cells = hit.map { it.cell }, kinds = hit.map { it.kind },
            arcs = arcs.map { it.cell }, burned = burned.map { it.cell }, damage = damage, circuit = circuit,
            clutch = clutch, refill = refill, gain = damage, note = twisted.note)))

        if (core <= 0) {
            overkill = -core
            core = 0
            val bonus = layer * config.breachBonus
            score += bonus
            ram = min(ramMax, ram + config.refillLayer)
            phase = breach
            phaseTimer = 0.0
            nodes = mutableListOf()
            sweeps = mutableListOf()
            events.add(BreachEvent.Breached(layer = layer, bonus = bonus))
            return
        }
        if (!(fever <= 0 && count >= 3)) return
        heat += config.heatPerLink * links * (1 + 0.35 * level(surge).toDouble())
        if (heat < 1) return
        heat = 1.0
        fever = feverMax
        stats.fevers += 1
        sweeps = mutableListOf()
        for (i in nodes.indices) { if (nodes[i].kind != firewall) continue
            nodes[i].kind = daemon
            nodes[i].life = life
            nodes[i].maxLife = life
        }
        events.add(BreachEvent.FeverStarted)
    }

    /// Training only: replace the board with a fixed position.
    fun setUp(placed: List<Pair<Int, BreachKind>>, sweepRow: Int?, ram: Double, coreLeft: Int?) {
        if (phase != play) return
        cancelTouch()
        nodes = placed.mapTo(mutableListOf()) { (cell, kind) ->
            BreachNode(id = nextID++, cell = cell, kind = kind, life = life, maxLife = life,
                shell = kind == armored, hop = config.wormHop)
        }
        cooldowns = MutableList(cellCount) { 0.0 }
        sweeps = listOfNotNull(sweepRow?.let { BreachSweep(axis = row, index = it) }).toMutableList()
        this.ram = min(ramMax, ram)
        core = coreLeft ?: coreMax
    }

    /// Pausing or losing the touch drops the line without detonating or punishing it.
    fun cancelTouch() {
        for (i in nodes.indices) { nodes[i].linked = false }
        chain = mutableListOf()
        holding = false
    }
}

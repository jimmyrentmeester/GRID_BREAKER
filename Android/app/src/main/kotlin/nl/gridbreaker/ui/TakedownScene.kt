package nl.gridbreaker.ui

import androidx.compose.ui.graphics.Color
import kotlin.math.*
import java.util.Locale
import nl.gridbreaker.core.*

// What the campaign adds to the BREACH scene: the bosses, the pieces of each rule on the
// floor, and an effect for everything a rule reports. Like the rest of the scene it only
// follows the engine; nothing here decides anything.

val Corp.tint: Tint get() {
    when (this) {
        Corp.halcyon -> return Tint(0.36, 0.72, 1)
        Corp.helix -> return Tint(0.45, 1, 0.30)
        Corp.aurum -> return Tint(1, 0.70, 0.18)
        Corp.kryos -> return Tint(0.62, 0.86, 1)
    }
}

val Corp.color: Color get() = Color(tint)

/// The shape in the shader. A packet looks like the cache it is, a segment like a daemon.
val BreachKind.look: Double get() = when (this) {
    BreachKind.packet -> BreachKind.cache
    BreachKind.segment -> BreachKind.daemon
    else -> this
}.ordinal.toDouble()

/// The same shape, dressed in a set of daemons. The campaign's own pieces have only one look.
fun BreachKind.look(set: Int): Double = if (look < 5) look + 100 * set else look

val BreachEvent.CutReason.word: String get() = when (this) {
    BreachEvent.CutReason.wall -> "CUT"
    BreachEvent.CutReason.sweep -> "TRACED"
    BreachEvent.CutReason.light -> "SPOTTED"
    BreachEvent.CutReason.bite -> "BITTEN"
    BreachEvent.CutReason.overrun -> "OVERRUN"
    BreachEvent.CutReason.cold -> "YOU MOVED"
}

/// A number or word that lies on the board or on a boss, drawn by the stage view.
data class StageMark(
    var text: String,
    var at: Vec,
    var size: Double,
    var tint: Tint = BreachScene.Colors.white,
    var glow: Tint,
)

/// A boss or a piece that belongs to a part of a menu screen.
data class StageProp(
    var id: String,
    var kind: Kind,
    var frame: Area,
    var alpha: Double = 1.0,
) {
    sealed interface Kind {
        /// `guards`: which of the three defences still circle it.
        data class Boss(val corp: Corp, val damage: Double, val guards: List<Boolean>) : Kind
        data class Piece(val kind: BreachKind, val tint: Tint) : Kind
        // The Loadout: a sample of a line, of a set of daemons, of a core and of a palette.
        data class Line(val skin: TrailSkin) : Kind
        data class Daemons(val set: Int) : Kind
        data class Core(val look: CoreSkin.Look) : Kind
        data class Colours(val palette: Palette) : Kind
    }
}

/// Smoothed values behind the campaign's moving parts.
class JobLook(
    private var shownAt: DoubleArray = DoubleArray(0),
    var gloom: Double = 0.0,
    var sincePing: Double = 9.0,
    /// ARGUS: eyelids and gaze. HYDRA: how bare the heart is. MIDAS: door and wheel. ZERO: heat.
    var lid: Double = 1.0,
    var bare: Double = 0.0,
    var door: Double = 0.0,
    var wheel: Double = 0.0,
    var heat: Double = 0.0,
    var gaze: Vec = Vec.zero,
    var wheelGoal: Double = 0.0,
    var frost: Double = 0.0,
    var frozen: Double = 0.0,
    /// How long each menu prop has been there, and where its guards were last frame.
    val appear: MutableMap<String, Double> = mutableMapOf(),
    val guards: MutableMap<String, List<Guard>> = mutableMapOf(),
) {
    fun follow(rule: JobRule, state: BreachSnapshot, scene: BreachScene, dt: Double) {
        fun toward(v: Double, goal: Double, rate: Double) = v + (goal - v) * min(1.0, dt * rate)
        val corp = rule.job.corp; val open = rule.open > 0
        sincePing += dt
        gloom = toward(gloom, (if (rule.isDark) 1.0 else 0.0), 3.0)
        lid = toward(lid, (if (corp == Corp.halcyon && open) 0.0 else 1.0), 14.0)
        bare = toward(bare, (if (corp == Corp.helix && open) 1.0 else 0.0), 6.0)
        door = toward(door, (if (corp == Corp.aurum && open) 1.0 else 0.0), 7.0)
        heat = toward(heat, rule.heat.toDouble() / 4, 5.0)
        val lock = rule.lock; if (lock != null && !lock.ids.isEmpty()) {
            val drawn = lock.ids.filter { id -> state.nodes.any { it.id == id && it.linked } }.size
            wheelGoal = drawn.toDouble() * 1.05 + lock.lit.toDouble() * 0.25
        }
        wheel = toward(wheel, wheelGoal, 10.0)

        var goal = Vec(sin(scene.time * 0.7) * 0.4, 0.3)
        val finger = scene.finger; val light = rule.lights?.list?.firstOrNull()
        if (finger != null && state.holding) {
            goal = Vec((finger.x - scene.core.x) / scene.layout.size.width.toDouble() * 1.7,
                min(1.0, (finger.y - scene.core.y) / scene.layout.size.height.toDouble() * 1.6))
        } else if (light != null) {
            goal = Vec((scene.point(light.x, light.y).x - scene.core.x) / scene.layout.size.width.toDouble() * 1.5, 0.45)
        }
        gaze += (goal - gaze) * min(1.0, dt * 9)

        // Cold creeps in from the edges before it snaps.
        var creep: Double = 0.0
        val cold = rule.cold; if (cold != null) {
            if (cold.state == JobRule.Cold.State.frozen) { frozen = 1.0 } else { frozen *= exp(-dt * 7) }
            creep = if (cold.state == JobRule.Cold.State.warning) cold.timer.toDouble() else (if (cold.state == JobRule.Cold.State.frozen) 1.15 else 0.0)
        }
        frost = toward(frost, creep, (if (creep > frost) 9.0 else 5.0))

        if (!rule.isDark) {
            shownAt = DoubleArray(0)
            return
        }
        val pulse = exp(-sincePing * 1.5); val reach = scene.cellSize
        val line = state.nodes.filter { it.linked }.map { scene.center(it.cell) }
        shownAt = DoubleArray(state.columns * state.columns) { cell ->
            val at = scene.center(cell)
            var v = pulse
            if (finger != null && state.holding) { v = max(v, 1.25 - distance(finger, at) / (reach * 1.55)) }
            for (p in line) { v = max(v, 1.05 - distance(p, at) / (reach * 1.3)) }
            min(1.0, v)
        }
    }

    /// How much of a cell you can see. All of it, unless the lights are off.
    fun visible(cell: Int, floor: Double): Double {
        return if (shownAt.indices.contains(cell)) max(floor, shownAt[cell]) else 1.0
    }
}

/// Where a defence circled its boss last frame.
class Guard(val at: Vec, val up: Boolean)

private val gold: Tint get() = Corp.aurum.tint
private val frost: Tint get() = Corp.kryos.tint
private val ember: Tint = Tint(1, 0.52, 0.16)
private val bareHeart: Tint = Tint(1, 0.16, 0.34)
private val pale: Tint = Tint(0.80, 0.92, 1)
/// Behind numbers that lie on something bright.
private val shade: Tint = Tint(0.06, 0.02, 0.04)

/// Engine coordinates (cells) to the screen.
fun BreachScene.point(x: Double, y: Double): Vec {
    return (Vec(x = layout.board.minX + x * layout.cellSize(columns),
        y = layout.board.minY + y * layout.cellSize(columns)))
}

private val BreachScene.bossTop: Vec get() = core - Vec(0, layout.coreRadius.toDouble() * 1.05)

private fun BreachScene.shine(light: Double, tint: Tint) {
    flash = light
    flashTint = tint
}

private fun BreachScene.headlineSay(text: String, tint: Tint, size: Double = 28.0) {
    say(text, nextHeadline(), tint, size, 1.15, rise = 14.0)
}

// MARK: What a rule reports

fun BreachScene.handle(event: JobEvent, state: BreachSnapshot) {
    val side = cellSize; val radius = layout.coreRadius.toDouble()
    when (event) {
        is JobEvent.Stasis -> {
            hitPause = if (calm) 0.05 else 0.35
            shine(0.3, frost)
            wave(boardCenter, 1.8)
            headlineSay("STASIS", frost, 40.0)

        }
        is JobEvent.PacketDropped -> {
            val cell = event.cell
            ring(center(cell), BreachScene.Colors.white, radius = side)
            say("PACKET LOST", center(cell) - Vec(0, 20), Tint(1, 0.6, 0.65), 17.0)
        }
        is JobEvent.Delivered -> {
            schedule(0.3) { nudge(0.6) }
        }
        is JobEvent.Click -> {
            schedule(0.35) { 
                nudge(1.0)
                aberration = 0.7
                ring(core, colors.accent, radius = radius * 1.5, life = 0.5)
                burst(core, colors.accent, 22, 360.0)
            }
        }
        JobEvent.Jammed -> {
            schedule(0.2) { shake = max(shake, 5.0) }
        }
        JobEvent.Blinked -> {
            headlineSay("IT BLINKED", Corp.halcyon.tint)
        }
        JobEvent.ShieldDown -> {
            schedule(0.35) { 
                headlineSay("SHIELD DOWN", colors.accent)
                burst(core, pale, 50, 560.0, 1.4)
                wave(core, 1.2)
            }
        }
        JobEvent.ShieldUp -> {
            ring(core, pale, radius = radius * 1.9, life = 0.6)

        }
        JobEvent.Ping -> {
            job.sincePing = 0.0
            wave(boardCenter, 0.5, speed = 520.0, life = 0.9)
        }
        is JobEvent.Overrun -> {
            val cells = event.cells
            for (cell in cells) { burst(center(cell), BreachScene.Colors.danger, 16, 420.0, 1.2) }
            shine(0.4, BreachScene.Colors.danger)
            shake = 18.0
            aberration = 2.0
            hitPause = 0.1
            say("OVERRUN", boardCenter, BreachScene.Colors.danger, 40.0, 1.1)
            say("−6s RAM", boardCenter + Vec(0, 38 * layout.textScale), Tint(1, 0.7, 0.7), 20.0, 1.1)
        }
        is JobEvent.Hatched -> {
            val cell = event.cell
            burst(center(cell), colors.worm, 16, 240.0)
            ring(center(cell), colors.worm, radius = side)
        }
        is JobEvent.Clanked -> {
            val cell = event.cell
            ring(center(cell), Tint(0.7, 0.8, 0.8), radius = side * 0.6)
            burst(center(cell), Tint(0.7, 0.9, 0.8), 6, 160.0, 0.7)
        }
        is JobEvent.Exposed -> {
            schedule(0.45) { 
                shine(0.3, bareHeart)
                wave(core, 2.0, speed = 900.0, life = 0.9)
                shake = 14.0
                headlineSay("HEART EXPOSED", bareHeart)
            }
        }
        is JobEvent.Regrown -> {
            headlineSay("IT GROWS BACK", colors.worm, 24.0)
        }
        JobEvent.Fed -> {
            ring(core, colors.worm, radius = radius * 1.8, life = 0.6)
            headlineSay("FED BY ITS BROOD", colors.worm, 20.0)

        }
        is JobEvent.KeyShown -> {
            val cell = event.cell
            pulse[cell] = 1.4
            ring(center(cell), gold, radius = side * 0.8, life = 0.4)
        }
        is JobEvent.WrongKey -> {
            val cell = event.cell
            if (cell == null) return
            burst(center(cell), BreachScene.Colors.danger, 16, 280.0)
            say("WRONG KEY", center(cell) - Vec(0, 24), BreachScene.Colors.danger, 20.0)
            shake = max(shake, 6.0)
        }
        JobEvent.VaultOpened -> {
            schedule(0.4) { 
                shine(0.35, gold)
                wave(core, 1.9, speed = 900.0, life = 0.9)
                burst(core, gold, 70, 640.0, 1.5)
                shake = 12.0
                headlineSay("VAULT OPEN", gold, 30.0)
            }
        }
        JobEvent.VaultShut -> {
            shake = max(shake, 8.0)
            ring(core, gold, radius = radius * 1.6, life = 0.5)
            headlineSay("LOCKED AGAIN", Tint(1, 0.8, 0.6), 20.0)

        }
        is JobEvent.Froze -> {
            val cell = event.cell
            ring(center(cell), frost, radius = side * 0.7)
        }
        is JobEvent.Chipped -> {
            val cell = event.cell
            burst(center(cell), frost, 12, 240.0)
        }
        is JobEvent.Melted -> {
            val cell = event.cell
            burst(center(cell), frost, 26, 380.0, 1.2)
            burst(center(cell), ember, 8, 200.0)
            wave(center(cell), 0.5, speed = 460.0, life = 0.4)
        }
        JobEvent.Chill -> {
            if (!state.isBoss || state.holding) { headlineSay("FREEZING", frost, 22.0) }
        }
        JobEvent.Snapped -> {
            shine(0.22, frost)
            wave(boardCenter, 1.1, speed = 900.0, life = 0.7)
            headlineSay("HOLD STILL", BreachScene.Colors.white, 30.0)
        }
        is JobEvent.Thawed -> {
            val held = event.held
            burst(boardCenter, frost, 30, 520.0, 1.1)
            val m = state.rule?.cold?.multiplier
            if (!held || m == null) return
            headlineSay("NOW LET GO ×$m", colors.accent)
            wave(boardCenter, 0.9)
        }
        is JobEvent.Burned -> {
            val heat = event.heat
            schedule(0.45) { 
                burst(core, ember, 10 + heat * 8, 300 + heat.toDouble() * 70, 1.2)
                ring(core, ember, radius = radius * (1 + 0.15 * heat.toDouble()), life = 0.5)
            }
        }
        is JobEvent.Cooled -> {
            ring(core, frost, radius = radius * 1.3, life = 0.6)

        }
        is JobEvent.Stage -> {
            val stage = event.value
            schedule(0.5) { 
                val corp = corp ?: return@schedule
                shine(0.35, BreachScene.Colors.danger)
                shake = 16.0
                aberration = 1.6
                wave(core, 1.8, speed = 900.0, life = 0.9)
                headlineSay(corp.rage(stage), BreachScene.Colors.danger, 24.0)
            }
        }
        JobEvent.EyeOpened, JobEvent.Slithered, JobEvent.Drifted, JobEvent.Won -> {
        }
    }
}

/// The target takes a hit that is not a flying bolt.
private fun BreachScene.nudge(force: Double) { coreHit = max(coreHit, force) }

fun BreachScene.barGone(cell: Int) {
    burst(center(cell), Tint(0.6, 0.5, 0.3), 8, 120.0, 0.8)
    say("GONE", center(cell), Tint(1, 0.62, 0.5), 15.0, 0.7, rise = 24.0)
}

/// The last hit of a job. A boss gets a longer goodbye.
fun BreachScene.finish(target: TakedownJob) {
    breachCore(if (target.isBoss) "${target.name} IS DOWN" else "JOB DONE")
    if (!target.isBoss) return
    flash = 0.8
    shake = 32.0
    hitPause = if (calm) 0.0 else 0.6
    for (tint in listOf(target.corp.tint, colors.secondary, colors.accent)) { burst(core, tint, 60, 820.0, 1.9) }
}

fun BreachScene.taunt(words: String, tint: Tint) { say(words, bossTop, tint, 19.0, 1.9, rise = 10.0) }

// MARK: The target

/// ARGUS, HYDRA, MIDAS and ZERO, as they float above the board and in the menus.
fun BreachScene.drawBoss(who: Corp, p: Vec, r: Double, alpha: Double, damage: Double, hit: Double,
    look: JobLook, tint: Tint = who.tint) {
    when (who) {
        Corp.halcyon -> {
            put(BreachScene.Shape.eye, p, Vec(r * 1.52), mix(tint, BreachScene.Colors.danger, damage * 0.45), alpha = alpha, seed = damage,
                p0 = look.gaze.x, p1 = look.gaze.y, p2 = look.lid, p3 = hit)
        }
        Corp.helix -> {
            put(BreachScene.Shape.heart, p, Vec(r * 1.72), tint, alpha = alpha, p0 = look.bare, p1 = hit, p2 = damage,
                p3 = 2.2 + look.bare * 3)
        }
        Corp.aurum -> {
            put(BreachScene.Shape.door, p, Vec(r * 1.42), tint, alpha = alpha, p0 = look.door, p1 = hit, p2 = damage,
                p3 = look.wheel)
        }
        Corp.kryos -> {
            put(BreachScene.Shape.star, p, Vec(r * 1.62), tint, alpha = alpha, p0 = look.heat, p1 = hit, p2 = damage)
        }
    }
}

fun BreachScene.drawTarget(rule: JobRule, p: Vec, r: Double, alpha: Double) {
    val corp = rule.job.corp
    if (rule.job.isBoss) {
        drawBoss(corp, p, r * 1.02, alpha, 1 - coreShown, coreHit, job)
    } else {
        put(BreachScene.Shape.core, p, Vec(r * 1.4), mix(corp.tint, colors.primary, 0.25), alpha = alpha, seed = 1.0,
            p0 = ((rule.job.id - 1) % 4).toDouble(), p1 = 1 - coreShown, p2 = coreHit)
    }
    if (!rule.shieldOn) return
    for (i in 0..<3) {
        val f = i.toDouble()
        put(BreachScene.Shape.ring, core, Vec(r * (1.24 + 0.09 * f)), Tint(0.75, 0.90, 1),
            alpha = 0.24 + 0.12 * sin(time * 3 + f * 2), p0 = 0.93, p1 = 0.022)
    }
}

// MARK: The floor

/// Everything that lies under the line: lights, moving rows, the order of the keys, frost, cords.
fun BreachScene.drawFloor(state: BreachSnapshot, rule: JobRule, dt: Double) {
    val side = cellSize; val width = layout.board.width.toDouble(); val ice = Corp.halcyon.tint
    for (light in rule.lights?.list.orEmpty()) { if (!light.on) continue
        val p = point(light.x, light.y); val seen = (rule.lights?.seen ?: 0).toDouble()
        put(BreachScene.Shape.light, p, Vec(light.radius.toDouble() * side * 1.12),
            (if (light.chases) mix(ice, BreachScene.Colors.white, 0.35) else Tint(1, 0.95, 0.78)), p0 = seen)
        if (!light.chases) continue
        val d = p - core
        put(BreachScene.Shape.glow, (p + core) / 2.0, Vec(length(d) / 2, side * 0.55), ice, alpha = 0.22 + 0.3 * seen,
            rotation = atan2(d.y, d.x))
    }
    val seen = rule.lights?.seen; if (seen != null) { danger = max(danger, seen.toDouble()) }

    val floor = rule.floor; if (floor != null) {
        val held = state.nodes.filter { it.linked }.map { it.cell / state.columns }.toSet()
        val near = (floor.timer / floor.every).toDouble(); val left = layout.board.minX.toDouble()
        for (row in 0..<state.columns) {
            val y = layout.board.minY.toDouble() + (row.toDouble() + 0.5) * side; val way = floor.way(row).toDouble()
            if (held.contains(row)) {
                put(BreachScene.Shape.glow, Vec(core.x, y), Vec(width / 2, side / 2), colors.primary, alpha = 0.35)
                continue
            }
            for (i in 0..<3) {
                val f = (i.toDouble() / 3 + time * 0.16).rem(1)
                val x = left + (if (way > 0) f else 1 - f) * width; val alpha = sin(f * PI) * (0.35 + 0.9 * near * near)
                for (q in listOf(-1.0, 1.0)) {
                    put(BreachScene.Shape.spark, Vec(x - way * side * 0.07, y + q * side * 0.07), Vec(side * 0.12, 2.6), frost,
                        alpha = alpha, rotation = q * way * -0.8)
                }
            }
        }
    }

    val lock = rule.lock; if (lock != null && lock.isShown && lock.lit > 1) {
        val keys = lock.ids.take(lock.lit).mapNotNull { id -> state.nodes.firstOrNull { it.id == id } }.map { center(it.cell) }
        for ((i, pair) in keys.zipWithNext().withIndex()) { cord(pair.first, pair.second, gold, 0.55, 1.8, 0.2, i) }
    }

    if (job.frost > 0.02) {
        put(BreachScene.Shape.frost, boardCenter, Vec(width / 2), frost, p0 = job.frost, p1 = job.frozen)
    }

    for (snake in rule.snakes) {
        val ids = snake.ids + listOfNotNull(snake.head)
        val parts = ids.mapNotNull { id -> state.nodes.firstOrNull { it.id == id } }
        for (i in parts.indices.drop(1)) {
            cord(spot(parts[i - 1]), spot(parts[i]),
                (if (i == parts.size - 1 && snake.head != null) BreachScene.Colors.danger else colors.worm),
                0.75 * job.visible(parts[i].cell, floor = 0.12), 3.2, 0.25, i)
        }
    }

    if (rule.job.rule == TakedownJob.Rule.infection) {        // spores hang together
        val spores = state.nodes.filter { it.kind == BreachKind.firewall }
        for ((i, a) in spores.withIndex()) {
            for (b in spores.drop(i + 1)) { if (abs(a.cell / state.columns - b.cell / state.columns) + abs(a.cell % state.columns - b.cell % state.columns) != 1) continue
                cord(center(a.cell), center(b.cell), BreachScene.Colors.danger, 0.4, 1.6, 0.5, a.cell)
            }
        }
    }
}

private fun BreachScene.spot(node: BreachNode): Vec = bodies[node.id]?.p ?: center(node.cell)

private fun BreachScene.cord(a: Vec, b: Vec, tint: Tint, alpha: Double, width: Double, arc: Double, seed: Int) {
    putSegment(BreachScene.Shape.wire, a, b, width = 22.0, pad = 3.0, tint, alpha = alpha, seed = seed.toDouble(), p0 = width,
        p1 = arc)
}

/// A line that must have an exact length: gold when it fits, red when it is too long.
fun BreachScene.countTint(count: Int, want: Int): Tint {
    if (count == want) { return mix(colors.accent, BreachScene.Colors.white, 0.5 + 0.5 * sin(time * 22)) }
    return if (count > want) mix(BreachScene.Colors.danger, BreachScene.Colors.white, 0.2) else mix(colors.wire, BreachScene.Colors.white, 0.15)
}

// MARK: Pieces

/// Draws a node the way its rule wants it. False: nothing special, draw it as in a run.
fun BreachScene.drawPiece(node: BreachNode, state: BreachSnapshot, rule: JobRule, dt: Double): Boolean {
    val side = cellSize; val home = center(node.cell); val carrying = state.carriesPacket
    val life: Double = if (node.isEndless) -1.0 else node.lifeFraction.toDouble()
    // A row that slides off one side comes back in on the other.
    val body = bodies[node.id]; if (rule.floor != null && body != null
            && abs(home.x - body.p.x) > layout.board.width.toDouble() / 2) {
        body.p = Vec(if (home.x < body.p.x) layout.board.minX - side / 2 else layout.board.maxX + side / 2, body.p.y)
    }
    fun draw(tint: Tint, life: Double, size: Double, alpha: Double = 1.0, pulls: Boolean = false, extra: Double = 0.0,
        gilds: Boolean = false) {
        drawNode(id = node.id, cell = node.cell, shape = node.kind, tint = tint, life = life,
            linked = node.linked, pulls = pulls, extra = extra, size = size,
            pace = if (node.isFixed) 13.0 else 22.0, alpha = alpha, gilds = gilds, dt = dt)
    }
    when (node.kind) {
        BreachKind.port -> {
            put(BreachScene.Shape.port, home, Vec(side * 0.5), colors.accent, p0 = 1.0, p1 = if (carrying) 1.0 else 0.25)
        }
        BreachKind.packet -> {
            put(BreachScene.Shape.port, home, Vec(side * 0.54), pale, p0 = -1.0, p1 = if (carrying) 0.3 else 0.9)
            draw(BreachScene.Colors.packet, -1.0, size = 0.42)
        }
        BreachKind.key -> {
            val lock = rule.lock; val at = lock?.ids?.indexOf(node.id) ?: -1
            val lit = node.linked || lock != null && at in 0..<lock.lit && lock.isShown
            draw(gold, (if (lit) 1.0 else 0.0), size = if (lit) 0.65 else 0.60)
        }
        BreachKind.bar -> {
            val worth = node.value.toDouble() / JobRule.barTop.toDouble()
            val leaving = if (node.age > JobRule.barStep * JobRule.barTop.toDouble()) 0.55 + 0.45 * sin(time * 24) else 1.0
            draw(mix(mix(gold, Tint(0.75, 0.5, 0.3), 0.6 * (1 - worth)), Tint(1, 1, 0.85), worth * 0.25), 1.0,
                size = 0.36 + 0.30 * worth, alpha = leaving)
        }
        BreachKind.ice -> {
            draw(frost, (if (node.value > 1) 1.0 else 0.0), size = 0.70)
        }
        BreachKind.segment -> {
            val snake = rule.snakes.firstOrNull { it.ids.contains(node.id) }
            val tail = snake?.ids?.firstOrNull { id -> state.nodes.firstOrNull { it.id == id }?.linked == false } == node.id
            val seen = job.visible(node.cell, floor = if (node.linked) 1.0 else 0.05)
            draw((if (node.linked) mix(colors.worm, BreachScene.Colors.white,
                0.4) else (if (tail) mix(colors.worm, Tint(1, 1, 0.7), 0.45) else mix(colors.worm, Tint(0.1, 0.5, 0.3),
                    0.35))), -1.0, size = if (tail) 0.56 else (if (snake?.head != null) 0.52 else 0.46), alpha = seen)
            if (tail) {
                put(BreachScene.Shape.ring, spot(node), Vec(side * 0.6), mix(colors.worm, Tint(1, 1, 0.6), 0.5),
                    alpha = seen * (0.75 + 0.35 * sin(time * 7)), p0 = 0.78 + 0.06 * sin(time * 7), p1 = 0.045)
            }
        }
        else -> {
            val lit = node.kind != BreachKind.firewall && rule.lights?.covers((node.cell % state.columns).toDouble() + 0.5,
                (node.cell / state.columns).toDouble() + 0.5) == true
            draw((if (lit) mix(tint(node.kind), colors.accent, 0.75) else tint(node.kind)), life,
                size = if (node.isFixed) 0.70 else 0.56,
                alpha = job.visible(node.cell, floor = if (node.linked) 1.0 else 0.05),
                pulls = state.holding && job.frozen < 0.5, extra = tell(node, state), gilds = true)
        }
    }
    return true
}

// MARK: Numbers on the board

fun BreachScene.drawMarks(state: BreachSnapshot, rule: JobRule) {
    if (state.phase != BreachPhase.play) return
    val side = cellSize; val radius = layout.coreRadius.toDouble(); val corp = rule.job.corp
    fun mark(text: String, p: Vec, size: Double, glow: Tint, tint: Tint = BreachScene.Colors.white) {
        marks.add(StageMark(text = text, at = p, size = size, tint = tint, glow = glow))
    }
    if (coreAppear > 0.6) {
        if (rule.want > 0) {
            val fits = state.chain.size == rule.want
            mark("${rule.want}", core,
                radius * (1.05 + 0.3 * coreHit.toDouble() + (if (fits) 0.10 * sin(time * 22) else 0.0)),
                (if (fits) colors.accent else corp.tint), (if (fits) Tint(1, 0.9, 0.55) else BreachScene.Colors.white))
        } else if (rule.open > 0) {
            mark((if (corp == Corp.aurum) "" else "×2 ") + "%.1f".format(Locale.US, rule.open), core, 32.0, shade)
        } else if (rule.power > 1) {
            mark("×" + "%.1f".format(Locale.US, rule.power), core, 24 + 4 * rule.heat.toDouble(), shade,
                Tint(1, 0.95, 0.85))
        }
    }
    for (node in state.nodes) {
        val p = center(node.cell)
        when (node.kind) {
            BreachKind.packet -> if (!node.linked) mark("IN", p + Vec(0, side * 0.36), 13.0, colors.primary)
            BreachKind.port -> mark("OUT", p, 17.0, colors.accent)
            BreachKind.bar -> {
                val rich = node.value >= 6
                mark("${node.value}", p, 15 + node.value.toDouble() * 1.6,
                    (if (rich) colors.accent else Tint(0.5, 0.3, 0.1)),
                    (if (rich) BreachScene.Colors.white else Tint(1, 0.93, 0.75)))
            }
            BreachKind.key -> {
                val lock = rule.lock ?: continue
                val i = lock.ids.indexOf(node.id)
                if (i < 0 || !(node.linked || lock.isShown && i < lock.lit)) continue
                mark("${i + 1}", p + Vec(side * 0.30, -side * 0.28), 17.0, gold)
            }
            else -> {}
        }
    }
}

// MARK: Menu screens

/// Bosses and pieces that sit on the campaign's menu screens.
fun BreachScene.drawProps(dt: Double) {
    for (prop in props) {
        if (prop.frame.maxY < -80 || prop.frame.minY > layout.size.height + 80) continue
        val p = Vec(prop.frame.midX, prop.frame.midY)
        val age = min(1.0, (job.appear[prop.id] ?: 0.0) + dt * 4)
        job.appear[prop.id] = age
        val r = min(prop.frame.width, prop.frame.height) / 2 * (0.6 + 0.4 * (1 - (1 - age).pow(3)))
        if (r <= 1) continue
        var alpha = prop.alpha
        propBounds?.let {
            val room = min(p.x - it.start, it.endInclusive - p.x) - prop.frame.width / 2
            alpha *= (1 + room / 14).coerceIn(0.0, 1.0)
        }
        if (alpha <= 0) continue
        when (val kind = prop.kind) {
            is StageProp.Kind.Piece -> put(BreachScene.Shape.node, p, Vec(r), kind.tint, alpha = alpha * age,
                seed = kind.kind.ordinal * 2.0, p0 = kind.kind.look(wear.set), p1 = -1.0, p3 = 1.0)
            is StageProp.Kind.Boss -> drawBossProp(prop, kind, p, r, age)
            else -> drawSample(kind, p, r, alpha * age)
        }
    }
    val ids = props.map { it.id }.toSet()
    job.appear.keys.retainAll(ids)
    job.guards.keys.retainAll(ids)
}

private fun BreachScene.drawBossProp(prop: StageProp, boss: StageProp.Kind.Boss, p: Vec, r: Double, age: Double) {
    val look = JobLook(gaze = Vec(sin(time * 0.7) * 0.5, sin(time * 0.43) * 0.35), wheel = time * 0.25,
        heat = 0.12 + 0.1 * sin(time * 0.8))
    val angles = boss.guards.indices.map { time * 0.35 + it * 2.094 }
    val spots = angles.map { p + Vec(cos(it) * r * 1.75, sin(it) * r * 0.62) }
    fun sentries(front: Boolean) {
        for (i in spots.indices) {
            if (!boss.guards[i] || sin(angles[i]) >= 0 != front) continue
            val q = spots[i]
            cord(if (front) p + (q - p) * 0.45 else p, q, BreachScene.Colors.danger, (if (front) 0.45 else 0.35) * age, 1.1, 0.3, i)
            put(BreachScene.Shape.node, q, Vec(r * if (front) 0.36 else 0.30), BreachScene.Colors.danger, alpha = age,
                seed = i.toDouble(), p0 = BreachKind.firewall.look, p1 = -1.0, p3 = 1.0)
        }
    }
    sentries(front = false)
    drawBoss(boss.corp, p, r, prop.alpha * age, boss.damage, coreHit, look)
    sentries(front = true)
    // A defence that has just gone offline comes apart where it was.
    for ((i, old) in job.guards[prop.id].orEmpty().withIndex()) {
        if (!old.up || boss.guards.getOrElse(i) { true }) continue
        burst(old.at, BreachScene.Colors.danger, 46, 520.0, 1.5)
        burst(old.at, BreachScene.Colors.white, 14, 300.0)
        splinter(BreachKind.armored, old.at, BreachScene.Colors.danger)
        wave(old.at, 1.5, speed = 760.0, life = 0.8)
        shine(0.25, BreachScene.Colors.danger)
        aberration = 1.4
        shake = 9.0
        coreHit = 1.0
    }
    job.guards[prop.id] = spots.zip(boss.guards) { at, up -> Guard(at, up) }
}

/// What appears when its boss reaches the next stage.
fun Corp.rage(stage: Int): String {
    val words = when (this) {
        Corp.halcyon -> listOf("NOW IT IS ANGRY", "IT SEES EVERYTHING")
        Corp.helix -> listOf("IT IS ANGRY", "IT IS ANGRY")
        Corp.aurum -> listOf("A LONGER CODE", "EVERY LAST KEY")
        Corp.kryos -> listOf("IT FIGHTS BACK", "ABSOLUTE ZERO")
    }
    return words[min(max(stage, 1), words.size) - 1]
}

val Corp.taunts: List<String> get() {
    when (this) {
        Corp.halcyon -> return listOf("I SEE YOU", "SUCH SMALL HANDS", "LOOK AT ME")
        Corp.helix -> return listOf("STILL HUNGRY", "CUT. I GROW.", "COME CLOSER")
        Corp.aurum -> return listOf("EVERYTHING HAS A PRICE", "YOU CANNOT AFFORD ME", "COUNT IT AGAIN")
        Corp.kryos -> return listOf("BE STILL", "I HAVE TIME", "COLDER")
    }
}

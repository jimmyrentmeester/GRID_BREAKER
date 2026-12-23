package nl.gridbreaker.ui

import androidx.compose.ui.graphics.Color
import kotlin.math.*
import kotlin.random.Random
import nl.gridbreaker.core.*

/// Turns engine events into light and motion. It decides nothing: every spark, ring,
/// shake and slow-down below starts from a `BreachEvent`, and nothing here is ever
/// read back by the engine.
/// Members are open to the other half of this class, TakedownScene.swift.

class BreachScene {
    /// The equipped Cyberdeck palette as linear shader input. Firewalls stay red in all of them.
    data class Colors(
        var background: Tint,
        var primary: Tint,
        var secondary: Tint,
        var accent: Tint,
        var dim: Tint,
        var wire: Tint,
        /// One colour per kind, always far apart whatever palette is equipped.
        var armored: Tint,
        var cache: Tint,
        var worm: Tint,
    ) {
        fun of(kind: BreachKind): Tint = when (kind) {
            BreachKind.daemon -> primary
            BreachKind.armored -> armored
            BreachKind.cache -> cache
            BreachKind.worm, BreachKind.segment -> worm
            BreachKind.firewall -> danger
            BreachKind.packet -> packet
            BreachKind.port -> accent
            BreachKind.key, BreachKind.bar -> Corp.aurum.tint
            BreachKind.ice -> Corp.kryos.tint
        }

        companion object {
            val danger: Tint = Tint(1.0, 0.12, 0.20)
            val white: Tint = Tint(1, 1, 1)
            val packet: Tint = Tint(0.90, 0.96, 1)
            fun equipped(): Colors = of(NeonTheme.current, TrailSkins.equipped)

            fun of(palette: Palette, line: TrailSkin): Colors {
                val primary = palette.primary.tint; val secondary = palette.secondary.tint; val accent = palette.accent.tint
                val used = mutableListOf(danger, primary)
                // The palette's own colour first; a stand-in when it sits too close to one in use.
                fun pick(wishes: List<Tint>): Tint {
                    fun room(c: Tint) = used.minOf { distance(it / it.peak, c / c.peak) }
                    val choice = wishes.firstOrNull { room(it) > 0.5 } ?: wishes.maxBy(::room)
                    used.add(choice)
                    return choice
                }
                return Colors(background = palette.background.tint, primary = primary, secondary = secondary,
                    accent = accent, dim = palette.gridDim.tint,
                    wire = line.color(palette).tint,
                    armored = pick(listOf(secondary, Tint(1, 0.25, 0.80), Tint(0.62, 0.38, 1),
                        Tint(0.72, 0.84, 1))),
                    cache = pick(listOf(accent, Tint(1, 0.82, 0.25), white, Tint(0.20, 0.95, 1))),
                    worm = pick(listOf(Tint(0.45, 1, 0.30), Tint(0.20, 0.95, 1),
                        Tint(0.62, 0.38, 1))))
            }
        }
    }

    /// Moments inside an animation that need a sound or a tap on the hand.
    sealed interface Cue {
        data class Pop(val index: Int, val count: Int, val cell: Int) : Cue
        data class Finale(val breached: Boolean) : Cue
        data object CoreHit : Cue
        data object CoreBreached : Cue
        data object Overkill : Cue
    }
    var onCue: (Cue) -> Unit = { _ -> }
    var onText: (FloatingText) -> Unit = { _ -> }

    var layout: BreachLayout = BreachLayout()
    var colors: Colors
    /// The equipped line, daemons and core. They change the picture and nothing else.
    var wear: Wear = Wear.equipped()
    val coreLook: CoreLook = CoreLook()
    /// The Loadout screen: softer bangs, because this one never stops.
    var isGentle: Boolean = false
    var calm: Boolean = false
    /// The core of this layer is a Warden.
    var isWarden: Boolean = false
    /// How deep in slow motion this frame is, 0...1. Only colours the picture.
    var slow: Double = 0.0
    /// Menus only: where the core should drift to, and whether it is on show.
    var idle: Idle? = null
    data class Idle(val core: Vec, val showsCore: Boolean)
    var idleScale: Double = 0.0
    /// Where the finger is, in points; nil when nothing touches the board.
    var finger: Vec? = null
    var showsHint: Boolean = false
    /// Examples only: draw the fingertip, as nobody's finger is on the glass.
    var showsFinger: Boolean = false
    /// Frozen time in seconds: the hit-pause that gives a cut or a breach its weight.
    var hitPause: Double = 0.0
    /// Campaign only: whose building this is, and what its rule shows of itself.
    var corp: Corp? = null
    var job: JobLook = JobLook()
    /// Campaign menus: bosses and pieces that sit on top of parts of the screen.
    var props: List<StageProp> = listOf()
    /// Props fade out at the sides of this part of the screen; null for the whole screen.
    var propBounds: ClosedFloatingPointRange<Double>? = null
    /// Numbers and words that lie on the board this frame.
    var marks: MutableList<StageMark> = mutableListOf()
    /// True while damage is still flying toward the core.
    val isSettled: Boolean get() = bolts.isEmpty() && later.isEmpty()

    data class Spark(var p: Vec, var v: Vec, var age: Double = 0.0, var life: Double, var tint: Tint, var size: Double,
        var gravity: Double = 90.0)
    data class Bolt(var from: Vec, var t: Double = 0.0, var tint: Tint, var share: Double, var bend: Double,
        var size: Double)
    data class Pop(var cell: Int, var p: Vec, var kind: BreachKind, var age: Double = 0.0, var delay: Double,
        var tint: Tint)
    data class Ring(var p: Vec, var tint: Tint, var radius: Double, var life: Double, var t: Double = 0.0)
    data class Wave(var p: Vec, var strength: Double, var speed: Double, var life: Double, var age: Double = 0.0)
    /// A splinter of crystal or plating, tumbling. `grow` lets it come at the camera.
    data class Shard(
        var p: Vec,
        var v: Vec,
        var angle: Tint,
        var spin: Tint,
        var size: Double,
        var tint: Tint,
        var life: Double,
        var gravity: Double,
        var grow: Double = 0.0,
        var age: Double = 0.0,
    )
    data class Fuse(var points: List<Vec>, var step: Double, var loop: Boolean, var age: Double = 0.0)
    data class Body(var p: Vec, var appear: Double = 0.0, var kind: BreachKind, var seen: Int = 0)
    data class Later(var delay: Double, var run: () -> Unit)

    /// What is drawn this frame, back to front.
    val picture = StageFrame()
    var sparks: MutableList<Spark> = mutableListOf()
    var bolts: MutableList<Bolt> = mutableListOf()
    var shards: MutableList<Shard> = mutableListOf()
    var pops: MutableList<Pop> = mutableListOf()
    var rings: MutableList<Ring> = mutableListOf()
    var waves: MutableList<Wave> = mutableListOf()
    var fuse: Fuse? = null
    var bodies: MutableMap<Int, Body> = mutableMapOf()
    var later: MutableList<Later> = mutableListOf()
    val pulse = DoubleArray(25)

    var time: Double = 0.0
    private var headlineTime: Double = -1.0
    private var headlineRow: Int = 0
    var frameIndex: Int = 0
    var cameraZ: Double = 0.0
    var warp: Double = 0.0
    var warpDrive: Double = 0.0
    var flash: Double = 0.0
    var flashTint: Tint = Colors.white
    /// The white light where the core just was.
    var glare: Double = 0.0
    var aberration: Double = 0.0
    var shake: Double = 0.0
    var recoil: Double = 0.0
    var recoilSpeed: Double = 0.0
    var fever: Double = 0.0
    var danger: Double = 0.0
    var coreShown: Double = 1.0
    var coreHit: Double = 0.0
    /// How hard the music hits right now, 0...1. The core breathes with it; nothing else depends on it.
    var beat: Double = 0.0
    /// How much larger the core is on the beat. Far less than a hit, so the two never look alike.
    val swell: Double get() = if (calm) 1.0 else 1 + 0.05 * beat
    var coreAppear: Double = 0.0
    var shatterAge: Double = 9.0
    /// The camera leans into the core for the killing blow.
    var zoom: Double = 0.0
    var zoomGoal: Double = 0.0
    /// Fraction of the core one point of damage takes off, for the flying bolts.
    var perDamage: Double = 0.0
    var columns: Int = 4

    constructor(colors: Colors) {  this.colors = colors }

    // MARK: Lifecycle

    fun beginRun() {
        for (list in listOf(sparks, bolts, shards, pops, rings, waves, later)) { list.clear() }
        fuse = null
        shatterAge = 9.0
        zoom = 0.0; zoomGoal = 0.0
        job = JobLook()
        marks.clear()
        flash = 0.0; glare = 0.0; shake = 0.0; recoil = 0.0; recoilSpeed = 0.0; hitPause = 0.0
        beginLayer(coreDelay = 0.12, warp = 0.8)
    }

    /// PROTOCOL goes from one job to the next without a new run.
    fun beginJob(corp: Corp) {
        this.corp = corp
        job = JobLook()
        marks.clear()
    }

    fun beginLayer(coreDelay: Double = 0.22, warp: Double = 0.95) {
        bodies.clear()
        finger = null
        coreShown = 1.0
        coreAppear = -coreDelay * 1.6
        warpDrive = warp
    }

    /// Leftover damage lands on the fresh core the moment it has materialised.
    fun announceOverkill(fraction: Double) {
        schedule(0.75) { 
            coreHit = 1.0
            aberration = 1.0
            onCue(Cue.Overkill)
            say("OVERKILL −${(fraction * 100).rounded().toInt()}%", core + Vec(0, 34 * layout.textScale), colors.accent, 20.0, 1.1, rise = -14.0)
        }
    }

    fun announce(text: String, danger: Boolean) {
        say(text, core, (if (danger) Colors.danger else Colors.white), 38.0, 1.2, rise = 8.0)
    }

    // MARK: Events

    fun handle(events: List<BreachEvent>, state: BreachSnapshot) {
        columns = state.columns
        perDamage = if (state.coreMax > 0) 1 / state.coreMax.toDouble() else 0.0
        for (event in events) { handle(event, state) }
    }

    fun handle(event: BreachEvent, state: BreachSnapshot) {
        when (event) {
            is BreachEvent.Spawned, is BreachEvent.SweepWarning, BreachEvent.FeverEnded, is BreachEvent.Breached,
            BreachEvent.DraftReady,             is BreachEvent.LayerStarted -> {
            }
            is BreachEvent.Faded -> {
                val cell = event.cell
                if (state.rule?.job?.rule == TakedownJob.Rule.interest) { barGone(cell) }
            }
            is BreachEvent.Job -> {
                val inner = event.value
                handle(inner, state)
            }
            is BreachEvent.Linked -> {
                val cell = event.cell
                val kind = event.kind
                val count = event.count
                val p = center(cell)
                pulse[cell] = 1.0
                burst(p, tint(kind), 7, 170.0, 0.7)
                ring(p, tint(kind), radius = cellSize * 0.62 + count.toDouble() * 3)
                if (count >= 3) { aberration = max(aberration, 0.12 * min(6, count).toDouble()) }
                val want = state.rule?.want; if (want != null && want == count) {
                    ring(p, colors.accent, radius = cellSize * 1.1, life = 0.45)
                }
            }
            is BreachEvent.Cracked -> {
                val cell = event.cell
                burst(center(cell), colors.armored, 16, 260.0)
                splinter(armored, center(cell), colors.armored)
                pulse[cell] = 1.4
                shake = max(shake, 3.0)
            }
            is BreachEvent.Ghosted -> {
                val cell = event.cell
                val p = center(cell)
                burst(p, Tint(0.8, 0.9, 1), 26, 320.0)
                wave(p, 0.7)
                say("GHOSTED", p - Vec(0, 20), Tint(0.85, 0.95, 1), 17.0)
            }
            is BreachEvent.Corrupted -> {
                val cell = event.cell
                burst(center(cell), Colors.danger, 9, 150.0, 0.8)
            }
            is BreachEvent.Hopped -> {
                val from = event.from
                val to = event.to
                val a = center(from); val b = center(to)
                for (i in 0..<5) {
                    sparks.add(Spark(p = a + (b - a) * i.toDouble() / 5.0, v = Vec.zero, life = 0.25, tint = colors.worm,
                        size = 0.9))
                }
            }
            is BreachEvent.SweepFired -> {
                shake = max(shake, 5.0)
            }
            is BreachEvent.Cut -> {
                val reason = event.reason
                val cell = event.cell
                val cells = event.cells
                shatter(cells)
                for (c in cells) { burst(center(c), Colors.danger, 10, 260.0) }
                val at = cell?.let(::center) ?: boardCenter
                if (cell != null) {
                    burst(at, Colors.danger, 34, 480.0, 1.3)
                    wave(at, 1.3)
                }
                flash = 0.32
                flashTint = Colors.danger
                aberration = 1.5
                shake = 14.0
                hitPause = 0.09
                say(reason.word, at - Vec(0, 24), Colors.danger, 30.0)
            }
            is BreachEvent.Detonated -> {
                val blast = event.value
                detonate(blast, state)
            }
            BreachEvent.FeverStarted -> {
                flash = 0.5
                flashTint = colors.accent
                wave(boardCenter, 1.6, speed = 900.0, life = 0.9)
                say("FEVER", nextHeadline(), colors.accent, 46.0, 1.3, rise = 14.0)
            }
            BreachEvent.Rebooted -> {
                flash = 0.7
                flashTint = Colors.white
                wave(boardCenter, 2.0, speed = 900.0, life = 1.0)
                say("REBOOTED", nextHeadline(), Colors.white, 34.0, 1.3, rise = 14.0)
            }
            BreachEvent.GameOver -> {
                flash = 0.6
                flashTint = Colors.danger
                shake = 20.0
                aberration = 2.5
            }
        }
    }

    fun detonate(blast: BreachDetonation, state: BreachSnapshot) {
        val breached = state.phase == BreachPhase.breach
        // In the campaign a line may miss the point: then it goes off dull, and nothing flies.
        val hits = blast.good && blast.gain > 0; val inPoints = state.rule?.job?.countsDamage ?: true
        val step: Double = if (blast.count > 7) 0.042 else 0.055
        val cells = blast.cells + blast.arcs
        val share = blast.gain.toDouble() / max(1, cells.size).toDouble()
        val count = blast.count
        for ((i, cell) in cells.withIndex()) {
            val p = center(cell)
            val kind = if (i < blast.kinds.size) blast.kinds[i] else daemon
            val c = if (blast.good) heated(tint(kind)) else mix(tint(kind), Tint(0.35, 0.40, 0.50), 0.6)
            val delay = breath + i.toDouble() * step
            pops.add(Pop(cell = cell, p = p, kind = kind, delay = delay, tint = c))
            schedule(delay) { 
                pulse[cell] = 1.6
                recoilSpeed += 60 + count.toDouble() * 12
                ring(p, c, radius = cellSize * (0.8 + min(0.8, i.toDouble() * 0.1)), life = 0.36)
                burst(p, c, 10 + min(14, count * 2), 260 + count.toDouble() * 26)
                splinter(kind, p, c)
                wave(p, 0.25 + 0.07 * min(8, i).toDouble(), speed = 430.0, life = 0.35)
                shake = max(shake, 1.5 + i.toDouble() * 0.8)
                if (hits) {
                    bolts.add(Bolt(from = p, tint = c, share = share, bend = (p.x - core.x) * 0.9 + between(-45, 45),
                        size = 1 + min(1.2, count.toDouble() * 0.12)))
                }
                onCue(Cue.Pop(i, count, cell))
                if (i != cells.size - 1) return@schedule
                if (breached) {
                    zoomGoal = 0.16
                    onCue(Cue.Finale(true))
                } else if (count >= 7 || blast.circuit) {
                    onCue(Cue.Finale(false))
                }
            }
        }
        for (cell in blast.burned) {
            val p = center(cell)
            pops.add(Pop(cell = cell, p = p, kind = firewall, delay = breath, tint = Colors.danger))
            schedule(breath) { burst(p, Colors.danger, 22, 360.0) }
        }
        fuse = Fuse(points = blast.cells.map(::center), step = step, loop = blast.circuit)

        val end = breath + cells.size.toDouble() * step
        val last = center(blast.cells.lastOrNull() ?: 0)
        val big = blast.good && (count >= 5 || blast.circuit)
        if (blast.clutch && blast.note.isEmpty()) {
            say("CLUTCH ×1.5", nextHeadline(), colors.accent, 30.0, 1.1, rise = 14.0)
        }
        schedule(end * 0.6) { 
            if (inPoints && blast.gain > 0) { say("+${blast.gain}", last - Vec(0, 26),
                (if (big) colors.accent else Tint(0.9, 1, 1)), 18 + min(26.0, count.toDouble() * 3.2).toDouble()) }
            if (blast.note.isNotEmpty()) {
                val over = inPoints && blast.gain > 0
                say(blast.note, (if (over) nextHeadline() else last - Vec(0, 26)),
                    (if (blast.good) colors.accent else Tint(1, 0.62, 0.68)), (if (blast.good) 25.0 else 19.0), 1.0,
                    rise = if (over) 12.0 else 50.0)
            }
            if (big) {
                flash = 0.05 + 0.015 * count.toDouble()
                flashTint = if (blast.circuit) colors.accent else colors.primary
                aberration = max(aberration, 0.8)
                wave(last, 0.6 + 0.08 * count.toDouble(), speed = 760.0, life = 0.7)
            }
            if (blast.clutch || state.job != null) return@schedule
            if (blast.circuit) {
                say("CLOSED CIRCUIT", nextHeadline(), colors.accent, 26.0, 1.1, rise = 12.0)
            } else if (count >= 7) {
                say((if (count >= 10) "GOD CHAIN" else "MEGA CHAIN"), nextHeadline(), colors.primary, 26.0, 1.0, rise = 12.0)
            }
        }
        if (breached) schedule(end + 0.32) { state.job?.let(::finish) ?: breachCore() }
    }

    fun breachCore(words: String = "CORE BREACHED") {
        coreShown = 0.0
        coreAppear = -99.0
        shatterAge = 0.0
        glare = 1.0
        flash = 0.5
        flashTint = Colors.white
        aberration = 3.0
        shake = 24.0
        warpDrive = 1.0
        zoomGoal = 0.26
        schedule(0.22) { zoomGoal = 0.0 }
        shatterCore()
        wave(core, 2.6, speed = 1000.0, life = 1.1)
        // Few enough that they do not melt into one white ball while time stands nearly still.
        for (c in listOf(colors.primary, colors.secondary, colors.accent)) { burst(core, c, 20, 820.0, 1.2) }
        say(words, core, Colors.white, 30.0, 1.4, rise = 10.0)
        onCue(Cue.CoreBreached)
    }

    /// The core comes apart in real pieces, and a few of them fly right past you.
    fun shatterCore() {
        val radius = layout.coreRadius.toDouble()
        for (i in 0..<(if (calm) 10 else 30)) {
            val a = i.toDouble() * 2.4; val out = Vec(cos(a), sin(a)); val close = i % 5 == 0
            val speed = between(220, 640)
            shards.add(Shard(p = core + out * (radius * between(0.1, 0.8)), v = out * speed, angle = tumble(3.0),
                spin = tumble(7.0), size = radius * between(0.10, 0.34),
                tint = listOf(colors.primary, colors.secondary, Colors.white, colors.accent)[i % 4],
                life = between(0.8, 1.5), gravity = 260.0, grow = (if (close && !calm) 3.2 else 0.4)))
        }
    }

    /// Every kind breaks in its own way.
    fun splinter(kind: BreachKind, p: Vec, tint: Tint) {
        fun chip(tint: Tint, size: Double, up: Double, gravity: Double, life: Double) {
            if (shards.size >= 60) return
            shards.add(Shard(p = p, v = Vec(between(-190, 190), between(-1, 0.35) * up), angle = tumble(3.0),
                spin = tumble(9.0), size = cellSize * size * between(0.7, 1.3), tint = tint, life = life,
                gravity = gravity))
        }
        val few = if (calm) 1 else 3
        when (kind) {
            daemon -> {                       // splits into slivers of itself
                for (_n in 0..<few) { chip(tint, 0.15, 240.0, 320.0, 0.6) }
            }
            armored -> {                      // heavy plates that drop
                val steel = mix(tint, Tint(0.75, 0.82, 0.95), 0.7)
                for (_n in 0..<(few + 2)) { chip(steel, 0.24, 330.0, 1100.0, 0.85) }
            }
            cache -> {                        // a fountain of coins
                for (_n in 0..<(if (calm) 5 else 18)) {
                    sparks.add(Spark(p = p, v = Vec(between(-150, 150), between(-620, -260)), life = between(0.6, 1.1),
                        tint = tint, size = 1.7, gravity = 1300.0))
                }
            }
            worm -> {                         // its beads roll apart
                for (i in 0..<(if (calm) 3 else 7)) {
                    val a = i.toDouble() / 7 * 2 * PI
                    sparks.add(Spark(p = p + Vec(cos(a), sin(a)) * cellSize * 0.25, v = Vec(cos(a), sin(a)) * 110.0,
                        life = 0.7, tint = tint, size = 2.6, gravity = 420.0))
                }
            }
            firewall -> {
                for (_n in 0..<few) { chip(Colors.danger, 0.2, 300.0, 500.0, 0.6) }
            }
            packet, segment, key, bar, ice -> {
                for (_n in 0..<(few + 1)) { chip(tint, 0.18, 280.0, 700.0, 0.7) }
            }
            port -> {
            }
        }
    }

    /// Time has slowed down for a kind you never met: point at it and name it.
    fun introduce(node: BreachNode) {
        val p = center(node.cell); val c = tint(node.kind)
        for (i in 0..<3) {
            schedule(i.toDouble() * 0.10) { 
                ring(p, c, radius = cellSize * (0.9 + 0.25 * i.toDouble()), life = 0.45)
            }
        }
        pulse[node.cell] = 1.6
        say(node.kind.title, p - Vec(0, cellSize * 0.72), c, 24.0, 2.0, rise = 6.0)
    }

    /// Rings around the boss: this is about you-know-who.
    fun pointAtCore() {
        for (i in 0..<3) {
            schedule(i.toDouble() * 0.12) { 
                ring(core, corp?.tint ?: Colors.white, radius = layout.coreRadius.toDouble() * (1.5 + 0.35 * i.toDouble()),
                    life = 0.5)
            }
        }
    }

    /// A cut line falls apart where it hung.
    fun shatter(cells: List<Int>) {
        val points = cells.map(::center) + listOfNotNull(finger.takeIf { cells.isNotEmpty() })
        for ((a, b) in points.zipWithNext()) {
            for (_n in 0..<9) {
                val k = between(0, 1)
                sparks.add(Spark(p = a + (b - a) * k, v = Vec(between(-95, 95), between(-210, -60)),
                    life = between(0.5, 0.9), tint = (if (Random.nextBoolean()) Colors.white else Colors.danger), size = 1.5,
                    gravity = 900.0))
            }
        }
    }

    // MARK: Building blocks

    val cellSize: Double get() = layout.cellSize(columns).toDouble()
    val core: Vec get() = layout.core
    val boardCenter: Vec get() = (Vec(x = layout.board.midX, y = layout.board.midY))
    /// The place for a big word. One that follows quickly goes above the last, so both can be read.
    fun nextHeadline(): Vec {
        headlineRow = if (time - headlineTime < 0.9) (headlineRow + 1) % 3 else 0
        headlineTime = time
        return (Vec(x = layout.board.midX, y = layout.headlineY - 38 * layout.textScale * headlineRow.toDouble()))
    }
    fun center(cell: Int): Vec = layout.center(cell, columns)

    fun tint(kind: BreachKind): Tint {
        return colors.of(kind)
    }

    fun schedule(delay: Double, run: () -> Unit) {
        later.add(Later(delay = delay, run = run))
    }

    fun say(text: String, p: Vec, tint: Tint, size: Double, life: Double = 0.9, rise: Double = 60.0) {
        onText(FloatingText(text = text, x = p.x.toDouble(), y = p.y.toDouble(), color = Color(tint), size = size * layout.textScale,
            life = life, rise = rise))
    }

    fun burst(p: Vec, tint: Tint, count: Int, speed: Double, size: Double = 1.0) {
        for (_n in 0..<(if (calm) (count + 2) / 3 else count)) {
            val a = between(0, (2 * PI)); val s = speed * between(0.25, 1.15)
            sparks.add(Spark(p = p, v = Vec(cos(a), sin(a)) * s, life = between(0.28, 0.78),
                tint = (if (Random.nextInt(4) == 0) Colors.white else tint), size = size * between(0.6, 1.4)))
        }
        if (sparks.size > 520) { sparks.subList(0, sparks.size - 520).clear() }
    }

    fun ring(p: Vec, tint: Tint, radius: Double, life: Double = 0.32) {
        rings.add(Ring(p = p, tint = tint, radius = radius, life = life))
        if (rings.size > 24) { rings.removeAt(0) }
    }

    fun wave(p: Vec, strength: Double, speed: Double = 620.0, life: Double = 0.6) {
        waves.add(Wave(p = p, strength = strength, speed = speed, life = life))
        if (waves.size > 4) { waves.removeAt(0) }
    }

    /// In the order of the numbers in quad.frag.
    enum class Shape { socket, node, glow, spark, ring, wire, core, sweep, dial, shard, eye, light, port, heart, door, star, frost, hole }

    fun put(shape: Shape, p: Vec, half: Vec, tint: Tint, alpha: Double = 1.0, rotation: Double = 0.0, seed: Double = 0.0,
        extra: Double = 0.0, p0: Double = 0.0, p1: Double = 0.0, p2: Double = 0.0, p3: Double = 0.0) {
        if (picture.count >= StageFrame.maxQuads) return
        val q = picture.quads; var i = picture.count * 16
        for (v in doubleArrayOf(p.x, p.y, half.x, half.y, rotation, shape.ordinal.toDouble(), seed, extra,
            tint.x, tint.y, tint.z, alpha, p0, p1, p2, p3)) { q[i++] = v.toFloat() }
        picture.count += 1
    }

    fun putSegment(shape: Shape, a: Vec, b: Vec, width: Double, pad: Double, tint: Tint, alpha: Double = 1.0,
        seed: Double = 0.0, p0: Double = 0.0, p1: Double = 0.0, p2: Double = 0.0) {
        val d = b - a; val length = length(d)
        if (!(length > 2 || shape == Shape.spark)) return
        put(shape, (a + b) / 2.0, Vec(length / 2 + pad, width), tint, alpha = alpha, rotation = atan2(d.y, d.x),
            seed = seed, p0 = p0, p1 = p1, p2 = p2)
    }

    /// A piece of your line, in the equipped style.
    fun putLine(a: Vec, b: Vec, tint: Tint, alpha: Double = 1.0, seed: Double, width: Double, arcs: Double) {
        putSegment(Shape.wire, a, b, width = 22.0, pad = 3.0, tint, alpha = alpha, seed = seed, p0 = width, p1 = arcs,
            p2 = wear.line.toDouble())
    }

    // MARK: Frame

    /// Consume hit-pause: returns the slice of `dt` that game time may advance.
    fun warpTime(dt: Double): Double {
        if (hitPause <= 0) return dt
        hitPause -= dt
        return dt * 0.12
    }

    /// What the tunnel, the core and the light need to know, whatever the mode.
    data class Mood(
        var layer: Int = 0,
        var boss: Boolean = false,
        var over: Boolean = false,
        var fever: Boolean = false,
        var ram: Double = 1.0,
        var pull: Double = 0.0,
        var hasBoard: Boolean = true,
        /// Campaign: the colour of the corp, and 0...1 how far its lights are off.
        var house: Tint? = null,
        var gloom: Double = 0.0,
    )

    /// A BREACH run, or without one the idling world behind the menus.
    fun frame(dt: Double, state: BreachSnapshot?): StageFrame {
        if (state == null) {
            moveIdle(dt)
            return frame(dt, Mood(layer = 1, hasBoard = false, house = corp?.tint)) {
                drawIdleCore(it)
                drawProps(dt)
            }
        }
        val mood = Mood(layer = state.layer, boss = state.isBoss, over = state.phase == BreachPhase.over,
            fever = state.fever > 0, ram = if (state.phase == BreachPhase.play) state.ramFraction else 1.0,
            pull = if (state.holding) 0.06 * state.chain.size else 0.0, house = corp?.tint, gloom = job.gloom)
        marks.clear()
        isWarden = state.isBoss
        val rule = state.rule
        if (rule != null) { job.follow(rule, state, this, dt) }
        return frame(dt, mood) { tint ->
            drawCore(state, tint, dt)
            drawBoard(state, dt)
            if (rule != null) { drawMarks(state, rule) }
            if (props.isNotEmpty()) { drawProps(dt) }
        }
    }

    /// Classic: the same stage, fed by the tap engine.
    fun frame(dt: Double, state: SessionSnapshot, progress: Double): StageFrame {
        columns = state.gridSize.columns
        val mood = Mood(layer = 1, over = state.isGameOver, fever = state.feverActive,
            ram = if (state.isGameOver) 1.0 else state.ramFraction)
        return frame(dt, mood) { drawClassic(state, progress, it, dt) }
    }

    private fun frame(dt: Double, mood: Mood, draw: (Tint) -> Unit): StageFrame {
        time += dt
        beat = AudioEngine.beat
        frameIndex += 1
        picture.count = 0
        advance(dt, mood)
        // Work on a copy: running a step may schedule another one.
        for (step in later) { step.delay -= dt }
        val due = later.filter { it.delay <= 0 }
        later.removeAll { it.delay <= 0 }
        due.forEach { it.run() }

        val accent = mix(colors.primary, colors.accent, fever)
        val hue = ((mood.layer - 1) % 3) * 0.28
        val coreTint = mood.house?.let { mix(it, colors.accent, fever) }
            ?: if (mood.boss) Colors.danger else mix(accent, colors.secondary, hue)

        draw(coreTint)
        drawEffects(dt)
        uniforms(mood, accent, coreTint)
        return picture
    }

    fun advance(dt: Double, mood: Mood) {
        fever += (if (mood.fever) 1 - fever else -fever) * min(1.0, dt * 7)
        val low = max(0.0, 1 - mood.ram.toDouble() / 0.3)
        danger += (low - danger) * min(1.0, dt * 4)
        warpDrive = max(0.0, warpDrive - dt * 0.62)
        warp += (warpDrive * (if (calm) 0.3 else 1.0) - warp) * min(1.0, dt * 7)
        cameraZ += dt * (0.35 + fever * 1.6 + warp * 26 + mood.pull)
        // Light fades in real seconds: in slow motion it would sit in front of the very thing to look at.
        val real = dt / (1 - 0.75 * slow)
        flash *= exp(-real * 7)
        glare *= exp(-real * 5)
        aberration *= exp(-dt * 5)
        shake *= exp(-dt * 9)
        coreHit *= exp(-dt * 9)
        for (i in pulse.indices) { pulse[i] *= exp(-dt * 6) }
        recoilSpeed += (-recoil * 900 - recoilSpeed * 26) * dt
        recoil = max(-14.0, min(14.0, recoil + recoilSpeed * dt))
        coreAppear = min(1.0, coreAppear + dt * 1.6)
        shatterAge += dt
        zoom += ((if (calm || isGentle) 0.0 else zoomGoal) - zoom) * min(1.0, dt * 11)
        coreLook.follow(finger?.let { (it - core) / max(200.0, layout.board.width) }, coreHit, time, dt)
    }

    fun drawCore(state: BreachSnapshot, tint: Tint, dt: Double) {
        if (coreAppear <= 0) return
        val radius = layout.coreRadius.toDouble()
        val ease = 1 - (1 - coreAppear).pow(3)
        val real = if (state.phase == BreachPhase.breach) 0.0 else state.coreFraction.toDouble()
        if (isSettled && state.phase == BreachPhase.play) { coreShown += (real - coreShown) * min(1.0, dt * 10) }
        coreShown = max(real, coreShown)
        val jitter = Vec(between(-3.5, 3.5), between(-3.5, 3.5)) * coreHit
        val size = radius * ease * (1 + coreHit * 0.07) * swell
        val rule = state.rule; if (rule != null && state.job != null) {
            drawTarget(rule, core + jitter, size, ease)
        } else {
            drawSkin(core + jitter, size, tint, alpha = ease, shape = ((state.layer - 1) % 4).toDouble(),
                isWarden = state.isBoss, damage = 1 - coreShown, hit = coreHit)
        }
        val pending = min(coreShown, state.pendingDamage.toDouble() * perDamage)
        put(Shape.dial, core, Vec(radius * 1.5 + 8), tint, p0 = coreShown, p1 = pending)
    }

    /// Menu screens move the camera: the core glides to its new place, or out of the way.
    fun moveIdle(dt: Double) {
        val idle = idle ?: return
        val k = 1 - exp(-dt * 6)
        layout.core = layout.core + (idle.core - layout.core) * k
        idleScale += ((if (idle.showsCore) 1.0 else 0.0) - idleScale) * k
    }

    /// A short burst of speed between menu screens.
    fun surge(strength: Double) { warpDrive = max(warpDrive, strength) }

    /// The menu: a core that slowly changes shape, with nothing at stake.
    fun drawIdleCore(tint: Tint) {
        if (idleScale <= 0.02) return
        val radius = min(layout.coreRadius.toDouble(), 170.0) * idleScale
        val cycle = time.rem(6)
        drawSkin(core, radius * swell, tint, alpha = idleScale, shape = floor(time / 6).rem(4),
            damage = 0.35 + 0.2 * sin(time * 0.7), hit = if (wear.core == CoreSkin.Look.Data) exp(-cycle * 4) * 0.7 else 0.0)
    }

    /// The equipped core. `r` already swells on the beat. A Warden never dresses up: you should know it at a glance.
    fun drawSkin(p: Vec, r: Double, tint: Tint, alpha: Double, shape: Double, isWarden: Boolean = false, damage: Double,
        hit: Double, wearing: CoreSkin.Look? = null) {
        when (val skin = if (isWarden) CoreSkin.Look.Data else wearing ?: wear.core) {
            CoreSkin.Look.Data -> put(Shape.core, p, Vec(r * 1.4), tint, alpha = alpha, seed = 1.0,
                p0 = if (isWarden) 0.0 else shape, p1 = damage, p2 = hit, p3 = if (isWarden) 1.0 else 0.0)
            is CoreSkin.Look.Boss -> {
                val look = JobLook(gaze = coreLook.gaze, lid = coreLook.lid, bare = 0.45 + damage * 0.55,
                    door = max(0.0, damage - 0.25) * 1.1, wheel = time * 0.25 + damage * 5, heat = 0.1 + damage * 0.85)
                // Mostly your own colour, so the board stays one picture.
                drawBoss(skin.corp, p, r, alpha, damage, hit, look, mix(tint, skin.corp.tint, 0.35))
            }
            CoreSkin.Look.Singularity -> put(Shape.hole, p, Vec(r * 2), tint, alpha = alpha, p0 = damage, p1 = hit)
        }
    }

    fun drawBoard(state: BreachSnapshot, dt: Double) {
        val side = cellSize
        for (cell in 0..<(state.columns * state.columns)) {
            val node = state.nodeAt(cell)
            val base = node?.let { if (it.kind == BreachKind.firewall) Colors.danger else heated(tint(it.kind)) }
                ?: mix(colors.dim, colors.accent, fever * 0.6)
            put(Shape.socket, center(cell), Vec(side / 2 - 2), base, alpha = job.visible(cell, floor = 0.10),
                p0 = if (node == null) 0.0 else 1.0, p1 = if (node?.linked == true) 1.0 else 0.0, p2 = pulse[cell],
                p3 = if (node?.kind == BreachKind.firewall) 1.0 else 0.0)
        }
        for (sweep in state.sweeps) {
            val lane = (sweep.index.toDouble() + 0.5) * side
            val origin = Vec(layout.board.x, layout.board.y); val mid = layout.board.width.toDouble() / 2
            val p = if (sweep.axis == BreachSweep.Axis.row) origin + Vec(mid, lane) else origin + Vec(lane, mid)
            val progress = min(1.0, sweep.time / state.sweepWarn)
            val after = max(0.0, 1 - ((sweep.time - state.sweepWarn) / state.sweepLive).toDouble())
            put(Shape.sweep, p, Vec(mid, side / 2), Colors.danger, rotation = if (sweep.axis == BreachSweep.Axis.row) 0.0 else PI / 2,
                p0 = progress, p1 = if (sweep.fired) 1.0 else 0.0, p2 = after)
        }
        val rule = state.rule; if (rule != null) { drawFloor(state, rule, dt) }
        if (!state.chain.isEmpty()) { drawLine(state, side) }
        for (node in state.nodes) {
            val rule = state.rule; if (rule != null && drawPiece(node, state, rule, dt)) { continue }
            drawNode(id = node.id, cell = node.cell, shape = node.kind, tint = tint(node.kind),
                life = node.lifeFraction.toDouble(), linked = node.linked, pulls = state.holding,
                extra = tell(node, state), dt = dt)
        }
        bodies.values.removeAll { it.seen != frameIndex }
        if (showsHint && state.phase == BreachPhase.play && !state.holding) { drawHint(state) }
    }

    /// Fever gilds everything, but never so far that the kinds look alike.
    fun heated(tint: Tint): Tint = mix(tint, colors.accent, fever * 0.6)

    /// What a node gives away about its next move: an armored one opens a clamp for
    /// every link you hold, a worm coils up right before it hops.
    fun tell(node: BreachNode, state: BreachSnapshot): Double {
        when (node.kind) {
            armored -> return if (node.shell) min(1.0, state.chain.size.toDouble() / 2) else 1.0
            worm -> return if (node.linked) 0.0 else max(0.0, 1 - node.hop.toDouble() / 0.25)
            else -> return 0.0
        }
    }

    fun drawLine(state: BreachSnapshot, side: Double) {
        val finger = finger
        val points = state.chain.mapTo(mutableListOf(), ::center)
        val heat = min(1.0, points.size.toDouble() / 8)
        // Gold strobe: this very instant is the clutch.
        val want = state.rule?.want ?: 0
        val wire = if (want > 0) countTint(points.size,
            want) else (if (state.isSlowed) Corp.halcyon.tint else (if (state.clutchOpen) mix(colors.accent,
            Colors.white, 0.5 + 0.5 * sin(time * 60)) else mix(mix(colors.wire, Colors.white, 0.15),
                colors.accent, max(heat * 0.8, fever))))
        if (finger != null && state.holding) { points.add(finger) }
        for (i in points.indices.drop(1)) {
            val loose = finger != null && state.holding && i == points.size - 1
            putLine(points[i - 1], points[i], wire, alpha = if (loose) 0.6 else 1.0, seed = i.toDouble(),
                width = 1.6 + heat * 1.6, arcs = 0.6 + heat)
        }
        if (finger != null) {
            put(Shape.glow, finger, Vec(70 + heat * 50), wire, alpha = 0.45 + heat * 0.35)
            if (showsFinger) {
                put(Shape.glow, finger, Vec(26.0), Colors.white, alpha = 0.9)
                put(Shape.ring, finger, Vec(17.0), Colors.white, alpha = 1.0, p0 = 0.80, p1 = 0.12)
            }
        }
        if (state.chain.size >= state.circuitMin && state.rule?.job?.rule != TakedownJob.Rule.courier) {
            put(Shape.ring, points[0], Vec(side * 0.62), colors.accent, alpha = 0.6 + 0.4 * sin(time * 12),
                p0 = 0.80 + 0.08 * sin(time * 8), p1 = 0.05)
        }
    }

    /// `size` is half a node in cells, `pace` how fast it moves to another one.
    fun drawNode(id: Int, cell: Int, shape: BreachKind, tint: Tint, life: Double, linked: Boolean, pulls: Boolean,
        extra: Double, size: Double = 0.56, pace: Double = 22.0, alpha: Double = 1.0, gilds: Boolean = true,
        set: Int? = null, dt: Double) {
        val home = center(cell); val side = cellSize
        var body = bodies[id] ?: Body(p = home, kind = shape)
        if (body.kind != shape) {
            body.kind = shape
            body.appear = 0.4
        }
        // Daemons lean toward the finger, so the line feels magnetic.
        var target = home; var near = 0.0
        val finger = finger
        if (finger != null && pulls && shape != firewall) {
            val d = finger - home; val reach = side * 1.75; val distance = length(d)
            if (distance < reach) {
                near = (1 - distance / reach).pow(2)
                if (!calm) { target += d * near * (if (linked) 0.10 else 0.24) }
            }
        }
        body.appear = min(1.0, body.appear + dt * 5.5)
        body.p += (target - body.p) * (1 - exp(-dt * pace))
        body.seen = frameIndex
        bodies[id] = body

        val t = body.appear - 1
        val scale = if (body.appear < 1) 1.0 + 2.2 * t * t * t + 1.2 * t * t else 1.0
        val base = if (shape == firewall) Colors.danger else (if (gilds) heated(tint) else tint)
        put(Shape.node, body.p, Vec(side * (size + 0.07 * near)), mix(base, Colors.white, near * 0.25), alpha = alpha,
            seed = abs(id % 512).toDouble() * 1.7, extra = extra, p0 = shape.look(set ?: wear.set), p1 = life,
            p2 = if (linked) 1.0 else 0.0, p3 = max(0.01, scale))
    }

    // MARK: Classic modes

    fun drawClassic(state: SessionSnapshot, progress: Double, tint: Tint, dt: Double) {
        if (coreAppear > 0) {
            val radius = layout.coreRadius.toDouble(); val ease = 1 - (1 - coreAppear).pow(3)
            coreShown += (1 - progress.toDouble() - coreShown) * min(1.0, dt * 8)
            val jitter = Vec(between(-3.5, 3.5), between(-3.5, 3.5)) * coreHit
            drawSkin(core + jitter, radius * ease * (1 + coreHit * 0.07) * swell, tint, alpha = ease, shape = 1.0,
                damage = 1 - coreShown, hit = coreHit)
            put(Shape.dial, core, Vec(radius * 1.5 + 8), tint, p0 = 1 - coreShown, p1 = 0.0)
        }
        val half = cellSize / 2 - 2
        for (cell in 0..<state.gridSize.cellCount) {
            val node = state.nodes.firstOrNull { it.cellIndex == cell }
            val base = node?.let { if (it.type == NodeType.firewallBomb) Colors.danger else heated(look(it).tint) }
                ?: (if (state.dmzZone.contains(cell)) Colors.danger else mix(colors.dim, colors.accent,
                fever * 0.6))
            put(Shape.socket, center(cell), Vec(half), base, p0 = if (node == null) 0.0 else 1.0,
                p1 = if (state.dmzZone.contains(cell)) 0.7 else 0.0, p2 = pulse[cell],
                p3 = if (node?.type == NodeType.firewallBomb) 1.0 else 0.0)
        }
        for (node in state.nodes) {
            val (shape, tint, extra) = look(node)
            val life = if (node.isPersistent) 1.0 else max(0.0,
                min(1.0, (node.expiresAt - state.elapsed) / node.lifespan)).toDouble()
            drawNode(id = node.id, cell = node.cellIndex, shape = shape, tint = tint, life = life,
                linked = false, pulls = false, extra = extra, set = if (node.hasOwnSign) 0 else null, dt = dt)
        }
        bodies.values.removeAll { it.seen != frameIndex }
    }

    data class Look(val shape: BreachKind, val tint: Tint, val extra: Double = 0.0)

    fun look(node: GridNode): Look = when (node.type) {
        NodeType.standardDaemon -> Look(BreachKind.daemon, colors.primary)
        NodeType.armoredDaemon -> Look(BreachKind.armored, colors.armored, if (node.isBreached) 0.5 else 0.0)   // one clamp per tap
        NodeType.dataCache -> Look(BreachKind.cache, colors.cache)
        NodeType.wormDaemon -> Look(BreachKind.worm, colors.worm)
        NodeType.firewallBomb -> Look(BreachKind.firewall, Colors.danger)
        NodeType.powerUp -> Look(BreachKind.cache, Colors.white)
        NodeType.intrusion -> Look(BreachKind.armored, Colors.danger, 1.0)
    }

    /// A tapped daemon goes up in one blast; the longer the clean streak, the harder.
    fun strike(cell: Int, type: NodeType, streak: Double, points: Int) {
        val p = center(cell); val heat = streak.toDouble()
        val kind = when (type) {
            NodeType.dataCache -> BreachKind.cache
            NodeType.wormDaemon -> BreachKind.worm
            NodeType.armoredDaemon -> BreachKind.armored
            else -> BreachKind.daemon
        }
        val c = mix(tint(kind), colors.accent, max(heat, fever))
        pops.add(Pop(cell = cell, p = p, kind = kind, delay = 0.02, tint = c))
        splinter(kind, p, c)
        pulse[cell] = 1.6
        ring(p, c, radius = cellSize * (0.75 + 0.35 * heat), life = 0.36)
        burst(p, c, 14 + (heat * 16).toInt(), 300 + 180 * heat)
        wave(p, 0.25 + 0.3 * heat, speed = 430.0, life = 0.35)
        shake = max(shake, 1.5 + 3 * heat)
        recoilSpeed += 60 + 90 * heat
        bolts.add(Bolt(from = p, tint = c, share = 0.0, bend = (p.x - core.x) * 0.9 + between(-45, 45),
            size = 1.1 + heat * 0.8))
        say("+$points", p - Vec(0, cellSize * 0.3), c, 22 + streak.toDouble() * 12, 0.7, rise = 40.0)
    }

    fun crack(cell: Int, tint: Tint? = null) {
        burst(center(cell), tint ?: colors.armored, 16, 260.0)
        pulse[cell] = 1.0
        shake = max(shake, 3.0)
    }

    /// A mistap or a daemon that got away.
    fun miss(cell: Int) {
        burst(center(cell), Colors.danger, 10, 200.0)
        ring(center(cell), Colors.danger, radius = cellSize * 0.6)
        aberration = max(aberration, 0.5)
        shake = max(shake, 4.0)
    }

    /// The shield took the hit.
    fun ward(cell: Int) {
        val p = center(cell)
        burst(p, colors.accent, 22, 300.0)
        ring(p, colors.accent, radius = cellSize * 1.1, life = 0.45)
        say("SHIELDED", p - Vec(0, 20), colors.accent, 17.0)
    }

    fun explode(cell: Int) {
        val p = center(cell)
        burst(p, Colors.danger, 60, 620.0, 1.5)
        wave(p, 2.0, speed = 900.0, life = 0.9)
        flash = 0.5
        flashTint = Colors.danger
        aberration = 2.0
        shake = 20.0
    }

    /// A good thing for the whole board: fever, a power-up, a cleared objective.
    fun rally(text: String, size: Double = 24.0, strength: Double = 1.2, life: Double = 1.3) {
        flash = max(flash, 0.12 * strength)
        flashTint = colors.accent
        wave(boardCenter, strength, speed = 900.0, life = 0.9)
        say(text, core, colors.accent, size, life, rise = 12.0)
    }

    fun note(text: String, danger: Boolean = false) {
        say(text, core, (if (danger) Colors.danger else Colors.white), 17.0, 1.5, rise = 8.0)
    }

    fun win() { breachCore() }

    // MARK: First run

    /// A ghost finger draws the verb on real daemons, on a path that misses every firewall.
    fun drawHint(state: BreachSnapshot) {
        val path = hintPath(state) ?: return
        val cycle = (time * 0.55).rem(1.35)
        val along = min(1.999, cycle * 2); val leg = along.toInt(); val f = along - leg.toDouble()
        val fade: Double = if (cycle > 1) max(0.0, 1 - (cycle - 1) * 4) else 0.85
        val tip = path[leg] + (path[leg + 1] - path[leg]) * f
        for (i in 0..leg) {
            val a = path[i]; val b = if (i == leg) tip else path[i + 1]
            val dots = (length(b - a) / 11).toInt()
            for (k in 0..<max(1, dots)) {
                put(Shape.glow, a + (b - a) * k.toDouble() / max(1, dots).toDouble(), Vec(4.0), Colors.white, alpha = fade * 1.6)
            }
        }
        put(Shape.glow, tip, Vec(30.0), Colors.white, alpha = fade * 0.5)
        put(Shape.ring, tip, Vec(20.0), Colors.white, alpha = fade, p0 = 0.80, p1 = 0.09)
    }

    fun hintPath(state: BreachSnapshot): List<Vec>? {
        val walls = state.nodes.filter { it.kind == BreachKind.firewall }.map { center(it.cell) }
        val goals = state.nodes.filter { it.kind != BreachKind.firewall && !it.shell }.map { center(it.cell) }
        val radius = cellSize * 0.45
        fun clear(a: Vec, b: Vec): Boolean {
            val d = b - a
            return walls.all { w ->
                val t = max(0.0, min(1.0, dot(w - a, d) / max(1.0, dot(d, d))))
                length(a + d * t - w) > radius
            }
        }
        for (i in goals.indices) {
            for (j in goals.indices) { if (!(j != i && clear(goals[i], goals[j]))) continue
                for (k in goals.indices) { if (!(k != i && k != j && clear(goals[j], goals[k]))) continue
                    return listOf(goals[i], goals[j], goals[k])
                }
            }
        }
        return null
    }

    // MARK: Effects

    fun drawEffects(dt: Double) {
        if (shatterAge < 1.2) {
            val k = shatterAge / 1.2; val r = layout.coreRadius.toDouble()
            put(Shape.ring, core, Vec(r * 5), colors.primary, alpha = (1 - k) * 1.6, p0 = k, p1 = 0.05)
            put(Shape.glow, core, Vec(r * 6 * (0.4 + k)), Colors.white, alpha = glare * 1.3)
        }
        drawFuse(dt)

        for (i in rings.indices) { rings[i].t += dt / rings[i].life }
        rings.removeAll { it.t >= 1 }
        for (r in rings) {
            val k = 1 - (1 - r.t).pow(3); val left = 1 - r.t
            put(Shape.ring, r.p, Vec(r.radius * (0.35 + 0.65 * k) * 1.1), r.tint, alpha = left * left * 1.3, p0 = 0.9,
                p1 = 0.03 + 0.05 * left)
        }

        val side = cellSize
        for (i in pops.indices) { pops[i].age += dt }
        pops.removeAll { it.age > it.delay + 0.10 }
        for (pop in pops) {
            val k = max(0.0, (pop.age - pop.delay) / 0.10); val tension = min(1.0, pop.age / breath)
            if (k > 0) {
                put(Shape.glow, pop.p, Vec(side * (0.5 + k * 0.5)), Colors.white, alpha = 1.8 * (1 - k))
            }
            if (k < 0.6) {
                put(Shape.node, pop.p, Vec(side * 0.56), mix(pop.tint, Colors.white, 0.35 * tension),
                    seed = pop.cell.toDouble() * 2.3, extra = if (pop.kind == worm) 0.0 else 1.0, p0 = pop.kind.look(wear.set),
                    p1 = 1.0, p2 = 1.0, p3 = 1 - 0.22 * tension + k)
            }
        }

        drawBolts(dt)

        for (i in sparks.indices) {
            val drag = exp(-dt * 3.4)
            sparks[i].age += dt
            sparks[i].v *= drag
            sparks[i].v += Vec(0.0, dt * sparks[i].gravity)
            sparks[i].p += sparks[i].v * dt
        }
        sparks.removeAll { it.age >= it.life }
        for (s in sparks) {
            put(Shape.spark, s.p, Vec((5 + length(s.v) * 0.045) * s.size, 3.4 * s.size), s.tint,
                alpha = (1 - s.age / s.life) * 1.8, rotation = atan2(s.v.y, s.v.x))
        }

        for (i in shards.indices) {
            shards[i].age += dt
            shards[i].v *= exp(-dt * 0.9)
            shards[i].v += Vec(0.0, dt * shards[i].gravity)
            shards[i].p += shards[i].v * dt
            shards[i].angle += shards[i].spin * dt
        }
        shards.removeAll { it.age >= it.life }
        for (s in shards) {
            val k = s.age / s.life; val size = s.size * (1 + s.grow * k * k)
            put(Shape.shard, s.p, Vec(size * 0.62, size), s.tint, alpha = min(1.0, (1 - k) * 2.5), rotation = s.angle.z,
                p0 = s.angle.x, p1 = s.angle.y, p2 = 0.0)
        }

        for (i in waves.indices) { waves[i].age += dt }
        waves.removeAll { it.age > it.life }
        for (w in waves) {
            val k = 1 - w.age / w.life; val r = w.age * w.speed
            if (r <= 4) continue
            put(Shape.ring, w.p, Vec(r * 1.05), (if (w.strength > 1) Colors.white else colors.primary),
                alpha = k * k * 0.5 * min(1.0, w.strength), p0 = 0.95, p1 = min(0.4, 7 / r))
        }
    }

    /// The line burns up link by link, in the order it was drawn.
    fun drawFuse(dt: Double) {
        val fuse = fuse ?: return
        fuse.age += dt
        val points = fuse.points; val k = min(1.0, fuse.age / breath)
        var alive = false
        for (i in 1..<max(1,
            points.size + (if (fuse.loop) 1 else 0))) { if (fuse.age > breath + i.toDouble() * fuse.step) continue
            alive = true
            putLine(points[i - 1], points[i % points.size], mix(colors.accent, Colors.white, k), alpha = 1 + k * 0.6,
                seed = i.toDouble(), width = 2 + k * 3, arcs = 1.8 * (1 - k))
        }
        this.fuse = if (alive) fuse else null
    }

    fun drawBolts(dt: Double) {
        for (i in bolts.indices) { bolts[i].t += dt / 0.30 }
        val radius = layout.coreRadius.toDouble()
        // Nothing hits a black hole: it swallows, in a spiral.
        val falls = wear.core == CoreSkin.Look.Singularity && corp == null && !isWarden
        for (bolt in bolts) { if (!(bolt.t >= 1 && coreAppear > 0)) continue
            coreHit = min(1.0, coreHit + 0.3)
            coreShown = max(0.0, coreShown - bolt.share * perDamage)
            if (!falls) { burst(core + Vec(between(-0.5, 0.5), between(-0.5, 0.5)) * radius, bolt.tint, 5, 300.0, 0.9) }
            onCue(Cue.CoreHit)
        }
        bolts.removeAll { it.t >= 1 }
        for (bolt in bolts) {
            fun position(t: Double): Vec {
                val u = t * t * (1.6 - 0.6 * t)
                if (falls) {
                    val d = bolt.from - core; val a = atan2(d.y, d.x) + u * u * 4
                    return core + Vec(cos(a), sin(a)) * (length(d) * (1 - u))
                }
                val p = bolt.from + (core - bolt.from) * u
                return Vec(p.x + bolt.bend * sin(u * PI) * 0.6, p.y)
            }
            for (j in 0..<5) {
                val t0 = max(0.0, bolt.t - j.toDouble() * 0.055)
                putSegment(Shape.spark, position(max(0.0, t0 - 0.06)), position(t0),
                    width = 5 * bolt.size * (1 - j.toDouble() * 0.15), pad = 8.0, bolt.tint,
                    alpha = 2.4 - j.toDouble() * 0.4)
            }
            put(Shape.glow, position(bolt.t), Vec(30 * bolt.size), bolt.tint, alpha = 1.2)
        }
    }

    fun uniforms(mood: Mood, accent: Tint, coreTint: Tint) {
        val still: Double = if (calm) 0.0 else if (isGentle) 0.25 else 1.0
        val shakeX = between(-0.5, 0.5) * shake * still
        val shakeY = (between(-0.5, 0.5) * shake + recoil) * still
        val u = picture
        u.set(0, layout.size.width, layout.size.height, time, slow)
        u.set(1, accent)
        u.set(2, colors.secondary)
        u.set(3, colors.accent)
        u.set(4, colors.background)
        val lights = 1 - 0.72 * mood.gloom
        // The light behind the core swells with it.
        (coreTint * lights).let { u.set(5, it.x, it.y, it.z, 1 + (if (calm) 0.3 else 0.8) * beat) }
        val wall = 0.25 + 0.25 * (mood.layer % 3)
        u.set(6, mood.house?.let { mix(it, colors.secondary, 0.45) * lights }
            ?: mix(if (mood.boss) Colors.danger else colors.dim, colors.secondary, wall))
        u.set(7, core.x + shakeX * 0.4, core.y + shakeY * 0.4, layout.coreRadius * 1.5, zoom)
        val half = layout.board.width / 2
        u.set(8, boardCenter.x, if (mood.hasBoard) boardCenter.y else layout.size.height * 3, half, half)
        u.set(9, time, cameraZ, warp, fever)
        u.set(10, danger * (0.75 + 0.25 * sin(time * 7)), mood.layer.toDouble(), shakeX, shakeY)
        for (i in 0..<4) {
            val w = waves.getOrNull(i)
            if (w == null) { u.set(11 + i, 0.0, 0.0, 0.0, 0.0); continue }
            u.set(11 + i, w.p.x, w.p.y, w.age * w.speed, w.strength * (1 - w.age / w.life) * if (calm) 0.2 else 1.0)
        }
        u.set(15, aberration * if (calm) 0.2 else 1.0, flash * if (calm) 0.3 else if (isGentle) 0.4 else 1.0, time, if (mood.over) 0.55 else 0.0)
        u.set(16, flashTint)
    }

    companion object {
        /// The breath before the bang: the line tightens, then it goes.
        val breath: Double = 0.075
        fun tumble(reach: Double): Tint {
            return Tint(between(-reach, reach), between(-reach, reach), between(-reach, reach))
        }
    }
}

/// A word that pops up over the stage. The screen animates it once and drops it.
data class FloatingText(
    val text: String,
    val x: Double,
    val y: Double,
    val color: Color,
    val size: Double,
    val life: Double,
    val rise: Double,
    val id: Long = count++,
) {
    /// How large it is when it lands. A sentence does not need the punch of a number.
    val landing: Double get() = if (text.length > 6) 1.2 else 1.55

    companion object { private var count = 0L }
}

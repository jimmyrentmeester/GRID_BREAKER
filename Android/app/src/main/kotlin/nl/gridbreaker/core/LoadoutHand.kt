package nl.gridbreaker.core

import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// The Loadout screen shows what you wear on a real board. Nobody has to play it: a hand
// draws lines until yours takes over. Same engine, softer numbers, nothing at stake.

/// A small, endless board with every kind on it: no clock, no traces, a core that breaks now and then.
fun fittingRoom(seed: ULong): BreachEngine {
    val config = BreachConfig()
    config.drain = 0.0
    config.holdDrain = 0.0
    config.cutCost = 0.0
    config.sweepFrom = 99
    config.firewallChance = 0.08
    config.coreBase = 420.0
    config.heatPerLink = 0.02
    val engine = BreachEngine(seed = seed, config = config)
    engine.layer = 2            // worms join on layer 3
    engine.enterLayer()
    repeat(5) { engine.spawn() }
    return engine
}

/// Draws one line after another, at an easy pace and around the firewalls.
class LoadoutHand(seed: ULong) {
    /// Where the fingertip is, in grid units; null while it is off the glass.
    var finger: Touch? = null
        private set
    private var target: Touch? = null
    private var wait = 0.3
    private var goal = 4
    private var held = 0.0
    private val rng = SeededRNG(seed = seed)

    /// Someone touched the board: keep off it for a while.
    fun rest(seconds: Double) {
        finger = null
        target = null
        wait = seconds
    }

    fun advance(dt: Double, engine: BreachEngine): List<BreachEvent> {
        if (engine.phase != BreachPhase.play) {
            rest(0.3)
            return listOf()
        }
        if (wait > 0) {
            wait -= dt
            return listOf()
        }
        fun middle(node: BreachNode) = Touch(node.cell % engine.columns + 0.5, node.cell / engine.columns + 0.5)
        val walls = engine.nodes.filter { it.kind == BreachKind.firewall }.map(::middle)
        fun isFree(a: Touch, b: Touch): Boolean {
            val dx = b.x - a.x; val dy = b.y - a.y; val length = max(1e-9, dx * dx + dy * dy)
            return walls.all { w ->
                val t = max(0.0, min(1.0, ((w.x - a.x) * dx + (w.y - a.y) * dy) / length))
                val x = a.x + dx * t - w.x; val y = a.y + dy * t - w.y
                sqrt(x * x + y * y) > 0.42
            }
        }

        val at = finger
        if (at == null) {
            val open = engine.nodes.filter { it.kind != BreachKind.firewall && !it.shell }.map(::middle)
            if (open.size < 2) return listOf()
            val start = open[rng.index(open.size)]
            finger = start
            target = null
            goal = 4 + rng.index(4)
            held = 0.0
            wait = 0.12
            return engine.press(start.x, start.y)
        }
        held += dt
        if (!engine.holding) {     // cut
            rest(0.35)
            return listOf()
        }
        if (target?.let { !isFree(at, it) } == true) { target = null }
        val next = target
        if (next == null) {
            fun far(p: Touch) = (p.x - at.x) * (p.x - at.x) + (p.y - at.y) * (p.y - at.y)
            // Not the one it is on: an armored daemon is still open there, and only links when the line comes back.
            val open = engine.nodes.filter { !it.linked && it.kind != BreachKind.firewall }.map(::middle)
                .filter { far(it) > 0.25 && isFree(at, it) }
            if (engine.chain.size >= goal || held > 5 || (open.isEmpty() && engine.chain.size > 2)) {
                val events = engine.release()
                rest(0.75)
                return events
            }
            target = open.minByOrNull(::far)
            return listOf()
        }
        val dx = next.x - at.x; val dy = next.y - at.y
        val distance = sqrt(dx * dx + dy * dy); val step = 4.2 * dt
        var tip: Touch = next
        if (distance <= step) {
            target = null
            wait = 0.07
        } else {
            tip = Touch(at.x + dx / distance * step, at.y + dy / distance * step)
        }
        finger = tip
        return engine.move(tip.x, tip.y)
    }
}

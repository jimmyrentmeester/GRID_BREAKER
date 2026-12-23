package nl.gridbreaker.core

import kotlin.math.*

/// The hands-on tutorial: seven short boards, each asking for one real move. The lessons
/// run on the real engine with its clocks switched off, so nothing here can drift from
/// how the game actually behaves.
data class BreachLesson(
    val title: String,
    val prompt: String,
    /// Shown when an attempt misses the goal.
    val retry: String,
    val goal: Goal,
    val nodes: List<Pair<Int, BreachKind>>,
    var sweepRow: Int? = null,
    var ram: Double = 20.0,
    /// Damage the core still takes; nil leaves it practically endless.
    var coreLeft: Int? = null,
) {
    sealed interface Goal {
        /// Detonate at least this many links.
        data class Line(val count: Int) : Goal

        /// Take an armored daemon along.
        data object Armored : Goal

        /// Close the loop.
        data object Circuit : Goal

        /// Let go just before the trace hits.
        data object Clutch : Goal

        /// Empty the core.
        data object Breach : Goal
    }

    /// True when these events reach the goal; nil when nothing was decided yet.
    fun verdict(events: List<BreachEvent>): Boolean? {
        for (event in events) {
            when (event) {
                is BreachEvent.Cut -> {
                    return false
                }
                is BreachEvent.Detonated -> {
                    val blast = event.value
                    when (goal) {
                        is Goal.Line -> return blast.count >= goal.count
                        Goal.Armored -> return blast.kinds.contains(BreachKind.armored)
                        Goal.Circuit -> return blast.circuit
                        Goal.Clutch -> return blast.clutch
                        Goal.Breach -> continue
                    }
                }
                is BreachEvent.Breached -> {
                    return true
                }
                else -> {
                    continue
                }
            }
        }
        // A line that detonated without emptying the core missed the last goal.
        if (goal == Goal.Breach && events.any { it is BreachEvent.Detonated }) {
            return false
        }
        return null
    }

    companion object {
        // Cells on the 4x4 grid:  0  1  2  3 /  4  5  6  7 /  8  9 10 11 / 12 13 14 15
        val all: List<BreachLesson> = listOf(BreachLesson(title = "Draw",
            prompt = "Drag one line through all three daemons, then let go.", retry = "Take all three in one line.",
            goal = Goal.Line(3), nodes = listOf(4 to daemon, 5 to daemon, 6 to daemon)),
            BreachLesson(title = "Longer is stronger",
                prompt = "Every link multiplies the blast and refills RAM, your clock above the grid. Take all six.", retry = "Almost. Take all six before you let go.", goal = Goal.Line(6), nodes = listOf(0 to daemon, 1 to daemon, 6 to daemon, 11 to daemon, 14 to daemon, 13 to daemon), ram = 7.0), BreachLesson(title = "Firewalls", prompt = "Red cuts your line and costs RAM. Go around it.", retry = "Swing wide around the red one.", goal = Goal.Line(4), nodes = listOf(4 to daemon, 5 to firewall, 6 to daemon, 1 to daemon, 10 to daemon, 9 to firewall)), BreachLesson(title = "Armored", prompt = "A locked cube opens once your line has two links. Take it last.", retry = "Link two daemons first, then the cube.", goal = Goal.Armored, nodes = listOf(8 to daemon, 5 to daemon, 6 to armored)), BreachLesson(title = "Closed circuit", prompt = "End where you started. A closed loop burns every firewall.", retry = "Go all the way round, back to the first daemon.", goal = Goal.Circuit, nodes = listOf(5 to daemon, 6 to daemon, 10 to daemon, 9 to daemon, 0 to firewall, 3 to firewall, 12 to firewall)), BreachLesson(title = "Clutch", prompt = "A trace is coming. Hold your line. When time slows down, let go.", retry = "Wait until the line flashes gold, then let go.", goal = Goal.Clutch, nodes = listOf(8 to daemon, 9 to daemon, 10 to daemon, 11 to daemon), sweepRow = 2), BreachLesson(title = "Breach", prompt = "The core is nearly open. One good line finishes it.", retry = "Take more daemons in one line.", goal = Goal.Breach, nodes = listOf(0 to daemon, 5 to daemon, 2 to cache, 7 to daemon, 10 to daemon, 13 to daemon), coreLeft = 60))
        /// The start of the very first run: four of the lessons. The rest comes up while playing.
        val opening: List<BreachLesson> get() = listOf(all[0], all[1], all[2], all[6])
        const val openingID = "opening"
    }
}

/// Real rules, stopped clocks: nothing drains, decays or spawns by itself.
val BreachConfig.Companion.training: BreachConfig get() {
    var c = BreachConfig()
    c.drain = 0.0
    c.holdDrain = 0.0
    c.cutCost = 0.0
    c.baseLife = 1e9
    c.minLife = 1e9
    c.firewallLife = 1e9
    c.targetBase = 0.0
    c.targetPerLayer = 0.0
    c.sweepFrom = Int.MAX_VALUE
    c.sweepWarn = 1.9
    c.coreBase = 100_000.0
    c.heatPerLink = 0.0
    return c
}

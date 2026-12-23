package nl.gridbreaker.core

import kotlin.math.*

/// Slow motion. Turns the real seconds of a display frame into the seconds the engine
/// and the stage get to see. The engine never knows: a slowed run is the same run with
/// smaller steps, so rules, balance and replays are untouched.
class BreachTempo(
    var rate: Double = 1.0,
    private var left: MutableMap<Moment, Double> = mutableMapOf(),
    private var resting: MutableMap<Moment, Double> = mutableMapOf(),
    /// The layer that already had its last chance.
    private var gaspedIn: Int = 0,
) {
    /// Every reason time may bend. When several overlap, the slowest one wins.
    enum class Moment {
        dodge, // a trace is about to hit the line you hold
        clutch, // you let go at that very instant
        blast, // the last link of a huge line goes off
        closeIn, // the killing blow is on its way to the core
        breach, // the core shatters
        lastChance, // RAM is all but gone
        meeting, // a kind of daemon you have never seen
        gameOver;

        /// Game seconds per real second.
        val rate: Double get() {
            when (this) {
                dodge -> return 0.45
                clutch -> return 0.30
                blast -> return 0.38
                closeIn -> return 0.50
                breach -> return 0.20
                lastChance -> return 0.40
                meeting -> return 0.30
                gameOver -> return 0.28
            }
        }

        /// Real seconds it lasts.
        val length: Double get() {
            when (this) {
                dodge -> return 0.10       // renewed every frame the window is open
                clutch -> return 0.45
                blast -> return 0.45
                closeIn -> return 0.45
                breach -> return 0.70
                lastChance -> return 1.60
                meeting -> return 1.30
                gameOver -> return 0.80
            }
        }

        /// Real seconds before it may happen again. Only the common one needs it:
        /// a trick you see every other line stops being one.
        val rest: Double get() = if (this == blast) 5.0 else 0.0
    }

    /// 0 at full speed, 1 at the slowest there is. For light and sound.
    val depth: Double get() = min(1.0, max(0.0, (1 - rate) / 0.75))

    fun isActive(moment: Moment): Boolean = left[moment] != null

    /// Returns false when the moment is still resting.

    fun start(moment: Moment): Boolean {
        if (resting[moment] != null) return false
        left[moment] = moment.length
        if (moment.rest > 0) { resting[moment] = moment.rest }
        return true
    }

    /// The moments that follow from the state of the run. Call once per frame, before
    /// `advance`. Returns the one that started just now.
    fun follow(run: BreachSnapshot): Moment? {
        if (run.phase != play) {
            left.remove(dodge)
            left.remove(lastChance)
            return null
        }
        if (run.holding && run.clutchOpen) {
            val fresh = !isActive(dodge)
            start(dodge)
            if (fresh) { return dodge }
        }
        if (run.ram > relief) { left.remove(lastChance) }
        if (run.ram <= gasp && run.fever <= 0 && gaspedIn != run.layer) {
            gaspedIn = run.layer
            start(lastChance)
            return lastChance
        }
        return null
    }

    /// Spend real time, get game time. Falls into slow motion at once and climbs out
    /// of it softly, so the hand has time to find its speed again.
    fun advance(real: Double): Double {
        if (real <= 0) return 0.0
        val target = left.keys.minOfOrNull { it.rate } ?: 1.0
        rate += (target - rate) * (1 - exp(-real * (if (target < rate) 30 else 6)))
        if (target == 1.0 && rate > 0.995) { rate = 1.0 }
        spend(left, real)
        spend(resting, real)
        return real * rate
    }

    private fun spend(clocks: MutableMap<Moment, Double>, real: Double) {
        for ((moment, seconds) in clocks.toMap()) {
            if (seconds > real) clocks[moment] = seconds - real else clocks.remove(moment)
        }
    }

    companion object {
        /// Last chance starts below this many seconds of RAM, and stops above the second.
        private val gasp: Double = 1.2
        private val relief: Double = 2.5
    }
}

package nl.gridbreaker.ui

import kotlin.math.max
import kotlin.math.min

/// Taps on the hand. The phone sets `output`; without one they are silent.
object Haptics {
    enum class Tap { light, medium, rigid, soft }

    interface Output {
        /// 0…1
        fun tap(kind: Tap, strength: Double)
        fun success()
        fun error()
    }

    var output: Output? = null
    /// The player's own switch.
    var enabled = true

    fun impact(tap: Tap, strength: Double = when (tap) { Tap.medium -> 0.9; Tap.soft -> 0.6; else -> 1.0 }) {
        if (enabled) { output?.tap(tap, max(0.0, min(1.0, strength))) }
    }

    /// The weight of a hit climbs with the clean streak toward Fever: light, medium, then rigid,
    /// with a smooth ramp inside each. In Fever every hit is sharp and full.
    fun decodeStreak(streak: Int, threshold: Int, fever: Boolean) {
        val t = min(1.0, max(0, streak) / if (threshold > 0) threshold.toDouble() else 8.0)
        when {
            fever -> impact(Tap.rigid, 1.0)
            t >= 0.75 -> impact(Tap.rigid, 0.7 + 0.3 * t)
            t >= 0.40 -> impact(Tap.medium, 0.55 + 0.45 * t)
            else -> impact(Tap.light, 0.5 + 0.4 * t)
        }
    }

    fun error() { if (enabled) { output?.error() } }
    fun success() { if (enabled) { output?.success() } }
}

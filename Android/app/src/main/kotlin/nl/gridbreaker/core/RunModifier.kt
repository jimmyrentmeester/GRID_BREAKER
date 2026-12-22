package nl.gridbreaker.core

import kotlin.math.*

/// Optional self-imposed challenges for Endless. Each makes the run harder and, in return,
/// multiplies the **Credits** earned — a risk/reward depth layer built entirely from existing
/// systems (no new content). They deliberately do NOT touch the leaderboard score, so the
/// global board stays a fair, like-for-like comparison; the reward is Credits, which only
/// ever buy upgrades/cosmetics (never pay-to-win). Pure data over `GameConfig`.
enum class RunModifier {
    noFever, doubleFirewalls, suddenDrain, blitz;

    val id: String get() = name

    val label: String get() {
        when (this) {
            noFever -> return "No Fever"
            doubleFirewalls -> return "Double firewalls"
            suddenDrain -> return "Sudden drain"
            blitz -> return "Blitz"
        }
    }

    val detail: String get() {
        when (this) {
            noFever -> return "Fever never triggers: no relief, no ×2."
            doubleFirewalls -> return "Twice as many firewalls on the board."
            suddenDrain -> return "Your RAM clock drains 40% faster."
            blitz -> return "Daemons spawn faster from the very first second."
        }
    }

    val symbol: String get() {
        when (this) {
            noFever -> return "bolt.slash.fill"
            doubleFirewalls -> return "exclamationmark.triangle.fill"
            suddenDrain -> return "hourglass.bottomhalf.filled"
            blitz -> return "hare.fill"
        }
    }

    /// Credit bonus this modifier adds to the run multiplier when it's on.
    val creditBonus: Double get() {
        when (this) {
            noFever -> return 0.30
            doubleFirewalls -> return 0.30
            suddenDrain -> return 0.40
            blitz -> return 0.25
        }
    }

    /// Apply this modifier's tweak to an (endless) config.
    fun apply(c: GameConfig) {
        when (this) {
            noFever -> c.feverEnabled = false
            doubleFirewalls -> c.firewallSpawnChance = min(0.40, c.firewallSpawnChance * 2)
            suddenDrain -> c.ramDrainPerSecond *= 1.40
            blitz -> { c.baseSpawnInterval *= 0.70; c.minSpawnInterval *= 0.80 }
        }
    }

    companion object {
        fun from(ids: List<String>): List<RunModifier> = ids.mapNotNull { id -> entries.firstOrNull { it.name == id } }
        fun apply(mods: List<RunModifier>, c: GameConfig) { for (m in mods) { m.apply(c) } }
        /// Credit multiplier for a set of enabled modifiers (1.0 = none).
        fun creditMultiplier(mods: List<RunModifier>): Double {
            return 1.0 + mods.sumOf { it.creditBonus }
        }
    }
}

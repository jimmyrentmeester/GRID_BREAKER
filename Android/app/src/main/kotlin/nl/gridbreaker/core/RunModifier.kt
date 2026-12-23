package nl.gridbreaker.core

/// Optional handicaps for BREACH. Each makes the run harder and, in return, multiplies the
/// **Credits** earned. The score counts the same with or without them, so the best run stays
/// a fair comparison. Pure data over `BreachConfig`; the numbers come from
/// `scripts/breach/modifiers-sim.mjs`.
///
/// The ids are new: the tap mode had modifiers under the bare names, and a switch someone
/// left on there must not quietly change their BREACH runs.
enum class RunModifier {
    noFever, firewallStorm, suddenDrain, shortFuse;

    val id: String get() = "breach.$name"

    val label: String get() = when (this) {
        noFever -> "No Fever"
        firewallStorm -> "Firewall storm"
        suddenDrain -> "Sudden drain"
        shortFuse -> "Short fuse"
    }

    val detail: String get() = when (this) {
        noFever -> "The heat never builds, so Fever never comes."
        firewallStorm -> "Up to three times as many firewalls, and they stay longer."
        suddenDrain -> "Your RAM drains 40% faster."
        shortFuse -> "Daemons turn into firewalls much sooner."
    }

    val symbol: String get() = when (this) {
        noFever -> "bolt.slash.fill"
        firewallStorm -> "exclamationmark.triangle.fill"
        suddenDrain -> "hourglass.bottomhalf.filled"
        shortFuse -> "timer"
    }

    /// What it adds to the Credit multiplier of the run.
    val creditBonus: Double get() = when (this) {
        noFever, suddenDrain -> 0.50
        firewallStorm, shortFuse -> 0.40
    }

    fun apply(c: BreachConfig) {
        when (this) {
            noFever -> c.heatPerLink = 0.0
            firewallStorm -> {
                c.firewallChance = 0.15
                c.firewallPerLayer = 0.03
                c.firewallMax = 0.36
                c.firewallLife = 4.2
            }
            suddenDrain -> c.drain *= 1.4
            shortFuse -> {
                c.baseLife = 2.2
                c.minLife = 1.05
            }
        }
    }

    companion object {
        fun from(ids: List<String>): List<RunModifier> = ids.mapNotNull { id -> entries.firstOrNull { it.id == id } }
        fun config(mods: List<RunModifier>): BreachConfig = BreachConfig().also { c -> mods.forEach { it.apply(c) } }
        /// Credit multiplier for a set of enabled modifiers (1.0 = none).
        fun creditMultiplier(mods: List<RunModifier>): Double = 1.0 + mods.sumOf { it.creditBonus }
    }
}

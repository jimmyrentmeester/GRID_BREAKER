package nl.gridbreaker.core

import java.util.Locale
import kotlin.math.pow

/// The player's persistent meta-progression: upgrade levels bought with Credits.
///
/// Pure value type, Codable for save/load. Per ground-truth Part 3.3, new
/// fields must decode tolerantly from old saves — keep defaults on every field.
data class Cyberdeck(
    /// Extends the base RAM time buffer (longer sessions).
    var ramLevel: Int = 0,
    /// Increases decode payout / node responsiveness.
    var decodeSpeedLevel: Int = 0,
    /// Each level absorbs one erroneous tap per session (passive shield).
    var shieldLevel: Int = 0,
    /// Each level extends Fever Mode.
    var feverLevel: Int = 0,
    /// Each level boosts Credits earned per run.
    var salvageLevel: Int = 0,
    /// Spendable cryptocurrency earned by cracking data cores.
    var credits: Int = 0,
    /// The finished upgrade whose exploit is installed at the start of a BREACH run.
    var start: CyberdeckUpgrade? = null,
) {

    companion object {
        val starter: Cyberdeck = Cyberdeck()
    }
}

/// The upgradeable parameters and their deterministic cost/effect scaling.
///
/// Costs and effects are hardcoded (brief 10.3, "Deterministic"): identical
/// stats always yield identical baseline values. Kept as a separate spec type
/// so the upgrade screen and the engine read the same numbers.
enum class CyberdeckUpgrade {
    ram,
    decodeSpeed,
    shield,
    feverCapacitor,
    salvage;

    val id: String get() = name

    val title: String get() {
        when (this) {
            ram -> return "RAM Buffer"
            decodeSpeed -> return "Decode Speed"
            shield -> return "Failsafe Shield"
            feverCapacitor -> return "Fever Capacitor"
            salvage -> return "Salvage Protocol"
        }
    }

    /// Player-facing explanation of the effect. Uses the real numbers of both rule sets,
    /// so the description can't drift from what the engines apply.
    val detail: String get() {
        when (this) {
            ram -> return "Start with more RAM. $perLevel per level."
            decodeSpeed -> return "Every daemon you hit gives back more RAM. $perLevel per level."
            shield -> {
                return "In Breach your line passes through one firewall per level, once each. In the tap modes it takes one mistake per level."
            }
            feverCapacitor -> return "Fever lasts longer. $perLevel per level."
            salvage -> return "Every run pays more Credits, in every mode. $perLevel per level."
        }
    }

    private val perLevel: String get() = cumulativeEffect(1)

    /// The total effect bought *so far* at `level`: what the purchases add up to.
    fun cumulativeEffect(level: Int): String {
        val tap = GameConfig.standard; val n = level.toDouble()
        fun both(breach: Double, tap: Double): String {
            return "+${plain(breach * n)}s in Breach, +${plain(tap * n)}s in the tap modes"
        }
        when (this) {
            ram -> return both(BreachDeck.ramPerLevel, tap.ramSecondsPerLevel)
            decodeSpeed -> return both(BreachDeck.linkPerLevel, tap.decodeBonusPerLevel)
            feverCapacitor -> return both(BreachDeck.feverPerLevel, tap.feverBonusPerLevel)
            shield -> return if (level == 1) "1 firewall or mistake absorbed" else "$level firewalls or mistakes absorbed"
            salvage -> return "+${(tap.salvageBonusPerLevel * n * 100).rounded().toInt()}% Credits"
        }
    }

    /// What a finished track can put in your deck at the start of a BREACH run. One at a time.
    val startExploit: BreachExploit get() {
        when (this) {
            ram -> return BreachExploit.buffer
            decodeSpeed -> return BreachExploit.leech
            shield -> return BreachExploit.ghost
            feverCapacitor -> return BreachExploit.surge
            salvage -> return BreachExploit.honeypot
        }
    }

    fun isMaxed(deck: Cyberdeck): Boolean = currentLevel(deck) >= maxLevel

    /// Highest level purchasable for this upgrade.
    val maxLevel: Int get() {
        when (this) {
            ram -> return 8
            decodeSpeed -> return 6
            shield -> return 3
            feverCapacitor -> return 4
            salvage -> return 5
        }
    }

    /// Deterministic cost to go from `currentLevel` to `currentLevel + 1`.
    fun cost(currentLevel: Int): Int {
        val base: Int
        when (this) {
            ram -> base = 100
            decodeSpeed -> base = 150
            shield -> base = 400
            feverCapacitor -> base = 350
            salvage -> base = 250
        }
        // Geometric scaling: each level ~1.6x the previous.
        return (base.toDouble() * 1.6.pow(currentLevel.toDouble())).toInt()
    }

    fun currentLevel(deck: Cyberdeck): Int {
        when (this) {
            ram -> return deck.ramLevel
            decodeSpeed -> return deck.decodeSpeedLevel
            shield -> return deck.shieldLevel
            feverCapacitor -> return deck.feverLevel
            salvage -> return deck.salvageLevel
        }
    }
}

/// 0.45 and not 0.450000: the shortest way to write it, to three decimals.
private fun plain(value: Double): String =
    java.math.BigDecimal(value).setScale(3, java.math.RoundingMode.HALF_UP).stripTrailingZeros().toPlainString()

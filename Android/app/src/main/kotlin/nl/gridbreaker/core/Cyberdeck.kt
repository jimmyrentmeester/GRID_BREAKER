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

    /// Player-facing explanation of the effect. Uses the real `GameConfig` values
    /// so the description can't drift from the actual numbers.
    val detail: String get() {
        val c = GameConfig.standard
        when (this) {
            ram -> {
                return "Bigger time buffer: start each run with +${c.ramSecondsPerLevel.toInt()}s of RAM per level."
            }
            decodeSpeed -> {
                return "Each decode restores +${plain(c.decodeBonusPerLevel)}s of RAM per level (your only refill in Campaign)."
            }
            shield -> {
                return "Absorbs one mistake per level, a mistap or a firewall, without a penalty."
            }
            feverCapacitor -> {
                return "Fever Mode lasts +${plain(c.feverBonusPerLevel)}s longer per level, so more golden time."
            }
            salvage -> {
                return "Earn +${(c.salvageBonusPerLevel * 100).toInt()}% Credits from every run, per level."
            }
        }
    }

    /// The total effect bought *so far* at `level` — the cumulative bonus this
    /// upgrade currently contributes. Shown on the upgrade row so the player can
    /// see what their purchases add up to (not just what one more level does).
    /// Reads the real `GameConfig` values (like `detail`) so it can't drift from
    /// what the engine actually applies.
    fun cumulativeEffect(level: Int): String {
        val c = GameConfig.standard
        when (this) {
            ram -> {
                return "+${c.ramSecondsPerLevel.toInt() * level}s RAM buffer"
            }
            decodeSpeed -> {
                return "+${plain(c.decodeBonusPerLevel * level.toDouble())}s per decode"
            }
            shield -> {
                return if (level == 1) "1 mistake absorbed" else "$level mistakes absorbed"
            }
            feverCapacitor -> {
                return "+${plain(c.feverBonusPerLevel * level.toDouble())}s Fever duration"
            }
            salvage -> {
                return "+${(c.salvageBonusPerLevel * 100).toInt() * level}% Credits per run"
            }
        }
    }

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

/// 0.45 and not 0.450000: the shortest way to write it.
private fun plain(value: Double): String = java.math.BigDecimal(value).round(java.math.MathContext(6)).stripTrailingZeros().toPlainString()

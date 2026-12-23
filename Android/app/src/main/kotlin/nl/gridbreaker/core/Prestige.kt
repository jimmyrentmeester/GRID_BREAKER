package nl.gridbreaker.core

import kotlin.math.min

/// What the player has done so far, as far as earned cosmetics care.
data class Feats(
    val stars: Int = 0,
    /// The last *counted* streak: grants are permanent, so one that lapses later revokes nothing.
    val dailyStreak: Int = 0,
    /// The deepest BREACH layer ever reached.
    val breachLayer: Int = 0,
    /// Corps whose boss is beaten.
    val bosses: Set<Corp> = setOf(),
    /// The threat level on the rap sheet, from 1.
    val threat: Int = 1,
)

/// What an earn-only cosmetic asks for. Granted for good: losing a streak takes nothing away.
sealed interface Prestige {
    data class Stars(val count: Int) : Prestige
    data object AllStars : Prestige
    data class DailyStreak(val days: Int) : Prestige
    data class BreachLayer(val layer: Int) : Prestige
    data class Boss(val corp: Corp) : Prestige
    data class ThreatLevel(val level: Int) : Prestige

    /// How far along, and how far to go. Never past the goal.
    fun progress(feats: Feats): Pair<Int, Int> {
        val (now, goal) = when (this) {
            is Stars -> feats.stars to count
            AllStars -> feats.stars to every
            is DailyStreak -> feats.dailyStreak to days
            is BreachLayer -> feats.breachLayer to layer
            is Boss -> (if (corp in feats.bosses) 1 else 0) to 1
            is ThreatLevel -> feats.threat to level
        }
        return min(now, goal) to goal
    }

    fun met(feats: Feats): Boolean = progress(feats).let { (now, goal) -> now >= goal }

    val goal: String get() = when (this) {
        is Stars -> "Earn $count★ in Campaign"
        AllStars -> "Earn all $every★"
        is DailyStreak -> "$days-day Daily streak"
        is BreachLayer -> "Reach Breach layer $layer"
        is Boss -> "Beat ${corp.boss.name}"
        is ThreatLevel -> "Rap sheet: ${Threat.all[level - 1].name.lowercase()}"
    }

    fun progressLabel(feats: Feats): String {
        val (now, goal) = progress(feats)
        return when (this) {
            is Stars, AllStars -> "$now/$goal★"
            is DailyStreak -> "$now/$goal days"
            is BreachLayer -> "Layer $now/$goal"
            is Boss -> this.goal
            is ThreatLevel -> "Threat $now/$goal"
        }
    }

    companion object { private val every = TakedownJob.all.size * 3 }
}

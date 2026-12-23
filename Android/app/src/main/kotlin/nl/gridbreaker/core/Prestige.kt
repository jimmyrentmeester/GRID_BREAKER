package nl.gridbreaker.core

import kotlin.math.min

/// What an earn-only cosmetic asks for. Granted for good: losing a streak takes nothing away.
sealed interface Prestige {
    data class Stars(val count: Int) : Prestige
    data object AllStars : Prestige
    data class DailyStreak(val days: Int) : Prestige

    fun met(totalStars: Int, dailyStreak: Int): Boolean = when (this) {
        is Stars -> totalStars >= count
        AllStars -> totalStars >= every
        is DailyStreak -> dailyStreak >= days
    }

    val goal: String get() = when (this) {
        is Stars -> "Earn $count★ in Campaign"
        AllStars -> "Earn all $every★"
        is DailyStreak -> "$days-day Daily streak"
    }

    fun progressLabel(totalStars: Int, dailyStreak: Int): String = when (this) {
        is Stars -> "${min(totalStars, count)}/$count★"
        AllStars -> "${min(totalStars, every)}/$every★"
        is DailyStreak -> "${min(dailyStreak, days)}/$days days"
    }

    companion object { private val every = TakedownJob.all.size * 3 }
}

package nl.gridbreaker.core

import java.time.LocalDate
import java.util.Locale

// DAILY HACK: one BREACH run a day, the same for everyone. Every layer opens with the same
// daemons, every draft offers the same exploits, the deck is a standard one, and each
// weekday has a rule of its own. scripts/breach/daily.mjs holds the same numbers.

/// The rule of the day, Monday to Sunday. The order is part of the contract.
enum class DailyTwist(
    val title: String,
    /// The icon in the week strip.
    val symbol: String,
    /// One line above the board during the first seconds.
    val hint: String,
    val steps: List<String>,
) {
    floor("SLIDING FLOOR", "arrow.left.arrow.right", "Your line holds its rows still", listOf(
        "Every row slides, one to the left, the next to the right.",
        "Touch a daemon and its row stands still for as long as you hold on.",
        "Link across rows to stop more of the floor.")),
    gold("GOLD RUSH", "cube.fill", "Gold is everywhere, but not for long", listOf(
        "Gold caches are everywhere. Each one is worth four daemons.",
        "They leave sooner than anything else, and today everything leaves sooner.",
        "Long lines multiply the gold. String the caches together.")),
    lights("SEARCHLIGHTS", "light.max", "Fingertip out of the light", listOf(
        "Lights wander over the grid. The deeper layers have two.",
        "Leave your fingertip in one for too long and your line is cut.",
        "Daemons in the light hit twice as hard. Grab them and get out.")),
    swarm("WORM SWARM", "point.topleft.down.to.point.bottomright.curvepath.fill", "Link the worms before they hop", listOf(
        "Almost half of all daemons are worms, from the first layer on.",
        "They coil up, then hop one cell. Today they do it faster.",
        "Once a worm is on your line it stays put, and it pays double.")),
    cold("COLD SNAP", "snowflake", "Hold still when it freezes", listOf(
        "Frost along the edges is your warning. You have 1 second.",
        "When it freezes, keep holding your line and do not move.",
        "Sit it out and the line counts double. Move and it is cut.")),
    wires("TRIPWIRES", "exclamationmark.triangle.fill", "Let go when the line flashes gold", listOf(
        "Red lanes aim at the line you are drawing.",
        "Hold on until your line flashes gold, then let go at once.",
        "A clutch hits for 2.5 times as much today. Too late and you are cut.")),
    dark("LIGHTS OUT", "eye.slash.fill", "Remember what the pulse shows", listOf(
        "You only see what is near your line.",
        "Every few seconds a pulse shows the whole floor.",
        "Remember where the firewalls are, then draw."));

    val weekday: String
        get() = listOf("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")[ordinal]

    /// The campaign job whose moving parts this day borrows. Gold and worms only change numbers.
    val job: TakedownJob? get() = when (this) {
        lights -> TakedownJob.job(3)
        dark -> TakedownJob.job(6)
        wires -> TakedownJob.job(11)
        floor -> TakedownJob.job(14)
        cold -> TakedownJob.job(15)
        gold, swarm -> null
    }

    val config: BreachConfig get() {
        val c = BreachConfig()
        when (this) {
            floor, lights, cold -> {}
            gold -> {
                c.cacheChance = 0.28
                c.baseLife = 3.1
            }
            swarm -> {
                c.wormChance = 0.45
                c.wormFrom = 1
                c.wormHop = 0.65
            }
            wires -> {
                c.sweepFrom = 99        // every lane aims at your line instead
                c.clutchWindow = 0.5
                c.clutchMult = 2.5
            }
            dark -> {
                c.firewallChance = 0.08
                c.firewallLife = 4.5
            }
        }
        return c
    }
}

/// One calendar day of the daily, taken once at the start, so a run across midnight stays one
/// day. Always the Gregorian calendar, whatever the phone uses, or not everyone gets the same day.
data class DailyHack(val date: LocalDate = LocalDate.now()) {
    /// "yyyy-MM-dd", as the save remembers it.
    val key: String get() = key(date)
    /// The day before, for the streak.
    val yesterday: String get() = key(date.minusDays(1))
    /// The date as a number, 20261223.
    val seed: ULong get() = (date.year * 10000 + date.monthValue * 100 + date.dayOfMonth).toULong()
    val twist: DailyTwist get() = DailyTwist.entries[date.dayOfWeek.value - 1]

    /// A result to send to friends: they can play the very same run.
    fun shareText(score: Int, layer: Int, longest: Int, streak: Int, link: String): String {
        val lines = mutableListOf("GRID_BREAKER ▦ Daily Hack · $key", twist.title,
            "◆ ${"%,d".format(Locale.US, score)}   ⬇ layer $layer   🔗 $longest")
        if (streak > 1) { lines.add("📆 $streak-day streak") }
        lines.add(link)
        return lines.joinToString("\n")
    }

    companion object {
        private fun key(d: LocalDate) = "%04d-%02d-%02d".format(Locale.US, d.year, d.monthValue, d.dayOfMonth)
        /// What you did in one layer never changes how the next one opens.
        fun layerSeed(day: ULong, layer: Int): ULong = day * 1000uL + layer.toULong()
        fun draftSeed(day: ULong, layer: Int): ULong = day * 1000uL + 500uL + layer.toULong()
    }
}

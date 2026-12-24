package nl.gridbreaker.core

import kotlin.math.max

// What a daily run adds to the BREACH engine: its own random numbers per layer and per
// draft, and the rule of the day. The moving parts are those of the campaign
// (TakedownRules.kt). Mirrors scripts/breach/daily.mjs; `check` in Android/desk replays
// recorded runs to prove it.

fun BreachEngine(day: DailyHack): BreachEngine = BreachEngine(day.seed, day.twist)

fun BreachEngine(day: ULong, twist: DailyTwist): BreachEngine =
    BreachEngine(seed = day, deck = BreachDeck.daily, config = twist.config).apply {
        this.day = day
        this.twist = twist
        layer = 0
        enterLayer()
    }

/// Every layer starts with a fresh copy of the moving parts.
fun BreachEngine.setUpTwist() {
    val twist = twist ?: return
    val rule = JobRule(job = twist.job ?: return, loadout = TakedownLoadout())
    this.rule = rule
    when (twist) {
        DailyTwist.floor -> rule.floor = JobRule.Floor(every = 1.6, direction = randomInt(2))
        DailyTwist.lights -> {
            rule.lights = JobRule.Lights(patience = 0.45)
            addLight(1.3, 0.8)
            if (columns > 4) { addLight(1.6, 0.8) }
        }
        DailyTwist.cold -> rule.cold = JobRule.Cold(every = 4.5)
        DailyTwist.wires -> rule.wires = JobRule.Wires(every = if (isBoss) 2.6 else 3.8)
        DailyTwist.dark -> rule.ping = 1.2
        DailyTwist.gold, DailyTwist.swarm -> {}
    }
}

/// One order per layer for all twelve exploits; you get the first three you can still use.
fun BreachEngine.dailyDraft(day: ULong): List<BreachExploit> {
    val random = SeededRNG(seed = DailyHack.draftSeed(day, layer))
    val pool = BreachExploit.entries.toMutableList()
    val order: MutableList<BreachExploit> = mutableListOf()
    while (!pool.isEmpty()) { order.add(pool.removeAt(random.index(pool.size))) }
    return order.filter { level(it) < it.maxLevel && !(it == BreachExploit.reboot && rebootUsed) }.take(3)
}

/// What the rule of the day makes a line worth, without using it up.
fun BreachEngine.twistFactor(line: List<BreachNode>): Double = when (twist) {
    DailyTwist.lights -> 1 + line.count { isLit(it.cell) }.toDouble() / max(1, line.size).toDouble()
    DailyTwist.cold -> (rule?.cold?.multiplier ?: 1).toDouble()
    else -> 1.0
}

class TwistBonus(val factor: Double, val note: String)

/// The same at the moment the line goes off, with a word for the player.
fun BreachEngine.twistBonus(line: List<BreachNode>, clutch: Boolean): TwistBonus {
    val factor = twistFactor(line)
    return TwistBonus(factor, when (twist) {
        DailyTwist.lights -> line.count { isLit(it.cell) }.let { if (it > 0) "$it IN THE LIGHT" else "" }
        DailyTwist.cold -> takeColdBonus().let { if (it > 1) "FROZEN SOLID ×$it" else "" }
        DailyTwist.wires -> if (clutch) "CLUTCH ×${config.clutchMult}" else ""
        else -> ""
    })
}

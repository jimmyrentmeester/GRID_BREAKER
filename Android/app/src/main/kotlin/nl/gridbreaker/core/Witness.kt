package nl.gridbreaker.core

/// Watches one game on BREACH rules and writes down what counts for the rap sheet. It only reads what the
/// engine reports, so it can never change a run. Works on its own copy of the sheet; the save merges it
/// back when something was filed and when the game ends.
class Witness(val kind: Kind, sheet: RapSheet) {
    /// What kind of game it is. Some charges would be a gift in a job that is built around them.
    sealed interface Kind {
        data class Breach(val modifiers: Int) : Kind
        data object Daily : Kind
        data object Protocol : Kind
        data object Job : Kind
    }

    val sheet: RapSheet = sheet.fork()
    private var linesOnCore = 0

    private val isRun: Boolean get() = kind != Kind.Job
    /// A core that only counts damage.
    private val isPlain: Boolean get() = kind != Kind.Job && kind != Kind.Protocol

    fun restart() { linesOnCore = 0 }

    /// `before`: the state the events happened in. Returns what was filed because of them.
    fun see(events: List<BreachEvent>, before: BreachSnapshot, after: BreachSnapshot, date: Long): List<Charge> {
        if (events.isEmpty()) return listOf()
        for (event in events) { see(event, before, after) }
        if (isRun) {
            sheet.raise(Tally.fevers, after.stats.fevers)
            if (after.stats.fevers >= Tally.breachRush) { sheet.raise(Tally.feverRush, 1) }
            sheet.raise(Tally.clutchesInRun, after.stats.clutches)
            sheet.raise(Tally.cutsInRun, after.stats.cuts)
        } else if (after.stats.fevers > 0) {
            sheet.raise(Tally.fevers, 1)
        }
        return sheet.settle(date)
    }

    private fun see(event: BreachEvent, before: BreachSnapshot, after: BreachSnapshot) {
        when (event) {
            is BreachEvent.Detonated -> {
                val blast = event.value
                linesOnCore += 1
                sheet.add(blast.count, Tally.links)
                sheet.raise(Tally.line, blast.count)
                if (blast.circuit) { sheet.add(1, Tally.loops) }
                if (blast.clutch) { sheet.add(1, Tally.clutches) }
                if (blast.circuit && blast.clutch) { sheet.raise(Tally.showOff, 1) }
                if (isPlain) { sheet.raise(Tally.burned, blast.burned.size) }
            }
            is BreachEvent.Ghosted -> sheet.raise(Tally.saves, 1)
            is BreachEvent.Breached -> if (isRun) {
                sheet.add(1, Tally.cores)
                if (isPlain && linesOnCore == 1) { sheet.raise(Tally.oneLine, 1) }
                if (before.ram < 1) { sheet.raise(Tally.lastSecond, 1) }
            }
            is BreachEvent.LayerStarted -> {
                linesOnCore = 0
                val modifiers = (kind as? Kind.Breach)?.modifiers ?: return
                sheet.raise(Tally.layer, event.layer)
                if (after.stats.cuts == 0) { sheet.raise(Tally.cleanLayer, event.layer) }
                if (modifiers > 0) { sheet.raise(Tally.handicapLayer, event.layer) }
                if (modifiers == RunModifier.entries.size) { sheet.raise(Tally.strippedLayer, event.layer) }
            }
            else -> {}
        }
    }
}

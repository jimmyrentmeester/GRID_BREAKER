package nl.gridbreaker.core

/// Who just opened the app, decided once per launch from the save alone.
enum class Arrival {
    /// Never played: goes straight into the opening.
    newcomer,
    /// Knows the game. There was no Android version before BREACH, so nobody has anything to catch up on.
    regular;

    companion object {
        /// The version whose changes everybody has been told about.
        const val greeting = 2

        fun of(save: SaveData): Arrival {
            val played = save.highScores.isNotEmpty() || save.dailyStreakDay.isNotEmpty() || save.starterCreditsGranted
                || save.breachBestScore > 0 || save.takedown.attempts > 0
            return if (save.greeted >= greeting || played) regular else newcomer
        }
    }
}

/// What to try next, one thing at a time and in the order in which the game makes sense.
/// Nothing is locked: this only decides what lights up.
enum class GuideStep(
    /// The line on the recap of a run.
    val pitch: String,
    /// The few words on its menu tile.
    val invite: String,
) {
    upgrade("Spend your Credits on an upgrade that stays", "Buy your first"),
    campaign("Take on four megacorps and their bosses", "Start here"),
    daily("Play today's run, the same one for everyone", "Try today's"),
    look("Dress up your line, daemons and core", "Pick a look"),
    modifiers("Make a run harder and earn more Credits", "Earn more");

    /// Remembered in the save next to the other lessons.
    val id: String get() = "guide.$name"

    /// True once there is nothing left to point at: visited, or found without help.
    fun isDone(save: SaveData): Boolean {
        if (id in save.takedown.taught) return true
        return when (this) {
            upgrade -> CyberdeckUpgrade.entries.any { it.currentLevel(save.cyberdeck) > 0 }
            campaign -> save.takedown.attempts > 0
            daily -> save.dailyStreakDay.isNotEmpty()
            look -> save.equippedPaletteID != "classic" || save.equippedTrailID != "comet"
                || save.equippedGlyphID != "classic" || save.equippedCoreID != "data"
            modifiers -> save.enabledModifierIDs.isNotEmpty()
        }
    }

    private fun isReady(save: SaveData): Boolean = when (this) {
        upgrade -> CyberdeckUpgrade.entries.any { it.cost(0) <= save.cyberdeck.credits }
        modifiers -> save.breachBestLayer >= modifierLayer
        campaign, daily, look -> true
    }

    companion object {
        /// Deep enough that a harder run is a fair thing to offer.
        private const val modifierLayer = 4

        /// null before the first finished run (there is only one thing to do then) and when all is done.
        fun next(save: SaveData): GuideStep? {
            if (save.breachBestScore <= 0) return null
            return entries.firstOrNull { !it.isDone(save) && it.isReady(save) }
        }
    }
}

/// One line of help in the first runs, at the moment it is about. Each is given once.
enum class RunTip(
    /// Has to fit on one line above the grid.
    val text: String,
) {
    low("Low RAM. Long lines refill the most"),
    ram("RAM is your clock. Links refill it"),
    fever("Fever: harder hits, slower drain"),
    circuit("Close a loop and all red burns"),
    warden("Warden: tougher core, more traces");

    val id: String get() = "run.$name"

    fun applies(run: BreachSnapshot): Boolean = when (this) {
        low -> run.ramFraction < 0.3
        ram -> true
        fever -> run.fever > 0
        circuit -> run.layer >= 2 && run.nodes.any { it.kind == BreachKind.firewall }
        warden -> run.isBoss
    }

    companion object {
        fun next(run: BreachSnapshot, given: Set<String>): RunTip? {
            if (run.phase != BreachPhase.play) return null
            return entries.firstOrNull { it.id !in given && it.applies(run) }
        }
    }
}

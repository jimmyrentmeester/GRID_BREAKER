package nl.gridbreaker.core

import kotlin.math.max
import kotlin.math.min

// The RAP SHEET: what the corps have on you. Every achievement is a charge, every charge puts a
// price on your head, and the total makes you a bigger threat. All of it is decided here and
// stored in the save.

/// Everything that charges count. A total adds up over a lifetime, the rest is a record.
enum class Tally {
    // BREACH runs. `layer` is also raised from the save.
    layer, cleanLayer, handicapLayer, strippedLayer,
    // Runs: BREACH, the daily and Protocol.
    cores, fevers, feverRush, clutchesInRun, cutsInRun, lastSecond,
    // Any line, anywhere.
    links, line, loops, clutches, showOff, saves,
    // BREACH and the daily: cores without a job attached.
    oneLine, burned,
    // The campaign.
    jobs, argus, hydra, midas, zero, alerts, stars,
    // The other modes.
    streak, rules, contracts,
    // The gear.
    maxedTracks, looks,
    // Classic.
    classicScore, classicStreak, powerUps, bigGrid;

    companion object {
        /// Fevers in one run that make a `feverRush`. In Classic the number of v1.3, elsewhere they come much faster.
        const val classicRush = 3
        const val breachRush = 12

        fun boss(corp: Corp): Tally = when (corp) {
            Corp.halcyon -> argus
            Corp.helix -> hydra
            Corp.aurum -> midas
            Corp.kryos -> zero
        }
    }
}

/// How bad it is, and what it adds to your bounty.
enum class Severity(val bounty: Int, val title: String) {
    petty(500, "Petty"), serious(1_500, "Serious"), federal(4_000, "Federal")
}

data class Charge(
    /// The key in the save and the name of the badge.
    val id: String,
    val chapter: Chapter,
    val severity: Severity,
    val title: String,
    /// What to do for it. For a sealed charge: what you did.
    val text: String,
    val tally: Tally,
    val goal: Int,
    /// A sealed charge shows this until it opens.
    val clue: String? = null,
) {
    enum class Chapter(val title: String) {
        depth("Break-ins"), line("Line work"), takedown("Takedown"), jobs("Daily and Protocol"),
        gear("Career"), classic("Classic"), sealed("Sealed")
    }

    val isSealed: Boolean get() = clue != null
    val bounty: Int get() = severity.bounty
    /// Counting along makes sense from here on. "0 of 1" tells nobody anything.
    val counts: Boolean get() = goal > 1

    companion object {
        fun charge(id: String): Charge? = all.firstOrNull { it.id == id }

        /// Within a chapter from easy to hard. The same list, ids and goals as on the iPhone.
        val all: List<Charge> = listOf(
            Charge(id = "breach1", chapter = Chapter.depth, severity = Severity.petty, title = "Breaking and entering",
                text = "Break your first core.", tally = Tally.cores, goal = 1),
            Charge(id = "layer6", chapter = Chapter.depth, severity = Severity.petty, title = "Trespassing",
                text = "Reach layer 6 in Breach.", tally = Tally.layer, goal = 6),
            Charge(id = "layer12", chapter = Chapter.depth, severity = Severity.serious, title = "Deep cover",
                text = "Reach layer 12 in Breach.", tally = Tally.layer, goal = 12),
            Charge(id = "handicap5", chapter = Chapter.depth, severity = Severity.serious, title = "Reckless conduct",
                text = "Reach layer 5 in Breach with a modifier on.", tally = Tally.handicapLayer, goal = 5),
            Charge(id = "clean10", chapter = Chapter.depth, severity = Severity.serious, title = "No fingerprints",
                text = "Reach layer 10 in Breach without a single cut.", tally = Tally.cleanLayer, goal = 10),
            Charge(id = "layer15", chapter = Chapter.depth, severity = Severity.federal, title = "Below the radar",
                text = "Reach layer 15 in Breach.", tally = Tally.layer, goal = 15),
            Charge(id = "stripped5", chapter = Chapter.depth, severity = Severity.federal, title = "Nothing to lose",
                text = "Reach layer 5 in Breach with all four modifiers on.", tally = Tally.strippedLayer, goal = 5),
            Charge(id = "layer18", chapter = Chapter.depth, severity = Severity.federal, title = "Rock bottom",
                text = "Reach layer 18 in Breach.", tally = Tally.layer, goal = 18),

            Charge(id = "firstfever", chapter = Chapter.line, severity = Severity.petty, title = "Disturbing the peace",
                text = "Start a Fever.", tally = Tally.fevers, goal = 1),
            Charge(id = "failsafe", chapter = Chapter.line, severity = Severity.petty, title = "Plausible deniability",
                text = "Let a ghost charge or a shield take the blame for a mistake.", tally = Tally.saves, goal = 1),
            Charge(id = "clutch25", chapter = Chapter.line, severity = Severity.petty, title = "Narrow escape",
                text = "Let go just before a trace cuts your line, 25 times.", tally = Tally.clutches, goal = 25),
            Charge(id = "loop50", chapter = Chapter.line, severity = Severity.petty, title = "Loophole",
                text = "Close 50 loops by ending your line where it began.", tally = Tally.loops, goal = 50),
            Charge(id = "feverloop", chapter = Chapter.line, severity = Severity.petty, title = "Fever dream",
                text = "Start 3 Fevers in one Classic run, or 12 in any other run.", tally = Tally.feverRush, goal = 1),
            Charge(id = "line8", chapter = Chapter.line, severity = Severity.serious, title = "Daisy chain",
                text = "Set off a line of 8.", tally = Tally.line, goal = 8),
            Charge(id = "oneline", chapter = Chapter.line, severity = Severity.serious, title = "One clean hit",
                text = "Break a core with a single line.", tally = Tally.oneLine, goal = 1),
            Charge(id = "clutch10", chapter = Chapter.line, severity = Severity.serious, title = "Escape artist",
                text = "Get away with 10 clutches in one run.", tally = Tally.clutchesInRun, goal = 10),
            Charge(id = "burn6", chapter = Chapter.line, severity = Severity.serious, title = "Arson",
                text = "Burn 6 firewalls with one line in Breach or the daily hack.", tally = Tally.burned, goal = 6),
            Charge(id = "line10", chapter = Chapter.line, severity = Severity.serious, title = "Chain reaction",
                text = "Set off a line of 10.", tally = Tally.line, goal = 10),
            Charge(id = "line12", chapter = Chapter.line, severity = Severity.federal, title = "Conspiracy",
                text = "Set off a line of 12.", tally = Tally.line, goal = 12),

            Charge(id = "core1", chapter = Chapter.takedown, severity = Severity.petty, title = "First job",
                text = "Finish a campaign job.", tally = Tally.jobs, goal = 1),
            Charge(id = "core5", chapter = Chapter.takedown, severity = Severity.petty, title = "Career criminal",
                text = "Finish 5 campaign jobs.", tally = Tally.jobs, goal = 5),
            Charge(id = "argus", chapter = Chapter.takedown, severity = Severity.serious, title = "Blindsided",
                text = "Beat ARGUS.", tally = Tally.argus, goal = 1),
            Charge(id = "hydra", chapter = Chapter.takedown, severity = Severity.serious, title = "Heartbreaker",
                text = "Beat HYDRA.", tally = Tally.hydra, goal = 1),
            Charge(id = "midas", chapter = Chapter.takedown, severity = Severity.serious, title = "Bank robbery",
                text = "Beat MIDAS.", tally = Tally.midas, goal = 1),
            Charge(id = "zero", chapter = Chapter.takedown, severity = Severity.serious, title = "Meltdown",
                text = "Beat ZERO.", tally = Tally.zero, goal = 1),
            Charge(id = "alert1", chapter = Chapter.takedown, severity = Severity.serious, title = "Full alert",
                text = "Beat a boss with every defence online.", tally = Tally.alerts, goal = 1),
            Charge(id = "core10", chapter = Chapter.takedown, severity = Severity.federal, title = "Hostile takeover",
                text = "Finish the whole campaign.", tally = Tally.jobs, goal = TakedownJob.all.size),
            Charge(id = "alert4", chapter = Chapter.takedown, severity = Severity.federal, title = "Against all odds",
                text = "Beat all four bosses with every defence online.", tally = Tally.alerts, goal = 4),
            Charge(id = "stars48", chapter = Chapter.takedown, severity = Severity.federal, title = "The perfect crime",
                text = "Earn every star in the campaign.", tally = Tally.stars, goal = TakedownJob.all.size * 3),

            Charge(id = "streak3", chapter = Chapter.jobs, severity = Severity.petty, title = "Repeat offender",
                text = "Play the daily hack 3 days in a row.", tally = Tally.streak, goal = 3),
            Charge(id = "contract4", chapter = Chapter.jobs, severity = Severity.petty, title = "Under contract",
                text = "Finish 4 jobs in one Protocol run.", tally = Tally.contracts, goal = 4),
            Charge(id = "streak7", chapter = Chapter.jobs, severity = Severity.serious, title = "Creature of habit",
                text = "Play the daily hack 7 days in a row.", tally = Tally.streak, goal = 7),
            Charge(id = "week", chapter = Chapter.jobs, severity = Severity.serious, title = "Full rotation",
                text = "Play the daily hack under each of its 7 rules.", tally = Tally.rules, goal = 7),
            Charge(id = "contract12", chapter = Chapter.jobs, severity = Severity.federal, title = "Organized crime",
                text = "Finish 12 jobs in one Protocol run.", tally = Tally.contracts, goal = 12),

            Charge(id = "links3k", chapter = Chapter.gear, severity = Severity.petty, title = "Identity theft",
                text = "Link 3,000 daemons.", tally = Tally.links, goal = 3_000),
            Charge(id = "maxtrack", chapter = Chapter.gear, severity = Severity.serious, title = "Illegal upgrade",
                text = "Finish a Cyberdeck upgrade.", tally = Tally.maxedTracks, goal = 1),
            Charge(id = "looks", chapter = Chapter.gear, severity = Severity.serious, title = "Master of disguise",
                text = "Change your line, daemons, core and colours, all at once.", tally = Tally.looks, goal = 4),
            Charge(id = "cores100", chapter = Chapter.gear, severity = Severity.serious, title = "Demolition crew",
                text = "Break 100 cores.", tally = Tally.cores, goal = 100),
            Charge(id = "maxall", chapter = Chapter.gear, severity = Severity.federal, title = "Armed and dangerous",
                text = "Finish every Cyberdeck upgrade.", tally = Tally.maxedTracks, goal = CyberdeckUpgrade.entries.size),
            Charge(id = "links25k", chapter = Chapter.gear, severity = Severity.federal, title = "Grand larceny",
                text = "Link 25,000 daemons.", tally = Tally.links, goal = 25_000),

            Charge(id = "score100", chapter = Chapter.classic, severity = Severity.petty, title = "Juvenile record",
                text = "Score 100 in Classic.", tally = Tally.classicScore, goal = 100),
            Charge(id = "toolbelt", chapter = Chapter.classic, severity = Severity.petty, title = "Possession of tools",
                text = "Grab a power-up in Classic.", tally = Tally.powerUps, goal = 1),
            Charge(id = "grid4x4", chapter = Chapter.classic, severity = Severity.petty, title = "Land grab",
                text = "Make the grid grow to 4×4 in Classic.", tally = Tally.bigGrid, goal = 1),
            Charge(id = "streak25", chapter = Chapter.classic, severity = Severity.petty, title = "Steady hands",
                text = "Make 25 clean hits in a row in Classic.", tally = Tally.classicStreak, goal = 25),
            Charge(id = "score250", chapter = Chapter.classic, severity = Severity.petty, title = "Old habits",
                text = "Score 250 in Classic.", tally = Tally.classicScore, goal = 250),
            Charge(id = "score500", chapter = Chapter.classic, severity = Severity.serious, title = "Cold case",
                text = "Score 500 in Classic.", tally = Tally.classicScore, goal = 500),

            Charge(id = "worstenemy", chapter = Chapter.sealed, severity = Severity.petty, title = "Own worst enemy",
                text = "Get cut 10 times in one run.", tally = Tally.cutsInRun, goal = 10,
                clue = "Nobody does this on purpose."),
            Charge(id = "flatline", chapter = Chapter.sealed, severity = Severity.serious, title = "Flatline",
                text = "Break a core with less than a second of RAM left.", tally = Tally.lastSecond, goal = 1,
                clue = "Dead people do not finish jobs. Usually."),
            Charge(id = "showoff", chapter = Chapter.sealed, severity = Severity.serious, title = "Show-off",
                text = "Close a loop just before a trace cuts it.", tally = Tally.showOff, goal = 1,
                clue = "Two tricks, one move."),
        )
    }
}

/// Where the total bounty puts you. Higher levels bring looks for the Loadout, never power.
data class Threat(val level: Int, val name: String, val bounty: Int) {
    val next: Threat? get() = all.firstOrNull { it.level == level + 1 }

    companion object {
        val all: List<Threat> = listOf(
            Threat(level = 1, name = "Nobody", bounty = 0),
            Threat(level = 2, name = "Nuisance", bounty = 2_500),
            Threat(level = 3, name = "Suspect", bounty = 8_000),
            Threat(level = 4, name = "Fugitive", bounty = 18_000),
            Threat(level = 5, name = "Public enemy", bounty = 35_000),
            Threat(level = 6, name = "Most wanted", bounty = 55_000),
        )
        fun at(bounty: Int): Threat = all.last { it.bounty <= bounty }
    }
}

/// The part of the save about achievements. Nothing in it ever goes down.
data class RapSheet(
    /// `Tally` names.
    var tally: MutableMap<String, Int> = mutableMapOf(),
    /// Charge id, and when it was filed, in milliseconds since 1970.
    var filed: MutableMap<String, Long> = mutableMapOf(),
    /// Filed since the sheet was last opened.
    var unread: MutableSet<String> = mutableSetOf(),
    /// The daily rules that have been played.
    var rules: MutableSet<Int> = mutableSetOf(),
) {
    /// A copy that lives its own life.
    fun fork() = RapSheet(tally.toMutableMap(), filed.toMutableMap(), unread.toMutableSet(), rules.toMutableSet())

    operator fun get(key: Tally): Int = tally[key.name] ?: 0
    fun raise(key: Tally, value: Int) { if (value > this[key]) { tally[key.name] = value } }
    fun add(count: Int, key: Tally) { if (count > 0) { tally[key.name] = this[key] + count } }

    fun isFiled(charge: Charge): Boolean = filed[charge.id] != null
    val bounty: Int get() = Charge.all.filter(::isFiled).sumOf { it.bounty }
    val threat: Threat get() = Threat.at(bounty)
    val count: Int get() = Charge.all.count(::isFiled)

    /// How far along, never past the goal. A filed charge is always full.
    fun progress(charge: Charge): Int = if (isFiled(charge)) charge.goal else min(this[charge.tally], charge.goal)
    fun fraction(charge: Charge): Double = progress(charge).toDouble() / charge.goal.toDouble()

    /// Files everything that is due, in the order of the list.
    fun settle(date: Long): List<Charge> {
        val due = Charge.all.filter { !isFiled(it) && this[it.tally] >= it.goal }
        for (charge in due) { file(charge, date) }
        return due
    }

    fun file(charge: Charge, date: Long) {
        if (isFiled(charge)) return
        filed[charge.id] = date
        unread.add(charge.id)
    }

    /// Takes over what another copy of this sheet has learned since.
    fun merge(other: RapSheet) {
        for ((key, value) in other.tally) { tally[key] = max(value, tally[key] ?: 0) }
        for ((id, date) in other.filed) { if (id !in filed) { filed[id] = date; unread.add(id) } }
        rules.addAll(other.rules)
    }

    /// What you are closest to. Only charges that count along and have a start; one per tally,
    /// because the next rung of the same ladder is not another plan.
    fun nearest(limit: Int): List<Charge> {
        return Charge.all.filter { !isFiled(it) && !it.isSealed && it.counts && this[it.tally] > 0 }
            .sortedWith(compareByDescending<Charge> { fraction(it) }.thenBy { it.goal })
            .distinctBy { it.tally }.take(limit)
    }

    /// The next step for whoever has no start on anything: the first open charge of the list.
    val suggestion: Charge? get() = Charge.all.firstOrNull { !isFiled(it) && !it.isSealed }

    /// Everything that the rest of the save already knows. Safe to call at any time.
    fun read(save: SaveData) {
        raise(Tally.layer, save.breachBestLayer)
        // Older saves kept no count: whoever got to layer n broke at least the cores above it.
        raise(Tally.cores, save.breachBestLayer - 1)
        raise(Tally.jobs, max(save.campaignProgress, save.takedown.finished))
        for (corp in Corp.entries) { if (save.takedown.isDone(corp.boss)) { raise(Tally.boss(corp), 1) } }
        raise(Tally.alerts, save.takedown.fullAlert.size)
        raise(Tally.stars, max(save.campaignStars.sum(), save.takedown.totalStars))
        raise(Tally.streak, save.dailyStreak)
        raise(Tally.rules, rules.size)
        raise(Tally.contracts, save.protocolBestLayer - 1)
        raise(Tally.maxedTracks, CyberdeckUpgrade.entries.count { it.isMaxed(save.cyberdeck) })
        raise(Tally.looks, listOf(save.equippedTrailID !in listOf("comet", "none"), save.equippedGlyphID != "classic",
            save.equippedCoreID != "data", save.equippedPaletteID != "classic").count { it })
        raise(Tally.classicScore, save.highScores.maxOfOrNull { it.score } ?: 0)
    }
}

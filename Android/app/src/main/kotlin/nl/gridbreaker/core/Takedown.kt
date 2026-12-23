package nl.gridbreaker.core

import kotlin.math.*

// TAKEDOWN: the campaign, played with the line of BREACH. Four corps with three jobs and
// a boss each. Every job adds one rule and takes one of the boss's defences offline. The
// design is in docs/TAKEDOWN.md; scripts/breach/takedown.mjs holds the same numbers.

enum class Corp {
    halcyon, helix, aurum, kryos;

    val id: String get() = name
    /// The name on every screen.
    val label: String get() = name.uppercase()

    val trade: String get() {
        when (this) {
            halcyon -> return "Surveillance"
            helix -> return "Living code"
            aurum -> return "Private banking"
            kryos -> return "Cold storage"
        }
    }

    val line: String get() {
        when (this) {
            halcyon -> return "They watch nine billion people. Go look back."
            helix -> return "Their security has a pulse. And an appetite."
            aurum -> return "Every vault opens for the right pattern."
            kryos -> return "Whole cities on ice. Bring heat."
        }
    }

    val weapon: StolenWeapon get() {
        when (this) {
            halcyon -> return overseer
            helix -> return fang
            aurum -> return touch
            kryos -> return stasis
        }
    }

    val jobs: List<TakedownJob> get() = TakedownJob.all.filter { it.corp == this && !it.isBoss }
    val boss: TakedownJob get() = TakedownJob.all.first { it.corp == this && it.isBoss }
}

/// What a beaten boss leaves behind. One comes along to any fight.
enum class StolenWeapon {
    overseer, fang, touch, stasis;

    val id: String get() = name

    val title: String get() {
        when (this) {
            overseer -> return "OVERSEER"
            fang -> return "HYDRA FANG"
            touch -> return "GOLDEN TOUCH"
            stasis -> return "STASIS"
        }
    }

    val detail: String get() {
        when (this) {
            overseer -> return "At 5 links the world slows down for a moment."
            fang -> return "Lines of 4 or more bite two extra daemons."
            touch -> return "The first daemon of every line turns to gold and pays 1 second of RAM."
            stasis -> return "Once per fight, a cut freezes and your line survives."
        }
    }
}

/// What a boss can lose before the fight, one per job.
enum class BossDefence {
    unblinking, shield, secondEye, venom, dark, brood,
    hidden, interest, tripwires, armour, drift, snaps;

    val id: String get() = name

    val title: String get() {
        when (this) {
            unblinking -> return "Never blinks"
            shield -> return "Number shield"
            secondEye -> return "Second eye"
            venom -> return "Venom trail"
            dark -> return "Fights in the dark"
            brood -> return "Calls its brood"
            hidden -> return "Hidden combination"
            interest -> return "Compound interest"
            tripwires -> return "Tripwires"
            armour -> return "Ice armour"
            drift -> return "Sliding floor"
            snaps -> return "Cold snaps"
        }
    }

    /// What changes in the boss fight once this is gone.
    fun offline(boss: String): String {
        when (this) {
            unblinking -> return "$boss blinks now. Blinks take double damage."
            shield -> return "The shield is gone."
            secondEye -> return "One eye left."
            venom -> return "$boss no longer leaves firewalls behind."
            dark -> return "The lights stay on."
            brood -> return "$boss fights alone."
            hidden -> return "The combination of $boss stays in view."
            interest -> return "$boss no longer heals behind closed doors."
            tripwires -> return "The tripwires are gone."
            armour -> return "No more ice to soak up your hits."
            drift -> return "The floor stands still."
            snaps -> return "$boss can no longer freeze you."
        }
    }
}

data class TakedownJob(
    /// 1-based. Four per corp, the boss last, so ids match the sixteen cores of old.
    val id: Int,
    val corp: Corp,
    val name: String,
    val rule: Rule,
    val columns: Int,
    /// The BREACH layer whose pace and pieces this job borrows.
    val tier: Int,
    val goal: Int,
    val unit: String,
    /// Seconds to beat for the third star.
    val par: Int,
    val verb: String,
    val detail: String,
    /// One line above the board during the first seconds.
    val hint: String,
    /// The boss defence that goes offline; nil for a boss.
    var defence: BossDefence? = null,
    /// Overrides on `TakedownJob.baseConfig`.
    val tune: (BreachConfig) -> Unit = {},
) {
    enum class Rule {
        courier, tumbler, lights, infection, dark, brood,
        pattern, interest, tripwire, thaw, drift, snap,
        argus, hydra, midas, zero;
    }

    val isBoss: Boolean get() = defence == null
    val countsDamage: Boolean get() = unit == "damage"

    override fun equals(other: Any?) = other is TakedownJob && other.id == id
    override fun hashCode() = id

    val config: BreachConfig get() {
        val c = baseConfig
        tune(c)
        return c
    }

    /// One star for the job, one for never being cut, one for beating par.
    fun stars(won: Boolean, cuts: Int, seconds: Double): Int {
        return if (won) 1 + (if (cuts == 0) 1 else 0) + (if (seconds <= par.toDouble()) 1 else 0) else 0
    }

    /// Credits, before the Salvage bonus. A lost job still pays for what got done.
    fun credits(progress: Double, newStars: Int): Double {
        return (if (isBoss) 140.0 else 70.0) * max(0.0, min(1.0, progress)) + 40.0 * newStars.toDouble()
    }

    companion object {
        fun job(id: Int): TakedownJob? = all.firstOrNull { it.id == id }
        /// Jobs are short, so the clock is kinder than in a run, and lanes only come from rules.
        val baseConfig: BreachConfig get() {
            val c = BreachConfig()
            c.ramBase = 24.0
            c.drain = 0.72
            c.sweepFrom = 99
            return c
        }
        val all: List<TakedownJob> = listOf(TakedownJob(id = 1, corp = halcyon, name = "DEAD DROP", rule = courier,
            columns = 4, tier = 1, goal = 44, unit = "data", par = 30,
            verb = "Carry the packet from IN to OUT in one line.",
            detail = "Every daemon on the way makes it worth more.", hint = "Start on IN, end on OUT",
            defence = unblinking, tune = { it.firewallChance = 0.08 }),
            TakedownJob(id = 2, corp = halcyon, name = "TUMBLERS", rule = tumbler, columns = 4,
                tier = 2, goal = 8, unit = "tumblers", par = 32,
                verb = "Let go at exactly the number in the lock.",
                detail = "A closed loop opens any number.",
                hint = "Big number = links you need", defence = shield,
                tune = { it.firewallChance = 0.05 }),
            TakedownJob(id = 3, corp = halcyon, name = "SEARCHLIGHT",
                rule = lights, columns = 5, tier = 2, goal = 1300,
                unit = "damage", par = 34,
                verb = "Keep your fingertip out of the light.",
                detail = "Daemons caught in the light hit twice as hard.", hint = "Fingertip out of the light", defence = secondEye, tune = { it.firewallChance = 0.03 }), TakedownJob(id = 4, corp = halcyon, name = "ARGUS", rule = argus, columns = 5, tier = 3, goal = 3200, unit = "damage", par = 60, verb = "The eye follows your finger. Stay ahead of it.", detail = "Hit it between looks.", hint = "It hunts your fingertip", tune = { it.firewallChance = 0.03 }), TakedownJob(id = 5, corp = helix, name = "QUARANTINE", rule = infection, columns = 5, tier = 2, goal = 44, unit = "spores", par = 34, verb = "Close a loop to burn every spore on the grid.", detail = "They spread. Wait for more, but not too long.", hint = "Loop: end where you began", defence = venom, tune = { it.firewallChance = 0.0; it.heatPerLink = 0.0; it.targetBase = 9.0; it.armoredChance = 0.0; it.cacheChance = 0.03; it.spawn = 0.3 }), TakedownJob(id = 6, corp = helix, name = "THE NEST", rule = dark, columns = 5, tier = 2, goal = 1500, unit = "damage", par = 34, verb = "No lights. Your line is the lamp.", detail = "A pulse shows the whole floor every few seconds.", hint = "Remember what the pulse shows", defence = dark, tune = { it.firewallChance = 0.10; it.firewallLife = 5.5 }), TakedownJob(id = 7, corp = helix, name = "BROOD", rule = brood, columns = 5, tier = 2, goal = 150, unit = "segments", par = 28, verb = "Start at the bright tail and follow the body.", detail = "Take a whole hatchling in one line and it counts double.", hint = "Start at the ringed tail", defence = brood, tune = { it.firewallChance = 0.03; it.armoredChance = 0.0 }), TakedownJob(id = 8, corp = helix, name = "HYDRA", rule = hydra, columns = 5, tier = 3, goal = 5000, unit = "damage", par = 50, verb = "Strip the body from the tail, then hit the heart.", detail = "Never touch the head.", hint = "Tail first. Never the head", tune = { it.firewallChance = 0.0; it.armoredChance = 0.0; it.targetBase = 6.0 }), TakedownJob(id = 9, corp = aurum, name = "COMBINATION", rule = pattern, columns = 4, tier = 2, goal = 36, unit = "keys", par = 38, verb = "Watch the keys light up, then draw them in that order.", detail = "The order hides. A wrong key costs a second and shows it again.", hint = "Watch, then draw 1, 2, 3", defence = hidden, tune = { it.firewallChance = 0.03; it.armoredChance = 0.0; it.targetBase = 4.0 }), TakedownJob(id = 10, corp = aurum, name = "INTEREST", rule = interest, columns = 5, tier = 2, goal = 150, unit = "gold", par = 40, verb = "Bars grow until they are gone. Cash in late.", detail = "Three bars in one line count double.", hint = "Higher numbers pay more", defence = interest, tune = { it.firewallChance = 0.07; it.armoredChance = 0.0; it.cacheChance = 0.0; it.targetBase = 4.0 }), TakedownJob(id = 11, corp = aurum, name = "TRIPWIRE", rule = tripwire, columns = 5, tier = 2, goal = 2400, unit = "damage", par = 28, verb = "Let go just before a tripwire fires through your line.", detail = "Playing it safe hardly leaves a scratch.", hint = "Let go when your line turns gold", defence = tripwires, tune = { it.firewallChance = 0.02; it.clutchWindow = 0.6; it.sweepWarn = 1.4 }), TakedownJob(id = 12, corp = aurum, name = "MIDAS", rule = midas, columns = 5, tier = 3, goal = 3200, unit = "damage", par = 48, verb = "Draw the combination, then empty the vault.", detail = "While it stands open, everything turns to gold.", hint = "Open it with the keys first", tune = { it.firewallChance = 0.03; it.armoredChance = 0.0 }), TakedownJob(id = 13, corp = kryos, name = "THAW", rule = thaw, columns = 5, tier = 2, goal = 36, unit = "blocks", par = 38, verb = "Set lines off beside the ice.", detail = "It takes two blasts. Lines of 5 or more melt it at once.", hint = "Lines only melt ice beside them", defence = armour, tune = { it.firewallChance = 0.02; it.armoredChance = 0.0; it.targetBase = 7.0 }), TakedownJob(id = 14, corp = kryos, name = "DRIFT", rule = drift, columns = 5, tier = 2, goal = 1500, unit = "damage", par = 40, verb = "The floor slides. Catch what comes past.", detail = "A row you hold stands still.", hint = "Hold a row to stop it", defence = drift, tune = { it.firewallChance = 0.07 }), TakedownJob(id = 15, corp = kryos, name = "COLD SNAP", rule = snap, columns = 5, tier = 2, goal = 1500, unit = "damage", par = 32, verb = "When it freezes, hold still.", detail = "A line that sits out a freeze counts double.", hint = "Frost means: stop moving", defence = snaps, tune = { it.firewallChance = 0.04 }), TakedownJob(id = 16, corp = kryos, name = "ZERO", rule = zero, columns = 5, tier = 3, goal = 4500, unit = "damage", par = 50, verb = "Keep hitting it. Every hit burns hotter.", detail = "Leave it alone and it cools down and heals.", hint = "Lines of 3 or more heat it up", tune = { it.firewallChance = 0.04 }))
    }
}

/// What a player brings into a job.
data class TakedownLoadout(
    val exploits: Map<BreachExploit, Int> = mapOf(),
    val weapon: StolenWeapon? = null,
    /// Boss defences that are still online.
    val defences: Set<BossDefence> = setOf(),
)

/// Everything the campaign remembers. Stars never buy power, only cosmetics.
data class TakedownSave(
    /// Best stars per job, indexed by `job.id - 1`.
    var stars: MutableList<Int> = MutableList(TakedownJob.all.size) { 0 },
    /// Bosses beaten with every defence online.
    var fullAlert: MutableSet<Int> = mutableSetOf(),
    /// Exploits kept per corp: corp id, then exploit id, then level.
    var loot: MutableMap<String, MutableMap<String, Int>> = mutableMapOf(),
    var weapon: StolenWeapon? = null,
    /// Lessons that have been given (`JobLesson.id`), so time slows down for each only once.
    var taught: MutableSet<String> = mutableSetOf(),
    /// Fights started, so every offer of exploits is a different one.
    var attempts: Int = 0,
) {
    fun stars(job: TakedownJob): Int = if (stars.indices.contains(job.id - 1)) stars[job.id - 1] else 0
    fun isDone(job: TakedownJob): Boolean = stars(job) > 0
    val totalStars: Int get() = stars.sum()
    val finished: Int get() = TakedownJob.all.filter(::isDone).size
    val isComplete: Boolean get() = finished == TakedownJob.all.size

    val weapons: List<StolenWeapon> get() = Corp.entries.filter { isDone(it.boss) }.map { it.weapon }
    fun defences(corp: Corp): Set<BossDefence> = corp.jobs.filter { !isDone(it) }.mapNotNull { it.defence }.toSet()

    fun exploits(corp: Corp): Map<BreachExploit, Int> {
        val out: MutableMap<BreachExploit, Int> = mutableMapOf()
        for ((key, level) in loot[corp.id] ?: mutableMapOf()) {
            BreachExploit.entries.firstOrNull { it.name == key }?.let { out[it] = level }
        }
        return out
    }

    fun loadout(job: TakedownJob, fullAlert: Boolean = false): TakedownLoadout {
        return TakedownLoadout(exploits = exploits(job.corp),
            weapon = weapon?.takeIf { weapons.contains(it) },
            defences = when {
                !job.isBoss -> setOf()
                fullAlert -> job.corp.jobs.mapNotNull { it.defence }.toSet()
                else -> defences(job.corp)
            })
    }

    /// Banks a won fight. Returns whether it was the first win.
    fun bank(job: TakedownJob, earned: Int, fullAlert: Boolean): Boolean {
        if (earned <= 0) return false
        val first = !isDone(job)
        while (stars.size < job.id) { stars.add(0) }
        stars[job.id - 1] = max(stars[job.id - 1], min(3, earned))
        if (job.isBoss) {
            if (fullAlert) { this.fullAlert.add(job.id) }
            if (first) { weapon = job.corp.weapon }
        }
        return first
    }

    /// Three exploits to choose from after a job.
    fun offer(job: TakedownJob): List<BreachExploit> {
        val owned = exploits(job.corp)
        var rng = SeededRNG(seed = (job.id * 97 + attempts).toULong())
        val pool = BreachExploit.entries.filter { (owned[it] ?: 0) < it.maxLevel }.toMutableList()
        var picks: MutableList<BreachExploit> = mutableListOf()
        while (picks.size < 3 && !pool.isEmpty()) { picks.add(pool.removeAt(rng.index(pool.size))) }
        return picks
    }

    fun keep(exploit: BreachExploit, corp: Corp) {
        val kept = loot.getOrPut(corp.id) { mutableMapOf() }
        kept[exploit.name] = (kept[exploit.name] ?: 0) + 1
    }
}

// extension TakedownSave {
// }

// extension BreachExploit {
/// Some exploits recharge per layer or per run. In the campaign that is once per job.
val BreachExploit.jobDetail: String get() {
    when (this) {
        ghost -> return "Pass through one firewall per job."
        reboot -> return "Once per job: survive running out of RAM."
        else -> return detail
    }
}
// }

package nl.gridbreaker.core

import kotlin.math.max
import kotlin.math.min

// A PROTOCOL run on the BREACH engine: which job comes next, how hard it is, and what it is
// worth. The jobs themselves play by TakedownRules.kt. Mirrors scripts/breach/protocol.mjs,
// including the order of random draws; `check` in Android/desk replays recorded runs to
// prove it.

/// `cleared`: ids of the jobs beaten in the campaign.
fun BreachEngine(cleared: Set<Int>, deck: BreachDeck, seed: ULong): BreachEngine =
    BreachEngine(seed, deck, TakedownJob.baseConfig).apply {
        contract = ProtocolRun(cleared)
        planContract()
        nextContract()
    }

private fun BreachEngine.drawJob(boss: Boolean): TakedownJob {
    val run = contract!!
    val bag = (if (boss) run.bossBag else run.jobBag).ifEmpty { run.pool.filter { it.isBoss == boss } }
    val last = if (boss) run.lastBoss else run.lastJob
    val choice = if (bag.size > 1) bag.filter { it.id != last } else bag
    val job = choice[randomInt(choice.size)]
    val rest = bag.filter { it.id != job.id }
    if (boss) {
        run.bossBag = rest
        run.lastBoss = job.id
    } else {
        run.jobBag = rest
        run.lastJob = job.id
    }
    return job
}

/// Draws the job after this one, so the draft can say what is coming.
fun BreachEngine.planContract() {
    val run = contract!!
    val depth = run.depth + 1; val boss = depth % ProtocolRun.bossEvery == 0
    val job = drawJob(boss)
    val growth = power(if (job.countsDamage) ProtocolRun.damageGrowth else ProtocolRun.countGrowth, depth - 1)
    val share = if (boss) ProtocolRun.bossShare else ProtocolRun.jobShare
    // The first boss has lost its defences; every next one keeps one more.
    val defences = if (boss) job.corp.jobs.mapNotNull { it.defence }.toMutableList() else mutableListOf()
    val keep = if (boss) min(3, depth / ProtocolRun.bossEvery - 1) else 0
    while (defences.size > keep) { defences.removeAt(randomInt(defences.size)) }
    run.next = ProtocolRun.Turn(job.copy(goal = max(1, (job.goal.toDouble() * share * growth).rounded().toInt()),
        tier = job.tier + depth - 1), defences.toSet())
}

/// Puts that job on the board. RAM, exploits, heat and the weapon carry on.
fun BreachEngine.nextContract() {
    val run = contract ?: return
    val turn = run.next ?: return
    run.next = null
    run.depth += 1
    run.reach = 0
    run.cutsBefore = stats.cuts
    config = turn.job.config
    nodes = mutableListOf()
    chain = mutableListOf()
    holding = false
    inside = -1
    sweeps = mutableListOf()
    spawnTimer = 0.0
    phaseTimer = 0.0
    phase = BreachPhase.play
    start(turn.job, TakedownLoadout(exploits = exploits, weapon = run.weapon, defences = turn.defences))
}

/// Points follow the job: healing never takes any back, and damage beside the point earns none.
fun BreachEngine.countContract() {
    val run = contract ?: return; val job = job ?: return
    if (coreMax <= 0) return
    run.reach = max(run.reach, run.worth(job) * (coreMax - core) / coreMax)
    score = run.banked + run.reach
}

/// Banks a finished job. Returns the bonus for staying uncut.
fun BreachEngine.finishContract(): Int {
    val run = contract ?: return 0; val job = job ?: return 0
    val worth = run.worth(job)
    val bonus = if (stats.cuts == run.cutsBefore) (worth.toDouble() * ProtocolRun.cleanShare).rounded().toInt() else 0
    run.banked += worth + bonus
    run.reach = 0
    score = run.banked
    ram = min(ramMax, ram + ProtocolRun.refill)
    if (job.isBoss) { run.weapon = job.corp.weapon }
    return bonus
}

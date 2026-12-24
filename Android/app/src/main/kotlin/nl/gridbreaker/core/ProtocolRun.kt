package nl.gridbreaker.core

/// PROTOCOL: a run of TAKEDOWN jobs. Every layer is another job, an exploit in between, a
/// boss every fourth layer, until the RAM is gone. This is what the run keeps track of next
/// to the job on the board; ProtocolRules.kt moves it along. The numbers come from
/// scripts/breach/protocol.mjs, where bots tuned them.
data class ProtocolRun(
    /// Everything that can come up.
    val pool: List<TakedownJob>,
    /// Which job this is, from 1.
    var depth: Int = 0,
    /// Each job comes by once before any returns.
    var jobBag: List<TakedownJob> = listOf(),
    var bossBag: List<TakedownJob> = listOf(),
    var lastJob: Int? = null,
    var lastBoss: Int? = null,
    /// The job after this one, known as soon as the draft opens.
    var next: Turn? = null,
    /// Points of finished jobs, and the most that the current one has been worth so far.
    var banked: Int = 0,
    var reach: Int = 0,
    var cutsBefore: Int = 0,
    /// Taken from the last boss that went down.
    var weapon: StolenWeapon? = null,
) {
    data class Turn(
        val job: TakedownJob,
        /// Boss defences that are online.
        val defences: Set<BossDefence>,
    )

    constructor(cleared: Set<Int>) : this(TakedownJob.all.filter { it.id in open || it.id in cleared })

    fun worth(job: TakedownJob): Int = (firstWorth + worthStep * (depth - 1)) * (if (job.isBoss) bossWorth else 1)

    companion object {
        const val bossEvery = 4
        /// Seconds of RAM for a finished job.
        const val refill = 12.0
        /// The part of its campaign goal a job starts with.
        const val jobShare = 0.45
        const val bossShare = 0.42
        /// How a goal grows per layer. Exploits add damage, but they do not carry packets.
        const val damageGrowth = 1.13
        const val countGrowth = 1.05
        /// Points for the first job, and what every next one is worth more.
        const val firstWorth = 500
        const val worthStep = 100
        const val bossWorth = 2
        /// Extra for a job without a single cut.
        const val cleanShare = 0.25
        /// Jobs that are always in. The others join once they are beaten in the campaign.
        val open: Set<Int> = setOf(1, 2, 3, 4)
    }
}

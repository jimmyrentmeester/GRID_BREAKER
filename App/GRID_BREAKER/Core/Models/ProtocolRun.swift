import Foundation

/// PROTOCOL: a run of TAKEDOWN jobs. Every layer is another job, an exploit in between, a
/// boss every fourth layer, until the RAM is gone. This is what the run keeps track of next
/// to the job on the board; Core/Engine/ProtocolRules.swift moves it along. The numbers come
/// from scripts/breach/protocol.mjs, where bots tuned them.
struct ProtocolRun: Sendable, Equatable {
    static let bossEvery = 4
    /// Seconds of RAM for a finished job.
    static let refill = 12.0
    /// The part of its campaign goal a job starts with.
    static let jobShare = 0.45, bossShare = 0.42
    /// How a goal grows per layer. Exploits add damage, but they do not carry packets.
    static let damageGrowth = 1.13, countGrowth = 1.05
    /// Points for the first job, and what every next one is worth more.
    static let worth = 500, worthStep = 100
    static let bossWorth = 2
    /// Extra for a job without a single cut.
    static let cleanShare = 0.25

    /// Jobs that are always in. The others join once they are beaten in the campaign.
    static let open: Set<Int> = [1, 2, 3, 4]

    struct Turn: Sendable, Equatable {
        var job: TakedownJob
        /// Boss defences that are online.
        var defences: Set<BossDefence>
    }

    /// Everything that can come up.
    let pool: [TakedownJob]
    /// Which job this is, from 1.
    var depth = 0
    /// Each job comes by once before any returns.
    var jobBag: [TakedownJob] = [], bossBag: [TakedownJob] = []
    var lastJob: Int?, lastBoss: Int?
    /// The job after this one, known as soon as the draft opens.
    var next: Turn?
    /// Points of finished jobs, and the most that the current one has been worth so far.
    var banked = 0, reach = 0
    var cutsBefore = 0
    /// Taken from the last boss that went down.
    var weapon: StolenWeapon?

    init(cleared: Set<Int>) {
        pool = TakedownJob.all.filter { Self.open.contains($0.id) || cleared.contains($0.id) }
    }

    func worth(of job: TakedownJob) -> Int {
        (Self.worth + Self.worthStep * (depth - 1)) * (job.isBoss ? Self.bossWorth : 1)
    }
}

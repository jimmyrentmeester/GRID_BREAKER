import Foundation

// A PROTOCOL run on the BREACH engine: which job comes next, how hard it is, and what it is
// worth. The jobs themselves play by TakedownRules.swift. Mirrors scripts/breach/protocol.mjs,
// including the order of random draws; scripts/enginecheck/protocol.swift replays recorded
// runs to prove it.

extension BreachEngine {
    /// `cleared`: ids of the jobs beaten in the campaign.
    init(protocolRun cleared: Set<Int>, deck: BreachDeck, seed: UInt64) {
        self.init(seed: seed, deck: deck, config: TakedownJob.baseConfig)
        contract = ProtocolRun(cleared: cleared)
        planContract()
        nextContract()
    }

    private mutating func drawJob(boss: Bool) -> TakedownJob {
        var bag = boss ? contract!.bossBag : contract!.jobBag
        if bag.isEmpty { bag = contract!.pool.filter { $0.isBoss == boss } }
        let last = boss ? contract!.lastBoss : contract!.lastJob
        let choice = bag.count > 1 ? bag.filter { $0.id != last } : bag
        let job = choice[randomInt(choice.count)]
        bag.removeAll { $0.id == job.id }
        if boss {
            contract!.bossBag = bag
            contract!.lastBoss = job.id
        } else {
            contract!.jobBag = bag
            contract!.lastJob = job.id
        }
        return job
    }

    /// Draws the job after this one, so the draft can say what is coming.
    mutating func planContract() {
        let depth = contract!.depth + 1, boss = depth % ProtocolRun.bossEvery == 0
        var job = drawJob(boss: boss)
        let growth = power(job.countsDamage ? ProtocolRun.damageGrowth : ProtocolRun.countGrowth, depth - 1)
        job.goal = max(1, Int((Double(job.goal) * (boss ? ProtocolRun.bossShare : ProtocolRun.jobShare) * growth).rounded()))
        job.tier += depth - 1
        // The first boss has lost its defences; every next one keeps one more.
        var defences = boss ? job.corp.jobs.compactMap(\.defence) : []
        let keep = boss ? min(3, depth / ProtocolRun.bossEvery - 1) : 0
        while defences.count > keep { defences.remove(at: randomInt(defences.count)) }
        contract!.next = .init(job: job, defences: Set(defences))
    }

    /// Puts that job on the board. RAM, exploits, heat and the weapon carry on.
    mutating func nextContract() {
        guard let turn = contract?.next else { return }
        contract!.next = nil
        contract!.depth += 1
        contract!.reach = 0
        contract!.cutsBefore = stats.cuts
        config = turn.job.config
        nodes = []
        chain = []
        holding = false
        inside = -1
        sweeps = []
        spawnTimer = 0
        phaseTimer = 0
        phase = .play
        start(turn.job, TakedownLoadout(exploits: exploits, weapon: contract!.weapon, defences: turn.defences))
    }

    /// Points follow the job: healing never takes any back, and damage beside the point earns none.
    mutating func countContract() {
        guard let run = contract, let job, coreMax > 0 else { return }
        let reach = max(run.reach, run.worth(of: job) * (coreMax - core) / coreMax)
        contract!.reach = reach
        score = run.banked + reach
    }

    /// Banks a finished job. Returns the bonus for staying uncut.
    mutating func finishContract() -> Int {
        guard let run = contract, let job else { return 0 }
        let worth = run.worth(of: job)
        let bonus = stats.cuts == run.cutsBefore ? Int((Double(worth) * ProtocolRun.cleanShare).rounded()) : 0
        contract!.banked += worth + bonus
        contract!.reach = 0
        score = contract!.banked
        ram = min(ramMax, ram + ProtocolRun.refill)
        if job.isBoss { contract!.weapon = job.corp.weapon }
        return bonus
    }
}

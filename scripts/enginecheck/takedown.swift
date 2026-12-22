import Foundation

// Replays recorded bot games of every TAKEDOWN rule through the Swift engine and demands
// the state the reference (scripts/breach/takedown.mjs) had at every checkpoint. Then the
// campaign save: unlocking, loot, weapons and stars.

struct Golden: Decodable {
    struct Run: Decodable {
        struct Final: Decodable { let won: Bool; let core, cuts, bestChain: Int; let clock, ram: Double }
        let job: Int
        let seed: UInt64
        let weapon: String?
        let defences: [String]
        let exploits: [String: Int]
        let ops: [[Double]]
        let checks: [[Double]]
        let final: Final
    }
    let dt: Double
    let runs: [Run]
}

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if !ok { failures += 1; print("  FAIL \(message)") }
}
func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

let path = "scripts/enginecheck/takedown_golden.json"
let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
var seen = Set<Int>()
var gains = 0

for run in golden.runs {
    guard let job = TakedownJob.job(run.job) else { check(false, "job \(run.job) is missing"); continue }
    seen.insert(run.job)
    var exploits: [BreachExploit: Int] = [:]
    for (key, level) in run.exploits { exploits[BreachExploit(rawValue: key)!] = level }
    let loadout = TakedownLoadout(exploits: exploits, weapon: run.weapon.flatMap(StolenWeapon.init),
                                  defences: Set(run.defences.compactMap(BossDefence.init)))
    check(loadout.defences.count == run.defences.count, "\(job.name): unknown defence in the recording")
    var engine = BreachEngine(job: job, loadout: loadout, seed: run.seed)
    var next = 0
    var drifted = false
    for (i, op) in run.ops.enumerated() {
        var events: [BreachEvent] = []
        switch Int(op[0]) {
        case 0: for _ in 0..<Int(op[1]) { events += engine.tick(golden.dt) }
        case 1: events = engine.press(x: op[1], y: op[2])
        case 2: events = engine.move(x: op[1], y: op[2])
        default: events = engine.release()
        }
        for case let .detonated(blast) in events { gains += blast.gain }
        guard !drifted, next < run.checks.count, Int(run.checks[next][0]) == i + 1 else { continue }
        let c = run.checks[next]
        next += 1
        let hash = engine.nodes.reduce(7) { ($0 * 31 + $1.cell * 7 + $1.id) % 1_000_003 }
        let same = engine.core == Int(c[1]) && engine.nodes.count == Int(c[2]) && engine.chain.count == Int(c[3])
            && close(engine.ram, c[4]) && close(engine.heat, c[5]) && engine.stats.cuts == Int(c[6]) && hash == Int(c[7])
        if !same {
            drifted = true
            check(false, "\(job.name) seed \(run.seed) drifts at step \(i + 1): expected \(c), got core \(engine.core) nodes "
                  + "\(engine.nodes.count) chain \(engine.chain.count) ram \(engine.ram) heat \(engine.heat) cuts \(engine.stats.cuts) hash \(hash)")
        }
    }
    let f = run.final
    check(next == run.checks.count, "\(job.name): \(next) of \(run.checks.count) checkpoints seen")
    check((engine.phase == .won) == f.won && engine.core == f.core && close(engine.clock, f.clock) && close(engine.ram, f.ram)
          && engine.stats.cuts == f.cuts && engine.stats.bestChain == f.bestChain,
          "\(job.name) seed \(run.seed): final state differs")
}
check(seen.count == 16, "every job is covered")
print("  \(golden.runs.count) games, \(golden.runs.reduce(0) { $0 + $1.ops.count }) inputs")

// The examples in the briefings: every job has one, and it shows the job done right.
let demos = TakedownDemo.read(try Data(contentsOf: URL(fileURLWithPath: "App/GRID_BREAKER/takedown_demos.json")))
for job in TakedownJob.all {
    check(job.steps().count == 3, "\(job.name) explains itself in three steps")
    guard let demo = demos[job.id] else { check(false, "\(job.name) has no example"); continue }
    var engine = BreachEngine(job: job, loadout: TakedownLoadout(), seed: demo.seed), pilot = DemoPilot(demo)
    var good = 0, slips = 0
    while !pilot.isDone {
        for event in pilot.advance(&engine) {
            switch event {
            case let .detonated(blast): if blast.good { good += 1 } else { slips += 1 }
            case .cut, .job(.jammed), .job(.wrongKey), .job(.packetDropped), .job(.clanked), .job(.overrun): slips += 1
            default: break
            }
        }
    }
    check(good >= 3 && slips == 0 && engine.phase == .play, "\(job.name): the example has \(good) good lines and \(slips) slips")
}

// The structure of the campaign.
check(TakedownJob.all.map(\.id) == Array(1...16), "ids run from 1 to 16")
for corp in Corp.allCases {
    check(corp.jobs.count == 3 && corp.boss.isBoss, "\(corp.name) has three jobs and a boss")
    check(Set(corp.jobs.compactMap(\.defence)).count == 3, "\(corp.name): each job takes its own defence")
}

var save = TakedownSave()
let argus = Corp.halcyon.boss
check(save.loadout(for: argus).defences.count == 3, "a boss starts with every defence")
check(save.bank(Corp.halcyon.jobs[0], stars: 2, fullAlert: false), "a first win is a first win")
check(!save.bank(Corp.halcyon.jobs[0], stars: 1, fullAlert: false), "and only once")
check(save.stars(Corp.halcyon.jobs[0]) == 2, "a worse run never takes a star")
check(save.loadout(for: argus).defences == [.shield, .secondEye], "a job takes its defence offline")
check(!save.bank(argus, stars: 0, fullAlert: false) && save.weapons.isEmpty, "a lost fight gives nothing")
_ = save.bank(argus, stars: 1, fullAlert: false)
check(save.weapons == [.overseer] && save.weapon == .overseer, "a beaten boss gives its weapon")
check(save.loadout(for: argus, fullAlert: true).defences.count == 3, "full alert brings every defence back")
check(save.loadout(for: Corp.helix.jobs[0]).defences.isEmpty, "a job has no defences")

let offer = save.offer(for: Corp.helix.jobs[0])
check(offer.count == 3 && Set(offer).count == 3, "three different exploits on offer")
save.keep(.reboot, in: .helix)
check(save.exploits(in: .helix) == [.reboot: 1] && save.exploits(in: .aurum).isEmpty, "loot stays in its corp")
for n in 0..<40 { save.attempts = n; check(!save.offer(for: Corp.helix.jobs[1]).contains(.reboot), "maxed exploits are not offered") }

let round = try JSONDecoder().decode(TakedownSave.self, from: JSONEncoder().encode(save))
check(round == save, "the campaign survives a round trip")
let odd = try JSONDecoder().decode(TakedownSave.self, from: Data(#"{"stars":[3],"weapon":"laser","loot":7}"#.utf8))
check(odd.stars.count == 16 && odd.stars[0] == 3 && odd.weapon == nil && odd.loot.isEmpty, "bad fields cost only themselves")

print(failures == 0 ? "  OK" : "  \(failures) failed")
exit(failures == 0 ? 0 : 1)

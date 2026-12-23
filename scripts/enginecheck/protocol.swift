import Foundation

// Replays recorded PROTOCOL runs through the Swift engine and demands the state the reference
// (scripts/breach/protocol.mjs) had at every checkpoint, the same jobs, the same exploits on
// offer. Then the promises of the mode: bosses, defences, weapons, points.
//
//   scripts/enginecheck/run.sh protocol

struct Golden: Decodable {
    struct Deck: Decodable { let ramBonus, linkBonus, feverBonus: Double; let ghosts: Int }
    struct Job: Decodable { let id, goal: Int; let up: [String] }
    struct Final: Decodable {
        let over: Bool
        let score, layer, cuts, bestChain: Int
        let clock, ram: Double
        let weapon: String?
    }
    struct Run: Decodable {
        let seed: UInt64
        let cleared: [Int]
        let deck: Deck
        let ops, checks: [[Double]]
        let drafts: [[String]]
        let jobs: [Job]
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

let path = "scripts/enginecheck/protocol_golden.json"
let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: URL(fileURLWithPath: path)))

for run in golden.runs {
    let deck = BreachDeck(ramBonus: run.deck.ramBonus, linkBonus: run.deck.linkBonus,
                          ghosts: run.deck.ghosts, feverBonus: run.deck.feverBonus)
    var engine = BreachEngine(protocolRun: Set(run.cleared), deck: deck, seed: run.seed)
    var next = 0, drifted = false
    var drafts: [[String]] = []
    func onBoard() -> (Int, Int, [String]) {
        (engine.job?.id ?? 0, engine.coreMax, (engine.rule?.up.map(\.rawValue) ?? []).sorted())
    }
    var jobs = [onBoard()]
    for (i, op) in run.ops.enumerated() {
        var events: [BreachEvent] = []
        switch Int(op[0]) {
        case 0: for _ in 0..<Int(op[1]) { events += engine.tick(golden.dt) }
        case 1: events = engine.press(x: op[1], y: op[2])
        case 2: events = engine.move(x: op[1], y: op[2])
        case 3: events = engine.release()
        default:
            let promised = engine.contract?.next?.job.id
            events = engine.pick(Int(op[1]))
            jobs.append(onBoard())
            check(promised == engine.job?.id, "the job that was announced is the one that comes")
        }
        if events.contains(.draftReady) { drafts.append(engine.draft.map(\.rawValue)) }
        check(!events.contains(.job(.won)), "a job never ends the run")
        guard !drifted, next < run.checks.count, Int(run.checks[next][0]) == i + 1 else { continue }
        let c = run.checks[next]
        next += 1
        let hash = engine.nodes.reduce(7) { ($0 * 31 + $1.cell * 7 + $1.id) % 1_000_003 }
        let depth = engine.contract?.depth ?? 0
        let same = engine.score == Int(c[1]) && depth == Int(c[2]) && engine.core == Int(c[3])
            && engine.nodes.count == Int(c[4]) && engine.chain.count == Int(c[5]) && close(engine.ram, c[6])
            && close(engine.heat, c[7]) && engine.stats.cuts == Int(c[8]) && hash == Int(c[9])
        if !same {
            drifted = true
            check(false, "seed \(run.seed) drifts at step \(i + 1) in \(engine.job?.name ?? "?"): expected \(c), got score "
                  + "\(engine.score) depth \(depth) core \(engine.core) ram \(engine.ram) hash \(hash)")
        }
    }
    check(next == run.checks.count, "seed \(run.seed): \(next) of \(run.checks.count) checkpoints seen")
    let f = run.final
    check((engine.phase == .over) == f.over && engine.score == f.score && engine.snapshot.layer == f.layer
          && close(engine.clock, f.clock) && close(engine.ram, f.ram) && engine.stats.cuts == f.cuts
          && engine.stats.bestChain == f.bestChain && engine.contract?.weapon?.rawValue == f.weapon,
          "seed \(run.seed): final state differs")
    check(drafts == run.drafts, "seed \(run.seed): other exploits on offer")
    check(jobs.map(\.0) == run.jobs.map(\.id) && jobs.map(\.1) == run.jobs.map(\.goal) && jobs.map(\.2) == run.jobs.map(\.up),
          "seed \(run.seed): other jobs, goals or defences")
    print("  seed \(run.seed): \(run.ops.count) inputs, layer \(f.layer), score \(engine.score)")
}

/// The jobs of a run that wins every one of them at once.
func tour(_ cleared: Set<Int>, _ layers: Int, seed: UInt64) -> [(job: TakedownJob, up: Int, weapon: StolenWeapon?)] {
    var engine = BreachEngine(protocolRun: cleared, deck: .starter, seed: seed)
    return (0..<layers).map { _ in
        defer {
            engine.planContract()
            _ = engine.finishContract()
            engine.nextContract()
        }
        return (engine.job!, engine.rule!.up.count, engine.rule!.weapon)
    }
}
let everything = Set(TakedownJob.all.map(\.id))
for seed in 1...20 {
    let short = tour([], 16, seed: UInt64(seed)), long = tour(everything, 16, seed: UInt64(seed))
    for (i, turn) in (short + long).enumerated() {
        check(turn.job.isBoss == (i % 4 == 3), "a boss every fourth layer")
        if !turn.job.isBoss { check(turn.up == 0, "only bosses have defences") }
    }
    check(short.allSatisfy { ProtocolRun.open.contains($0.job.id) }, "a new player only meets HALCYON")
    check(long.enumerated().filter { $0.offset % 4 == 3 }.map(\.element.up) == [0, 1, 2, 3], "every boss keeps one more defence")
    check(Set(long.filter { !$0.job.isBoss }.map(\.job.id)).count == 12, "every job comes by before one returns")
    check(zip(short, short.dropFirst()).allSatisfy { $0.job.id != $1.job.id }, "never the same job twice in a row")
    check(short[3].weapon == nil && short[4].weapon == .overseer, "a beaten boss hands over its weapon")
}

// A job without a cut pays a quarter more, one with a cut does not.
var clean = BreachEngine(protocolRun: [], deck: .starter, seed: 1), cut = clean
_ = clean.finishContract()
cut.stats.cuts += 1
_ = cut.finishContract()
check(clean.score == 625 && cut.score == 500, "points of the first job: \(clean.score) and \(cut.score)")

// The start exploit of a finished Cyberdeck upgrade comes along.
let started = BreachEngine(protocolRun: [], deck: BreachDeck(start: .buffer), seed: 1)
check(started.exploits == [.buffer: 1] && started.ramMax == TakedownJob.baseConfig.ramBase + 5 && started.ram == started.ramMax,
      "the start exploit is installed")

print(failures == 0 ? "PASS protocol" : "FAILED protocol (\(failures))")
exit(failures == 0 ? 0 : 1)

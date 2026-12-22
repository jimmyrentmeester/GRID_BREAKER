import Foundation

// Replays recorded bot runs through BreachEngine and demands the same state the
// reference engine (scripts/breach/engine.mjs) had at every checkpoint. The runs cover
// layers 1-7, a boss, the 5x5 grid, sweeps, clutches, cuts, ghosts, a circuit, Fever and a death.

struct Golden: Decodable {
    struct Run: Decodable {
        struct Deck: Decodable { let ramBonus, linkBonus, feverBonus: Double; let ghosts: Int }
        struct Final: Decodable {
            let score, layer, bestChain, circuits, fevers, cuts, clutches: Int
            let clock: Double
        }
        let seed: UInt64
        let deck: Deck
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

let path = "scripts/enginecheck/breach_golden.json"
let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: URL(fileURLWithPath: path)))

for run in golden.runs {
    var deck = BreachDeck()
    deck.ramBonus = run.deck.ramBonus
    deck.linkBonus = run.deck.linkBonus
    deck.ghosts = run.deck.ghosts
    deck.feverBonus = run.deck.feverBonus
    var engine = BreachEngine(seed: run.seed, deck: deck)
    var next = 0
    var drifted = false
    for (i, op) in run.ops.enumerated() {
        switch Int(op[0]) {
        case 0: for _ in 0..<Int(op[1]) { _ = engine.tick(golden.dt) }
        case 1: _ = engine.press(x: op[1], y: op[2])
        case 2: _ = engine.move(x: op[1], y: op[2])
        case 3: _ = engine.release()
        default: _ = engine.pick(Int(op[1]))
        }
        guard !drifted, next < run.checks.count, Int(run.checks[next][0]) == i + 1 else { continue }
        let c = run.checks[next]
        next += 1
        let same = engine.score == Int(c[1]) && engine.layer == Int(c[2]) && engine.core == Int(c[3])
            && engine.nodes.count == Int(c[4]) && engine.chain.count == Int(c[5])
            && close(engine.ram, c[6]) && close(engine.heat, c[7]) && engine.stats.cuts == Int(c[8])
        if !same {
            drifted = true
            check(false, "seed \(run.seed) drifts at step \(i + 1): expected \(c), got score "
                  + "\(engine.score) layer \(engine.layer) core \(engine.core) ram \(engine.ram)")
        }
    }
    check(next == run.checks.count, "seed \(run.seed): \(next) of \(run.checks.count) checkpoints seen")
    let f = run.final
    check(engine.score == f.score && engine.layer == f.layer && close(engine.clock, f.clock)
          && engine.stats.bestChain == f.bestChain && engine.stats.circuits == f.circuits
          && engine.stats.fevers == f.fevers && engine.stats.cuts == f.cuts
          && engine.stats.clutches == f.clutches,
          "seed \(run.seed): final state differs")
    print("  seed \(run.seed): \(run.ops.count) inputs, layer \(engine.layer), score \(engine.score)")
}

// A resting finger is safe: only entering a firewall cuts, and pausing never punishes.
var idle = BreachEngine(seed: 5)
for _ in 0..<60 { _ = idle.tick(1.0 / 60) }
if let node = idle.nodes.first(where: { $0.kind == .daemon }) {
    let x = Double(node.cell % idle.columns) + 0.5, y = Double(node.cell / idle.columns) + 0.5
    _ = idle.press(x: x, y: y)
    check(idle.chain.count == 1, "a press links the daemon under it")
    let before = idle.ram
    idle.cancelTouch()
    check(idle.chain.isEmpty && idle.ram == before && idle.score == 0, "cancelTouch is free")
} else {
    check(false, "a daemon spawns within the first second")
}

// A run so deep that every exploit is maxed out must still dive on, with an empty draft.
var endless = BreachConfig()
endless.drain = 0
endless.holdDrain = 0
endless.coreBase = 1
endless.coreGrowth = 1
endless.bossFactor = 1
var deep = BreachEngine(seed: 11, config: endless)
let allLevels = BreachExploit.allCases.reduce(0) { $0 + $1.maxLevel }
var guardrail = 0
while deep.layer < allLevels + 4 && deep.phase != .over && guardrail < 400_000 {
    guardrail += 1
    _ = deep.tick(1.0 / 60)
    if deep.phase == .draft { _ = deep.pick(0) }
    guard deep.phase == .play, let node = deep.nodes.first(where: { $0.kind == .daemon }) else { continue }
    _ = deep.press(x: Double(node.cell % deep.columns) + 0.5, y: Double(node.cell / deep.columns) + 0.5)
    _ = deep.release()
}
check(deep.layer == allLevels + 4, "stuck at layer \(deep.layer) once the exploits run out")

print(failures == 0 ? "PASS breach" : "FAILED breach (\(failures))")
exit(failures == 0 ? 0 : 1)

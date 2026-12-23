import Foundation

// Replays recorded bot runs of every daily rule through the Swift engine and demands the
// state the reference (scripts/breach/daily.mjs) had at every checkpoint, and the same
// exploits on offer. Then the calendar: which rule on which day, and the keys of the streak.

struct Golden: Decodable {
    struct Run: Decodable {
        struct Final: Decodable {
            let over: Bool
            let score, layer, cuts, clutches, bestChain: Int
            let clock, ram: Double
        }
        let twist: Int
        let seed: UInt64
        let ops: [[Double]]
        let checks: [[Double]]
        let drafts: [[String]]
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

let path = "scripts/enginecheck/daily_golden.json"
let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
var seen = Set<DailyTwist>()

for run in golden.runs {
    guard let twist = DailyTwist(rawValue: run.twist) else { check(false, "rule \(run.twist) is missing"); continue }
    seen.insert(twist)
    var engine = BreachEngine(day: run.seed, twist: twist)
    var next = 0
    var drifted = false
    var drafts: [[String]] = []
    var jobWon = false
    for (i, op) in run.ops.enumerated() {
        var events: [BreachEvent] = []
        switch Int(op[0]) {
        case 0: for _ in 0..<Int(op[1]) { events += engine.tick(golden.dt) }
        case 1: events = engine.press(x: op[1], y: op[2])
        case 2: events = engine.move(x: op[1], y: op[2])
        case 3: events = engine.release()
        default: events = engine.pick(Int(op[1]))
        }
        if events.contains(.draftReady) { drafts.append(engine.draft.map(\.rawValue)) }
        if events.contains(.job(.won)) { jobWon = true }
        guard !drifted, next < run.checks.count, Int(run.checks[next][0]) == i + 1 else { continue }
        let c = run.checks[next]
        next += 1
        let hash = engine.nodes.reduce(7) { ($0 * 31 + $1.cell * 7 + $1.id) % 1_000_003 }
        let same = engine.score == Int(c[1]) && engine.layer == Int(c[2]) && engine.core == Int(c[3])
            && engine.nodes.count == Int(c[4]) && engine.chain.count == Int(c[5]) && close(engine.ram, c[6])
            && close(engine.heat, c[7]) && engine.stats.cuts == Int(c[8]) && hash == Int(c[9])
        if !same {
            drifted = true
            check(false, "\(twist.title) \(run.seed) drifts at step \(i + 1): expected \(c), got score \(engine.score) "
                  + "layer \(engine.layer) core \(engine.core) ram \(engine.ram) hash \(hash)")
        }
    }
    check(next == run.checks.count, "\(twist.title) \(run.seed): \(next) of \(run.checks.count) checkpoints seen")
    let f = run.final
    check((engine.phase == .over) == f.over && engine.score == f.score && engine.layer == f.layer
          && close(engine.clock, f.clock) && close(engine.ram, f.ram) && engine.stats.cuts == f.cuts
          && engine.stats.clutches == f.clutches && engine.stats.bestChain == f.bestChain,
          "\(twist.title) \(run.seed): final state differs")
    check(drafts == run.drafts, "\(twist.title) \(run.seed): other exploits on offer")
    check(!jobWon && engine.job == nil && engine.snapshot.job == nil, "\(twist.title): a daily is never a campaign job")
    print("  \(twist.title) \(run.seed): \(run.ops.count) inputs, layer \(engine.layer), score \(engine.score)")
}
check(seen.count == DailyTwist.allCases.count, "every rule is recorded")

// The next layer opens the same way, whatever happened in the one before.
func opening(playing: Bool) -> [Int] {
    var engine = BreachEngine(day: 20261223, twist: .swarm)
    for _ in 0..<(playing ? 200 : 20) { _ = engine.tick(1.0 / 60) }
    engine.enterLayer()
    for _ in 0..<120 { _ = engine.tick(1.0 / 60) }
    return engine.nodes.flatMap { [$0.cell, $0.kind.rawValue] }
}
check(opening(playing: true) == opening(playing: false), "layer 2 opens the same for everyone")

// The calendar.
let zone = TimeZone(identifier: "Europe/Amsterdam")!
func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0, _ zone: TimeZone = zone) -> DailyHack {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = zone
    return DailyHack(c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!, timeZone: zone)
}
for (i, twist) in DailyTwist.allCases.enumerated() {
    check(day(2026, 12, 21 + i).twist == twist, "\(twist.weekday) 2026-12-\(21 + i) is \(twist.title)")
}
check(day(2026, 12, 23).key == "2026-12-23" && day(2026, 12, 23).seed == 20261223, "key and seed of a day")
check(day(2027, 1, 1).yesterday == "2026-12-31", "the day before new year")
check(day(2028, 3, 1).yesterday == "2028-02-29", "the day before 1 March in a leap year")
check(day(2026, 12, 23, 23, 59) == day(2026, 12, 23, 0, 1), "a day is one day from start to end")
check(day(2026, 3, 30, 0, 30).yesterday == "2026-03-29", "the night summer time starts")
check(day(2026, 12, 23, 9, 0, TimeZone(identifier: "Asia/Tokyo")!) == day(2026, 12, 23), "the same day in Tokyo")

print(failures == 0 ? "PASS daily" : "FAILED daily (\(failures))")
exit(failures == 0 ? 0 : 1)

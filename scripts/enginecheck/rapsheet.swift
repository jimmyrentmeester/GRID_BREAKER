import Foundation

// The rap sheet: every charge can be earned, from the events that should earn it and no others.

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if !ok { failures += 1; print("  FAIL \(message)") }
}
let day = Date(timeIntervalSince1970: 1_800_000_000)

// The list itself.
let live = ["firstfever", "feverloop", "streak25", "failsafe", "toolbelt", "grid4x4", "score100", "score250", "score500",
            "core1", "core5", "core10", "maxtrack"]
check(Set(Charge.all.map(\.id)).count == Charge.all.count, "every id is used once")
check(live.allSatisfy { Charge.charge($0) != nil }, "the thirteen of v1.3 are still there")
check(Charge.all.count <= 100, "Game Center takes at most 100")
check(Charge.all.reduce(0) { $0 + $1.bounty } >= Threat.all.last!.bounty, "the last threat level can be reached")
check(zip(Threat.all, Threat.all.dropFirst()).allSatisfy { $0.bounty < $1.bounty && $0.level + 1 == $1.level }, "threat levels go up")
for charge in Charge.all {
    var sheet = RapSheet()
    sheet.raise(charge.tally, to: charge.goal - 1)
    check(!sheet.settle(on: day).contains(charge), "\(charge.id) waits for its goal")
    sheet.raise(charge.tally, to: charge.goal)
    check(sheet.settle(on: day).contains(charge) && sheet.isFiled(charge) && sheet.unread.contains(charge.id), "\(charge.id) is filed at its goal")
    check(sheet.settle(on: day).isEmpty, "\(charge.id) is filed once")
}

// Totals, progress, and what to do next.
var sheet = RapSheet()
sheet.add(2_600, to: .links); sheet.add(250, to: .links); sheet.raise(.layer, to: 4); sheet.raise(.layer, to: 2)
check(sheet[.links] == 2_850 && sheet[.layer] == 4, "a total adds up, a record only rises")
check(sheet.nearest(3).map(\.id) == ["links3k", "layer6"], "nearest first, one per ladder: \(sheet.nearest(3).map(\.id))")
check(RapSheet().nearest(3).isEmpty && RapSheet().suggestion?.id == "breach1", "a new player gets the first charge")
check(!Charge.all.filter(\.isSealed).contains { c in var s = RapSheet(); s.raise(c.tally, to: 5); return s.nearest(9).contains(c) }, "a sealed charge is never given away")

// Two copies of one sheet: the run's and the save's.
var mine = RapSheet(), theirs = RapSheet()
mine.raise(.links, to: 40); mine.file(Charge.charge("core1")!, on: day); mine.unread = []; mine.rules = [1]
theirs.raise(.links, to: 90); theirs.file(Charge.charge("clutch25")!, on: day); theirs.rules = [2]
mine.merge(theirs)
check(mine[.links] == 90 && mine.filed.count == 2 && mine.unread == ["clutch25"] && mine.rules == [1, 2], "merging keeps the best of both")

// What Game Center remembers is old news: filed once, not marked as new, and never asked for again.
var restored = RapSheet(); restored.file(Charge.charge("core1")!, on: day)
restored.adopt(["nl.gridbreaker.ach.core1", "nl.gridbreaker.ach.score100", "nl.gridbreaker.ach.unknown"], on: day)
check(Set(restored.filed.keys) == ["core1", "score100"] && restored.unread == ["core1"] && restored.imported, "Game Center's memory comes in quietly")
check(restored.settle(on: day).isEmpty, "and is not announced later")

// An older save gets what it already earned.
var save = SaveData.empty
save.breachBestLayer = 12; save.campaignProgress = 16; save.dailyStreak = 7; save.insertScore(260, on: day)
for id in [4, 8] { _ = save.takedown.bank(TakedownJob.job(id)!, stars: 3, fullAlert: id == 4) }
save.cyberdeck.ramLevel = CyberdeckUpgrade.ram.maxLevel
var old = RapSheet(); old.read(save)
let earned = Set(old.settle(on: day).map(\.id))
check(earned == ["breach1", "layer6", "layer12", "core1", "core5", "core10", "argus", "hydra", "alert1", "streak3", "streak7",
                 "maxtrack", "score100", "score250"], "an older save: \(earned.sorted())")

// A first run that goes well: layer 6, a Fever, a ghost, a few loops and clutches. It should not flood the player.
let first = watch(plain, [blast(5, circuit: true), .feverStarted, blast(6, clutch: true), .ghosted(cell: 0), blast(5), .breached(layer: 1, bonus: 50),
                          .layerStarted(layer: 6)]) { $0.stats.fevers = 4; $0.stats.cuts = 2; $0.stats.clutches = 3 }
check(first == ["breach1", "firstfever", "failsafe", "layer6"], "a good first run brings four: \(first.sorted())")

// In the save, and back.
save.rapSheet = old
let back = try JSONDecoder().decode(SaveData.self, from: JSONEncoder().encode(save))
check(back.rapSheet == old, "the sheet is part of the save")
let bad = try JSONDecoder().decode(SaveData.self, from: Data(#"{"rapSheet": {"tally": 3, "filed": {"core1": 5}}, "breachBestLayer": 6}"#.utf8))
check(bad.breachBestLayer == 6 && bad.rapSheet.filed["core1"] != nil && bad.rapSheet.tally.isEmpty, "a bad count costs the counts only")

// Watching: made-up events on a real snapshot.
func watch(_ kind: Witness.Kind, ram: Double = 10, _ events: [BreachEvent], change: (inout BreachSnapshot) -> Void = { _ in }) -> Set<String> {
    var before = BreachEngine(seed: 1).snapshot
    before.ram = ram
    var after = before
    change(&after)
    var witness = Witness(kind, sheet: RapSheet())
    return Set(witness.see(events, before: before, after: after, on: day).map(\.id))
}
func blast(_ count: Int, burned: Int = 0, circuit: Bool = false, clutch: Bool = false) -> BreachEvent {
    .detonated(BreachDetonation(cells: Array(repeating: 0, count: count), kinds: Array(repeating: .daemon, count: count), arcs: [],
                                burned: Array(repeating: 0, count: burned), damage: 10, circuit: circuit, clutch: clutch, refill: 0))
}
let plain = Witness.Kind.breach(modifiers: 0)
check(watch(plain, [blast(3)]) == [], "an ordinary line is no crime")
check(watch(plain, [blast(12)]) == ["line8", "line10", "line12"], "a line of 12 is all three")
check(watch(plain, [blast(4, circuit: true, clutch: true)]) == ["showoff"], "a loop as a clutch")
check(watch(plain, Array(repeating: blast(4, circuit: true), count: 50)) == ["loop50"], "fifty loops add up")
check(watch(plain, Array(repeating: blast(4, clutch: true), count: 25)) == ["clutch25"], "so do clutches")
check(watch(plain, [blast(5, burned: 6)]) == ["burn6"], "six firewalls in one line")
check(watch(.job, [blast(5, burned: 9)]) == [] && watch(.protocolRun, [blast(5, burned: 9)]) == [], "burning is the job in QUARANTINE, so not there")
check(watch(plain, [blast(3), .breached(layer: 1, bonus: 50)]) == ["breach1", "oneline"], "one line, one core")
check(watch(plain, [blast(3), blast(3), .breached(layer: 1, bonus: 50)]) == ["breach1"], "two lines are not one")
check(watch(plain, ram: 0.6, [blast(3), blast(3), .breached(layer: 1, bonus: 50)]) == ["breach1", "flatline"], "a core on the last second")
check(watch(.job, [blast(3), .breached(layer: 1, bonus: 0)]) == [], "a campaign job is no core")
check(watch(plain, [.ghosted(cell: 0)]) == ["failsafe"], "a ghost charge takes the blame")
check(watch(plain, [.layerStarted(layer: 10)]) == ["layer6", "clean10"], "layer 10 without a cut")
check(watch(plain, [.layerStarted(layer: 10)]) { $0.stats.cuts = 1 } == ["layer6"], "layer 10 with one")
check(watch(.breach(modifiers: 1), [.layerStarted(layer: 5)]) { $0.stats.cuts = 1 } == ["handicap5"], "with a modifier")
check(watch(.breach(modifiers: 4), [.layerStarted(layer: 5)]) { $0.stats.cuts = 1 } == ["handicap5", "stripped5"], "with all four")
check(watch(.daily, [.layerStarted(layer: 9)]) { $0.columns = 5 } == [], "the daily has its own depth, and Land grab is about Classic")
check(watch(plain, [.feverStarted]) { $0.stats.fevers = 11 } == ["firstfever"], "eleven fevers in a run")
check(watch(plain, [.feverStarted]) { $0.stats.fevers = 12 } == ["firstfever", "feverloop"], "twelve fevers in a run")
check(watch(.job, [.feverStarted]) { $0.stats.fevers = 12 } == ["firstfever"], "a job is not a run")
check(watch(.job, [blast(2, clutch: true)]) { $0.stats.clutches = 10 } == [], "TRIPWIRE hands out clutches")
check(watch(.daily, [.gameOver]) { $0.stats.cuts = 10 } == ["worstenemy"], "ten cuts")

// A real run by a crude hand: whatever it does, the sheet agrees with the engine's own numbers.
for seed in UInt64(1)...12 {
    var engine = BreachEngine(seed: seed), witness = Witness(plain, sheet: RapSheet()), seen = 0
    func pass(_ events: [BreachEvent], _ before: BreachSnapshot) { seen += witness.see(events, before: before, after: engine.snapshot, on: day).count }
    var steps = 0
    while engine.phase != .over && steps < 40_000 {
        steps += 1
        var before = engine.snapshot
        pass(engine.tick(1.0 / 60), before)
        if engine.phase == .draft { before = engine.snapshot; pass(engine.pick(0), before) }
        guard engine.phase == .play, steps % 14 == 0 else { continue }
        before = engine.snapshot
        if engine.chain.count >= 3 { pass(engine.release(), before); continue }
        let open = engine.nodes.filter { !$0.linked && $0.kind != .firewall }
        guard let next = open.min(by: { $0.life < $1.life }) else { continue }
        let x = Double(next.cell % engine.columns) + 0.5, y = Double(next.cell / engine.columns) + 0.5
        pass(engine.holding ? engine.move(x: x, y: y) : engine.press(x: x, y: y), before)
    }
    let end = engine.snapshot
    check(engine.phase == .over, "run \(seed) ends")
    check(witness.sheet[.links] == end.stats.links && witness.sheet[.line] == end.stats.bestChain, "run \(seed): links and longest line")
    check(witness.sheet[.cores] == end.layer - 1 && witness.sheet[.fevers] == end.stats.fevers, "run \(seed): cores and fevers")
    check(seen == witness.sheet.filed.count, "run \(seed): every charge is announced once")
}

print(failures == 0 ? "PASS rapsheet (\(Charge.all.count) charges)" : "FAILED rapsheet (\(failures))")
exit(failures == 0 ? 0 : 1)

import Foundation

// Who gets the opening, who gets the page about 2.0, what lights up next, and the first-run tips.

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok   \(what)" : "  FAIL \(what)")
    if !ok { failures += 1 }
}
func load(_ json: String) -> SaveData { try! JSONDecoder().decode(SaveData.self, from: Data(json.utf8)) }

// Arrival
check(Arrival(.empty) == .newcomer, "an empty save is a newcomer")
check(Arrival(load(#"{"starterCreditsGranted": true, "tutorialSeen": true}"#)) == .returning, "v1.3 opened once: returning")
check(Arrival(load(#"{"highScores": [{"score": 900, "date": 0}]}"#)) == .returning, "v1.3 with a score but without starter Credits: returning")
check(Arrival(load(#"{"starterCreditsGranted": true, "breachBestScore": 900}"#)) == .regular, "already played BREACH: nothing to tell")
check(Arrival(load(#"{"starterCreditsGranted": true, "greeted": 2}"#)) == .regular, "told once is enough")

// The guide
var save = SaveData.empty
save.cyberdeck.credits = 150
check(GuideStep.next(save) == nil, "nothing to point at before the first run")
save.breachBestScore = 700
save.breachBestLayer = 2
check(GuideStep.next(save) == .upgrade, "first an upgrade")
var poor = save
poor.cyberdeck.credits = 40
check(GuideStep.next(poor) == .campaign, "no upgrade when there are no Credits for one")
save.cyberdeck.ramLevel = 1
check(GuideStep.next(save) == .campaign, "then the campaign")
save.takedown.attempts = 1
check(GuideStep.next(save) == .daily, "then the daily")
save.dailyStreakDay = "2026-12-23"
check(GuideStep.next(save) == .look, "then a look")
save.takedown.taught.insert(GuideStep.look.id)
check(GuideStep.next(save) == nil, "no modifiers yet for a run that ends in layer 2")
save.breachBestLayer = 4
check(GuideStep.next(save) == .modifiers, "modifiers from layer 4")
save.enabledModifierIDs = ["x"]
check(GuideStep.next(save) == nil, "and then it is quiet")

// The tips: one at a time, each once
var given: Set<String> = []
var run = BreachEngine(seed: 3).snapshot
check(RunTip.next(for: run, given: given) == .ram, "the first tip is about RAM")
given.insert(RunTip.ram.id)
check(RunTip.next(for: run, given: given) == nil, "nothing else is going on yet")
run.fever = 4
check(RunTip.next(for: run, given: given) == .fever, "Fever is explained when it starts")
run.ram = run.ramMax * 0.2
check(RunTip.next(for: run, given: given) == .low, "low RAM goes first")
run.phase = .draft
check(RunTip.next(for: run, given: given) == nil, "silent outside play")
check(RunTip.allCases.allSatisfy { $0.text.count <= 36 }, "every tip fits on one line")

// The opening ends in a draft of three exploits that explain themselves
var engine = BreachEngine(seed: 2241, config: .training)
let last = BreachLesson.opening.last!
engine.setUp(last.nodes, sweepRow: last.sweepRow, ram: last.ram, coreLeft: last.coreLeft)
_ = engine.press(x: 0.5, y: 0.5)
_ = engine.move(x: 1.5, y: 1.5)
_ = engine.move(x: 2.5, y: 0.5)
_ = engine.move(x: 3.5, y: 1.5)
_ = engine.move(x: 2.5, y: 2.5)
_ = engine.move(x: 1.5, y: 3.5)
_ = engine.release()
for _ in 0..<240 { _ = engine.tick(1 / 60) }
check(Set(engine.snapshot.draft) == [.amp, .leech, .buffer], "the first draft: \(engine.snapshot.draft.map(\.title))")
var real = BreachEngine(seed: 1)
let before = real.snapshot.ramMax
real.install(.buffer)
check(real.snapshot.ramMax == before + 5 && real.snapshot.exploits[.buffer] == 1, "a picked exploit counts from layer 1")

print(failures == 0 ? "PASS newcomer" : "FAILED newcomer (\(failures))")
exit(failures == 0 ? 0 : 1)

import Foundation

// Slow motion may stretch a moment, never the rules: the engine sees the same run in
// smaller steps, and time always finds its way back to full speed.
var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok   \(what)" : "  FAIL \(what)")
    if !ok { failures += 1 }
}
let frame = 1.0 / 60

/// Game seconds that pass in `real` seconds, without a run to follow.
func spend(_ tempo: inout BreachTempo, _ real: Double) -> Double {
    (0..<Int((real / frame).rounded())).reduce(0) { sum, _ in sum + tempo.advance(frame) }
}

var tempo = BreachTempo()
check(abs(spend(&tempo, 1) - 1) < 1e-9, "full speed changes nothing")
check(tempo.advance(0) == 0, "no time in, no time out")

for moment in BreachTempo.Moment.allCases {
    var t = BreachTempo()
    t.start(moment)
    let during = spend(&t, moment.length)
    check(during < moment.length && t.rate >= moment.rate, "\(moment) slows down, not below its own rate")
    _ = spend(&t, 1.2)
    check(t.rate == 1 && t.depth == 0, "\(moment) ends at full speed")
}

var twice = BreachTempo()
check(twice.start(.blast) && !twice.start(.blast), "a big blast rests before it slows time again")
_ = spend(&twice, BreachTempo.Moment.blast.rest + 0.1)
check(twice.start(.blast), "and may do so after its rest")

var both = BreachTempo()
both.start(.closeIn)
both.start(.breach)
_ = spend(&both, 0.3)
check(both.rate < BreachTempo.Moment.closeIn.rate, "the slowest moment wins")

// The clutch lesson on the real engine: how long is the window for a human hand?
let lesson = BreachLesson.all.first { $0.goal == .clutch }!
var engine = BreachEngine(seed: 7, config: .training)
engine.setUp(lesson.nodes, sweepRow: lesson.sweepRow, ram: lesson.ram, coreLeft: lesson.coreLeft)
_ = engine.press(x: 0.5, y: 2.5)
_ = engine.move(x: 3.5, y: 2.5)
var live = BreachTempo(), open = 0.0, dodges = 0
for _ in 0..<600 {
    if live.follow(engine.snapshot) == .dodge { dodges += 1 }
    let dt = live.advance(frame)
    if engine.snapshot.clutchOpen { open += frame }
    _ = engine.tick(dt)
}
check(dodges == 1, "one trace, one dodge")
check(open > 0.7 && open < 1.1, "the clutch window lasts \((open * 100).rounded() / 100) s on the clock")
check(live.rate == 1, "and time runs on afterwards")

// Running dry on a real board: exactly one last chance, and the run still ends.
var dry = BreachEngine(seed: 3), gasp = BreachTempo(), chances = 0, seconds = 0.0
while dry.snapshot.phase == .play && seconds < 60 {
    if gasp.follow(dry.snapshot) == .lastChance { chances += 1 }
    _ = dry.tick(gasp.advance(frame))
    seconds += frame
}
check(chances == 1 && dry.snapshot.phase == .over, "one last chance, then it is over")
exit(failures == 0 ? 0 : 1)

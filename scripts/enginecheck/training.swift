import Foundation

// Every tutorial lesson must be solvable with the move it asks for, and must not accept
// an obvious wrong one. Runs the lessons on the real engine.
var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok   \(what)" : "  FAIL \(what)")
    if !ok { failures += 1 }
}

func play(_ lesson: BreachLesson, _ path: [Int], waitForClutch: Bool = false) -> Bool? {
    var engine = BreachEngine(seed: 7, config: .training)
    engine.setUp(lesson.nodes, sweepRow: lesson.sweepRow, ram: lesson.ram, coreLeft: lesson.coreLeft)
    var events: [BreachEvent] = []
    func at(_ cell: Int) -> (Double, Double) { (Double(cell % 4) + 0.5, Double(cell / 4) + 0.5) }
    var (x, y) = at(path[0])
    events += engine.press(x: x, y: y)
    for cell in path.dropFirst() {
        let (tx, ty) = at(cell), (sx, sy) = (x, y)
        for i in 1...8 {
            x = sx + (tx - sx) * Double(i) / 8
            y = sy + (ty - sy) * Double(i) / 8
            events += engine.move(x: x, y: y)
            events += engine.tick(1 / 60)
        }
    }
    if waitForClutch {
        var steps = 0
        while !engine.snapshot.clutchOpen && steps < 600 { events += engine.tick(1 / 60); steps += 1 }
    }
    events += engine.release()
    for _ in 0..<120 { events += engine.tick(1 / 60) }
    return lesson.verdict(events)
}

let good: [[Int]] = [[4, 5, 6], [0, 1, 6, 11, 14, 13], [4, 1, 6, 10], [8, 5, 6], [5, 6, 10, 9, 5], [8, 9, 10, 11], [0, 5, 2, 7, 10, 13]]
let bad: [[Int]] = [[4, 5], [0, 1, 6], [4, 5, 6], [8, 5], [5, 6, 10, 9], [8, 9], [0, 5]]
check(good.count == BreachLesson.all.count, "one solution per lesson")
for (i, lesson) in BreachLesson.all.enumerated() {
    check(play(lesson, good[i], waitForClutch: lesson.goal == .clutch) == true, "\(lesson.title): solution passes")
    check(play(lesson, bad[i]) != true, "\(lesson.title): shortcut does not")
}
exit(failures == 0 ? 0 : 1)

import Foundation

// How TAKEDOWN explains itself: the steps in a briefing, the example that plays above them,
// what each boss defence does, and one line at the moment something happens for real.

extension TakedownJob {
    /// How it is played, in the order you do it. A defence that is up can rule a step out.
    func steps(against up: Set<BossDefence> = []) -> [String] {
        switch rule {
        case .courier: return [
            "Start your line on IN.",
            "Run it through daemons. Each one makes the packet worth more.",
            "End on OUT. The packet sends itself."]
        case .tumbler: return [
            "The big number is how many links the lock wants.",
            "Draw a line of exactly that length and let go.",
            "Stuck? A closed loop opens any lock."]
        case .lights: return [
            "Two lights wander over the grid.",
            "Leave your fingertip in one for too long and your line is cut.",
            "Daemons in the light hit twice as hard. Grab them and get out."]
        case .argus: return [
            "The eye chases your fingertip while you draw.",
            "Let go before its light settles on you, or it cuts your line. Keep lines short.",
            up.contains(.unblinking) ? "It never blinks, so it never gives you a safe moment. Be quick."
                : "When it blinks it is blind for 2 seconds. Hits count double then."]
        case .infection: return [
            "Red spores spread to the cells beside them.",
            "Draw a line of 4 or more that ends where it began. A closed loop burns all of them.",
            "Keep the red bar from filling up. 12 spores overrun you and cost 6 seconds."]
        case .dark: return [
            "You only see what is near your line.",
            "Every few seconds a pulse shows the whole floor.",
            "Remember where the firewalls are, then draw."]
        case .brood: return [
            "Start at the tail, the segment with the ring.",
            "Follow the body to its head. It holds still while you touch it.",
            "Take a whole body in one line and it counts double."]
        case .hydra: return [
            "Start at the ringed tail and take the body apart from behind.",
            "The head is a firewall. Never touch it.",
            "Without a body its heart lies open for 7 seconds. Any line hits it for double."]
        case .pattern: return [
            "Keys light up one after the other. Watch the order.",
            "They go dark. Draw through them in that same order.",
            "The last key opens the lock by itself. A wrong one costs a second."]
        case .interest: return [
            "Gold bars count up from 1 to 8. After that they are gone.",
            "Draw through them while the number is high.",
            "Three or more bars in one line count double."]
        case .tripwire: return [
            "A red lane means a trace is about to fire through your line.",
            "Hold on until your line flashes gold, then let go at once.",
            "Let go early and it hardly does damage. Too late and you are cut."]
        case .midas: return [
            "The vault is shut. Watch the keys, then draw them in that order.",
            "Now it stands open for 7 seconds and daemons turn to gold. Every line does damage.",
            "It shuts again. Draw the next combination."]
        case .thaw: return [
            "Ice fills the floor, block by block.",
            "Let a line go off beside it. One blast cracks the ice, the next one breaks it.",
            "Lines of 5 or more melt it at once. A full floor costs 6 seconds."]
        case .drift: return [
            "Every row slides, one to the left, the next to the right.",
            "Touch a daemon and its row stands still for as long as you hold on.",
            "Link across rows to stop more of the floor."]
        case .snap: return [
            "Frost along the edges is your warning. You have 1 second.",
            "When it freezes, keep holding your line and do not move.",
            "Sit it out and the line counts double. Move and it is cut."]
        case .zero: return [
            "Every line of 3 or more makes it hotter, up to four times.",
            "The hotter it is, the harder you hit: up to three times as hard.",
            "Wait too long and it cools down. Cold, it heals."]
        }
    }
}

extension BossDefence {
    /// What it does to you for as long as it is up.
    var effect: String {
        switch self {
        case .unblinking: return "The eye never shuts, so there is no blink to hit it for double."
        case .shield:     return "Only a line as long as the number gets through. Or a closed loop."
        case .secondEye:  return "A second light wanders over the grid."
        case .venom:      return "The body leaves firewalls behind."
        case .dark:       return "You only see what is near your line."
        case .brood:      return "Hatchlings join in. Take them within 7 seconds or HYDRA eats them and heals."
        case .hidden:     return "The keys go dark after they have lit up."
        case .interest:   return "MIDAS heals for as long as the vault is shut."
        case .tripwires:  return "Traces fire through your line while you work."
        case .armour:     return "Ice soaks up part of every hit. Let lines go off beside it."
        case .drift:      return "The rows slide."
        case .snaps:      return "The floor freezes now and then. Hold still until it passes."
        }
    }
}

/// A line of help at the moment it is about.
struct JobLesson: Sendable, Equatable {
    /// Remembered in the save: time only slows down for the first one.
    let id: String
    let text: String
    /// Something new in the fight, not a slip of the finger.
    var slows = false
    /// The boss is where you should look.
    var atBoss = false
    /// Worth saying every time, not just the first.
    var repeats = true
    /// Seconds in view.
    var lasts = 5.0
}

extension JobEvent {
    func lesson(in rule: TakedownJob.Rule) -> JobLesson? {
        switch self {
        case .packetDropped:
            return JobLesson(id: "dropped", text: "Do not let go before OUT")
        case .jammed:
            return JobLesson(id: "jammed", text: "Wrong length. Match the number")
        case .shieldDown:
            return JobLesson(id: "shieldDown", text: "The shield is down. Hit it!", slows: true, atBoss: true)
        case .shieldUp:
            return JobLesson(id: "shieldUp", text: "Shield up. Match the number", slows: true, atBoss: true)
        case .blinked:
            return JobLesson(id: "blinked", text: "It blinks. Hits count double now", slows: true, atBoss: true)
        case .overrun:
            return JobLesson(id: "overrun", text: rule == .infection ? "Overrun. Burn them sooner" : "Frozen over. Melt it sooner")
        case .hatched where rule == .hydra:
            return JobLesson(id: "hatched", text: "A hatchling. Take it before HYDRA does", slows: true)
        case .clanked:
            return JobLesson(id: "clanked", text: "Start at the tail, the one with the ring")
        case .exposed:
            return JobLesson(id: "exposed", text: "The heart is open. Any line hits double", slows: true, atBoss: true)
        case .regrown:
            return JobLesson(id: "regrown", text: "A new body. Start at the tail again", slows: true)
        case .fed:
            return JobLesson(id: "fed", text: "It ate the hatchling and healed", atBoss: true)
        case .wrongKey(let cell):
            return JobLesson(id: "wrongKey", text: cell == nil ? "Finish the whole code in one line" : "Wrong key. Watch the order again")
        case .vaultOpened:
            return JobLesson(id: "vaultOpened", text: "It is open. Every line hits now", slows: true, atBoss: true)
        case .vaultShut:
            return JobLesson(id: "vaultShut", text: "Shut. Draw the next combination", slows: true, atBoss: true)
        case .chill:
            return JobLesson(id: "chill", text: "Frost. Get ready to hold still", slows: true, lasts: 1.2)
        case .snapped:
            return JobLesson(id: "snapped", text: "Frozen. Do not move", lasts: 1.2)
        case .thawed(held: true):
            return JobLesson(id: "thawed", text: "Held it. This line counts double", lasts: 2.5)
        case .burned(heat: 1):
            return JobLesson(id: "burned", text: "Hotter. Your next hits are stronger", atBoss: true, repeats: false)
        case .cooled:
            return JobLesson(id: "cooled", text: "It cools down. Keep hitting", atBoss: true, repeats: false)
        case .stage where rule == .argus:
            return JobLesson(id: "stageArgus", text: "It hurts. Red lanes now aim at your finger", slows: true, atBoss: true)
        case .stage where rule == .midas:
            return JobLesson(id: "stageMidas", text: "It hurts. The next code is longer", slows: true, atBoss: true)
        case .stage where rule == .zero:
            return JobLesson(id: "stageZero", text: "It hurts. Traces now aim at your line", slows: true, atBoss: true)
        default:
            return nil
        }
    }
}

extension BreachEvent.CutReason {
    /// Why a line was lost to a rule of the campaign.
    var lesson: String? {
        switch self {
        case .light:   return "The light was on your fingertip too long"
        case .bite:    return "That was the head. Start at the tail"
        case .cold:    return "Hold still while it is frozen"
        case .overrun, .wall, .sweep: return nil
        }
    }
}

/// A short recorded game for a briefing: a seed and the strokes of a finger, as corners of
/// [tick, x, y] with straight lines between them. The real engine plays it, so an example
/// can never show something the game does not do. Made by scripts/breach/takedown-demos.mjs.
struct TakedownDemo: Decodable, Sendable {
    let job: Int
    let seed: UInt64
    let ticks: Int
    let strokes: [[[Double]]]

    static let step = 1.0 / 60

    static let all: [Int: TakedownDemo] = {
        guard let url = Bundle.main.url(forResource: "takedown_demos", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return read(data)
    }()

    static func read(_ data: Data) -> [Int: TakedownDemo] {
        let demos = (try? JSONDecoder().decode([TakedownDemo].self, from: data)) ?? []
        return Dictionary(demos.map { ($0.job, $0) }, uniquingKeysWith: { a, _ in a })
    }
}

/// Plays a demo on an engine, one tick at a time.
struct DemoPilot: Sendable {
    let demo: TakedownDemo
    private(set) var tick = 0
    /// Where the finger is, in cells; nil while it is off the glass.
    private(set) var finger: (x: Double, y: Double)?
    private var stroke = 0, corner = 0

    init(_ demo: TakedownDemo) { self.demo = demo }

    var isDone: Bool { tick >= demo.ticks }

    mutating func advance(_ engine: inout BreachEngine) -> [BreachEvent] {
        tick += 1
        var events = engine.tick(TakedownDemo.step)
        finger = nil
        guard stroke < demo.strokes.count, let first = demo.strokes[stroke].first, let last = demo.strokes[stroke].last,
              tick >= Int(first[0]) else { return events }
        let line = demo.strokes[stroke]
        while corner < line.count - 1 && Double(tick) > line[corner + 1][0] { corner += 1 }
        let a = line[corner], b = corner + 1 < line.count ? line[corner + 1] : a
        if tick == Int(first[0]) {
            finger = (a[1], a[2])
            events += engine.press(x: a[1], y: a[2])
        } else {
            let f = b[0] > a[0] ? (Double(tick) - a[0]) / (b[0] - a[0]) : 0
            let x = a[1] + (b[1] - a[1]) * f, y = a[2] + (b[2] - a[2]) * f
            finger = (x, y)
            events += engine.move(x: x, y: y)
        }
        if tick >= Int(last[0]) {
            events += engine.release()
            stroke += 1
            corner = 0
        }
        return events
    }
}

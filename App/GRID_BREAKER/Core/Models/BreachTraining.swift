import Foundation

/// The hands-on tutorial: seven short boards, each asking for one real move. The lessons
/// run on the real engine with its clocks switched off, so nothing here can drift from
/// how the game actually behaves.
struct BreachLesson: Sendable {
    enum Goal: Sendable, Equatable {
        case line(Int)      // detonate at least this many links
        case armored        // take an armored daemon along
        case circuit        // close the loop
        case clutch         // let go just before the trace hits
        case breach         // empty the core
    }

    let title: String
    let prompt: String
    /// Shown when an attempt misses the goal.
    let retry: String
    let goal: Goal
    let nodes: [(cell: Int, kind: BreachKind)]
    var sweepRow: Int?
    var ram = 20.0
    /// Damage the core still takes; nil leaves it practically endless.
    var coreLeft: Int?

    // Cells on the 4x4 grid:  0  1  2  3 /  4  5  6  7 /  8  9 10 11 / 12 13 14 15
    static let all: [BreachLesson] = [
        BreachLesson(title: "Draw", prompt: "Drag one line through all three daemons, then let go.",
                     retry: "Take all three in one line.", goal: .line(3),
                     nodes: [(4, .daemon), (5, .daemon), (6, .daemon)]),
        BreachLesson(title: "Longer is stronger",
                     prompt: "Every link multiplies the blast and refills RAM, your clock above the grid. Take all six.",
                     retry: "Almost. Take all six before you let go.", goal: .line(6),
                     nodes: [(0, .daemon), (1, .daemon), (6, .daemon), (11, .daemon), (14, .daemon), (13, .daemon)],
                     ram: 7),
        BreachLesson(title: "Firewalls", prompt: "Red cuts your line and costs RAM. Go around it.",
                     retry: "Swing wide around the red one.", goal: .line(4),
                     nodes: [(4, .daemon), (5, .firewall), (6, .daemon), (1, .daemon), (10, .daemon), (9, .firewall)]),
        BreachLesson(title: "Shells", prompt: "Pink shells break once your line has two links. Take the shell last.",
                     retry: "Link two daemons first, then the shell.", goal: .armored,
                     nodes: [(8, .daemon), (5, .daemon), (6, .armored)]),
        BreachLesson(title: "Closed circuit", prompt: "End where you started. A closed loop burns every firewall.",
                     retry: "Go all the way round, back to the first daemon.", goal: .circuit,
                     nodes: [(5, .daemon), (6, .daemon), (10, .daemon), (9, .daemon), (0, .firewall), (3, .firewall), (12, .firewall)]),
        BreachLesson(title: "Clutch", prompt: "A trace is coming. Hold your line and let go just before it hits.",
                     retry: "Wait until the line flashes gold, then let go.", goal: .clutch,
                     nodes: [(8, .daemon), (9, .daemon), (10, .daemon), (11, .daemon)], sweepRow: 2),
        BreachLesson(title: "Breach", prompt: "The core is nearly open. One good line finishes it.",
                     retry: "Take more daemons in one line.", goal: .breach,
                     nodes: [(0, .daemon), (5, .daemon), (2, .cache), (7, .daemon), (10, .daemon), (13, .daemon)],
                     coreLeft: 60),
    ]

    /// True when these events reach the goal; nil when nothing was decided yet.
    func verdict(_ events: [BreachEvent]) -> Bool? {
        for event in events {
            switch event {
            case .cut:
                return false
            case let .detonated(blast):
                switch goal {
                case let .line(count): return blast.count >= count
                case .armored:         return blast.kinds.contains(.armored)
                case .circuit:         return blast.circuit
                case .clutch:          return blast.clutch
                case .breach:          continue
                }
            case .breached:
                return true
            default:
                continue
            }
        }
        // A line that detonated without emptying the core missed the last goal.
        if goal == .breach, events.contains(where: { if case .detonated = $0 { return true } else { return false } }) {
            return false
        }
        return nil
    }
}

extension BreachConfig {
    /// Real rules, stopped clocks: nothing drains, decays or spawns by itself.
    static var training: BreachConfig {
        var c = BreachConfig()
        c.drain = 0
        c.holdDrain = 0
        c.cutCost = 0
        c.baseLife = 1e9
        c.minLife = 1e9
        c.firewallLife = 1e9
        c.targetBase = 0
        c.targetPerLayer = 0
        c.sweepFrom = .max
        c.sweepWarn = 1.9
        c.coreBase = 100_000
        c.heatPerLink = 0
        return c
    }
}

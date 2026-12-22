import Foundation

/// Slow motion. Turns the real seconds of a display frame into the seconds the engine
/// and the stage get to see. The engine never knows: a slowed run is the same run with
/// smaller steps, so rules, balance and replays are untouched.
struct BreachTempo: Sendable {
    /// Every reason time may bend. When several overlap, the slowest one wins.
    enum Moment: CaseIterable, Sendable {
        case dodge          // a trace is about to hit the line you hold
        case clutch         // you let go at that very instant
        case blast          // the last link of a huge line goes off
        case closeIn        // the killing blow is on its way to the core
        case breach         // the core shatters
        case lastChance     // RAM is all but gone
        case meeting        // a kind of daemon you have never seen
        case gameOver

        /// Game seconds per real second.
        var rate: Double {
            switch self {
            case .dodge:      return 0.45
            case .clutch:     return 0.30
            case .blast:      return 0.38
            case .closeIn:    return 0.50
            case .breach:     return 0.20
            case .lastChance: return 0.40
            case .meeting:    return 0.30
            case .gameOver:   return 0.28
            }
        }

        /// Real seconds it lasts.
        var length: Double {
            switch self {
            case .dodge:      return 0.10       // renewed every frame the window is open
            case .clutch:     return 0.45
            case .blast:      return 0.45
            case .closeIn:    return 0.45
            case .breach:     return 0.70
            case .lastChance: return 1.60
            case .meeting:    return 1.30
            case .gameOver:   return 0.80
            }
        }

        /// Real seconds before it may happen again. Only the common one needs it:
        /// a trick you see every other line stops being one.
        var rest: Double { self == .blast ? 5 : 0 }
    }

    /// Last chance starts below this many seconds of RAM, and stops above the second.
    private static let gasp = 1.2, relief = 2.5

    private(set) var rate = 1.0
    private var left: [Moment: Double] = [:]
    private var resting: [Moment: Double] = [:]
    /// The layer that already had its last chance.
    private var gaspedIn = 0

    /// 0 at full speed, 1 at the slowest there is. For light and sound.
    var depth: Double { min(1, max(0, (1 - rate) / 0.75)) }

    func isActive(_ moment: Moment) -> Bool { left[moment] != nil }

    /// Returns false when the moment is still resting.
    @discardableResult
    mutating func start(_ moment: Moment) -> Bool {
        guard resting[moment] == nil else { return false }
        left[moment] = moment.length
        if moment.rest > 0 { resting[moment] = moment.rest }
        return true
    }

    /// The moments that follow from the state of the run. Call once per frame, before
    /// `advance`. Returns the one that started just now.
    mutating func follow(_ run: BreachSnapshot) -> Moment? {
        guard run.phase == .play else {
            left[.dodge] = nil
            left[.lastChance] = nil
            return nil
        }
        if run.holding && run.clutchOpen {
            let fresh = !isActive(.dodge)
            start(.dodge)
            if fresh { return .dodge }
        }
        if run.ram > Self.relief { left[.lastChance] = nil }
        if run.ram <= Self.gasp && run.fever <= 0 && gaspedIn != run.layer {
            gaspedIn = run.layer
            start(.lastChance)
            return .lastChance
        }
        return nil
    }

    /// Spend real time, get game time. Falls into slow motion at once and climbs out
    /// of it softly, so the hand has time to find its speed again.
    mutating func advance(_ real: Double) -> Double {
        guard real > 0 else { return 0 }
        let target = left.keys.map(\.rate).min() ?? 1
        rate += (target - rate) * (1 - exp(-real * (target < rate ? 30 : 6)))
        if target == 1 && rate > 0.995 { rate = 1 }
        left = left.mapValues { $0 - real }.filter { $0.value > 0 }
        resting = resting.mapValues { $0 - real }.filter { $0.value > 0 }
        return real * rate
    }
}

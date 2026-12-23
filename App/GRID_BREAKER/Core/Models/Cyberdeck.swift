import Foundation

/// The player's persistent meta-progression: upgrade levels bought with Credits.
///
/// Pure value type, Codable for save/load. Per ground-truth Part 3.3, new
/// fields must decode tolerantly from old saves — keep defaults on every field.
struct Cyberdeck: Codable, Sendable, Equatable {
    /// Extends the base RAM time buffer (longer sessions).
    var ramLevel: Int = 0
    /// Increases decode payout / node responsiveness.
    var decodeSpeedLevel: Int = 0
    /// Each level absorbs one erroneous tap per session (passive shield).
    var shieldLevel: Int = 0
    /// Each level extends Fever Mode.
    var feverLevel: Int = 0
    /// Each level boosts Credits earned per run.
    var salvageLevel: Int = 0

    /// Spendable cryptocurrency earned by cracking data cores.
    var credits: Int = 0

    /// The finished upgrade whose exploit is installed at the start of a BREACH run.
    var start: CyberdeckUpgrade?

    enum CodingKeys: String, CodingKey {
        case ramLevel, decodeSpeedLevel, shieldLevel, feverLevel, salvageLevel, credits, start
    }

    static let starter = Cyberdeck()
}

/// The upgradeable parameters and their deterministic cost/effect scaling.
///
/// Costs and effects are hardcoded (brief 10.3, "Deterministic"): identical
/// stats always yield identical baseline values. Kept as a separate spec type
/// so the upgrade screen and the engine read the same numbers.
enum CyberdeckUpgrade: String, CaseIterable, Identifiable, Sendable, Codable {
    case ram
    case decodeSpeed
    case shield
    case feverCapacitor
    case salvage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ram:            return "RAM Buffer"
        case .decodeSpeed:    return "Decode Speed"
        case .shield:         return "Failsafe Shield"
        case .feverCapacitor: return "Fever Capacitor"
        case .salvage:        return "Salvage Protocol"
        }
    }

    /// Player-facing explanation of the effect. Uses the real numbers of both rule sets,
    /// so the description can't drift from what the engines apply.
    var detail: String {
        switch self {
        case .ram:
            return "Start with more RAM. \(perLevel) per level."
        case .decodeSpeed:
            return "Every daemon you hit gives back more RAM. \(perLevel) per level."
        case .shield:
            return "In Breach your line passes through one firewall per level, once each. In the tap modes it takes one mistake per level."
        case .feverCapacitor:
            return "Fever lasts longer. \(perLevel) per level."
        case .salvage:
            return "Every run pays more Credits, in every mode. \(perLevel) per level."
        }
    }

    private var perLevel: String { cumulativeEffect(at: 1) }

    /// The total effect bought *so far* at `level`: what the purchases add up to.
    func cumulativeEffect(at level: Int) -> String {
        let tap = GameConfig.default, n = Double(level)
        func both(_ breach: Double, _ tap: Double) -> String {
            "+\(Self.number(breach * n))s in Breach, +\(Self.number(tap * n))s in the tap modes"
        }
        switch self {
        case .ram:            return both(BreachDeck.ramPerLevel, tap.ramSecondsPerLevel)
        case .decodeSpeed:    return both(BreachDeck.linkPerLevel, tap.decodeBonusPerLevel)
        case .feverCapacitor: return both(BreachDeck.feverPerLevel, tap.feverBonusPerLevel)
        case .shield:         return level == 1 ? "1 firewall or mistake absorbed" : "\(level) firewalls or mistakes absorbed"
        case .salvage:        return "+\(Int((tap.salvageBonusPerLevel * n * 100).rounded()))% Credits"
        }
    }

    private static func number(_ value: Double) -> String { String(format: "%g", (value * 1000).rounded() / 1000) }

    /// What a finished track can put in your deck at the start of a BREACH run. One at a time.
    var startExploit: BreachExploit {
        switch self {
        case .ram:            return .buffer
        case .decodeSpeed:    return .leech
        case .shield:         return .ghost
        case .feverCapacitor: return .surge
        case .salvage:        return .honeypot
        }
    }

    func isMaxed(in deck: Cyberdeck) -> Bool { currentLevel(in: deck) >= maxLevel }

    /// Highest level purchasable for this upgrade.
    var maxLevel: Int {
        switch self {
        case .ram:            return 8
        case .decodeSpeed:    return 6
        case .shield:         return 3
        case .feverCapacitor: return 4
        case .salvage:        return 5
        }
    }

    /// Deterministic cost to go from `currentLevel` to `currentLevel + 1`.
    func cost(atLevel currentLevel: Int) -> Int {
        let base: Int
        switch self {
        case .ram:            base = 100
        case .decodeSpeed:    base = 150
        case .shield:         base = 400
        case .feverCapacitor: base = 350
        case .salvage:        base = 250
        }
        // Geometric scaling: each level ~1.6x the previous.
        return Int(Double(base) * pow(1.6, Double(currentLevel)))
    }

    func currentLevel(in deck: Cyberdeck) -> Int {
        switch self {
        case .ram:            return deck.ramLevel
        case .decodeSpeed:    return deck.decodeSpeedLevel
        case .shield:         return deck.shieldLevel
        case .feverCapacitor: return deck.feverLevel
        case .salvage:        return deck.salvageLevel
        }
    }
}

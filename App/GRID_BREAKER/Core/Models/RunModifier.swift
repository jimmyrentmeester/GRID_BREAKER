import Foundation

/// Optional handicaps for BREACH. Each makes the run harder and, in return, multiplies the
/// **Credits** earned. The score counts the same with or without them, so the best run and
/// the leaderboard stay a fair comparison. Pure data over `BreachConfig`; the numbers come
/// from `scripts/breach/modifiers-sim.mjs`.
///
/// The ids are new: the tap mode had modifiers under the bare names, and a switch someone
/// left on there must not quietly change their BREACH runs.
enum RunModifier: String, CaseIterable, Identifiable, Sendable {
    case noFever = "breach.noFever"
    case firewallStorm = "breach.firewallStorm"
    case suddenDrain = "breach.suddenDrain"
    case shortFuse = "breach.shortFuse"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .noFever:       return "No Fever"
        case .firewallStorm: return "Firewall storm"
        case .suddenDrain:   return "Sudden drain"
        case .shortFuse:     return "Short fuse"
        }
    }

    var detail: String {
        switch self {
        case .noFever:       return "The heat never builds, so Fever never comes."
        case .firewallStorm: return "Up to three times as many firewalls, and they stay longer."
        case .suddenDrain:   return "Your RAM drains 40% faster."
        case .shortFuse:     return "Daemons turn into firewalls much sooner."
        }
    }

    var symbol: String {
        switch self {
        case .noFever:       return "bolt.slash.fill"
        case .firewallStorm: return "exclamationmark.triangle.fill"
        case .suddenDrain:   return "hourglass.bottomhalf.filled"
        case .shortFuse:     return "timer"
        }
    }

    /// What it adds to the Credit multiplier of the run.
    var creditBonus: Double {
        switch self {
        case .noFever, .suddenDrain:     return 0.50
        case .firewallStorm, .shortFuse: return 0.40
        }
    }

    func apply(to c: inout BreachConfig) {
        switch self {
        case .noFever:
            c.heatPerLink = 0
        case .firewallStorm:
            c.firewallChance = 0.15
            c.firewallPerLayer = 0.03
            c.firewallMax = 0.36
            c.firewallLife = 4.2
        case .suddenDrain:
            c.drain *= 1.4
        case .shortFuse:
            c.baseLife = 2.2
            c.minLife = 1.05
        }
    }

    static func from(ids: [String]) -> [RunModifier] { ids.compactMap { RunModifier(rawValue: $0) } }

    static func config(_ mods: [RunModifier]) -> BreachConfig {
        var c = BreachConfig()
        for mod in mods { mod.apply(to: &c) }
        return c
    }

    /// Credit multiplier for a set of enabled modifiers (1.0 = none).
    static func creditMultiplier(_ mods: [RunModifier]) -> Double {
        1 + mods.reduce(0) { $0 + $1.creditBonus }
    }
}

import Foundation

// What a daily run adds to the BREACH engine: its own random numbers per layer and per
// draft, and the rule of the day. The moving parts are those of the campaign
// (TakedownRules.swift). Mirrors scripts/breach/daily.mjs; scripts/enginecheck/daily.swift
// replays recorded runs to prove it.

extension BreachEngine {
    init(day: DailyHack) { self.init(day: day.seed, twist: day.twist) }

    init(day: UInt64, twist: DailyTwist, deck: BreachDeck = .daily) {
        self.init(seed: day, deck: deck, config: twist.config)
        self.day = day
        self.twist = twist
        layer = 0
        enterLayer()
    }

    /// Every layer starts with a fresh copy of the moving parts.
    mutating func setUpTwist() {
        guard let twist, let job = twist.job else { return }
        rule = JobRule(job: job, loadout: TakedownLoadout())
        switch twist {
        case .floor:
            rule!.floor = .init(every: 1.6, direction: randomInt(2))
        case .lights:
            rule!.lights = .init(patience: 0.45)
            addLight(speed: 1.3, radius: 0.8)
            if columns > 4 { addLight(speed: 1.6, radius: 0.8) }
        case .cold:
            rule!.cold = .init(every: 4.5)
        case .wires:
            rule!.wires = .init(every: isBoss ? 2.6 : 3.8)
        case .dark:
            rule!.ping = 1.2
        case .gold, .swarm:
            break
        }
    }

    /// One order per layer for all twelve exploits; you get the first three you can still use.
    func dailyDraft(_ day: UInt64) -> [BreachExploit] {
        var random = SeededRNG(seed: DailyHack.draftSeed(day, layer))
        var pool = BreachExploit.allCases, order: [BreachExploit] = []
        while !pool.isEmpty { order.append(pool.remove(at: random.index(pool.count))) }
        return Array(order.filter {
            level($0) < $0.maxLevel && !($0 == .reboot && rebootUsed)
        }.prefix(3))
    }

    /// What the rule of the day makes a line worth, without using it up.
    func twistFactor(_ line: [BreachNode]) -> Double {
        switch twist {
        case .lights: return 1 + Double(line.filter { isLit($0.cell) }.count) / Double(max(1, line.count))
        case .cold:   return Double(rule?.cold?.multiplier ?? 1)
        default:      return 1
        }
    }

    /// The same at the moment the line goes off, with a word for the player.
    mutating func twistBonus(_ line: [BreachNode], clutch: Bool) -> (factor: Double, note: String) {
        guard let twist else { return (1, "") }
        let factor = twistFactor(line)
        switch twist {
        case .lights:
            let lit = line.filter { isLit($0.cell) }.count
            return (factor, lit > 0 ? "\(lit) IN THE LIGHT" : "")
        case .cold:
            let held = takeColdBonus()
            return (factor, held > 1 ? "FROZEN SOLID ×\(held)" : "")
        case .wires:
            return (factor, clutch ? "CLUTCH ×\(config.clutchMult.formatted())" : "")
        default:
            return (factor, "")
        }
    }
}

import Foundation

/// Who just opened the app, decided once per launch from the save alone.
enum Arrival: Sendable, Equatable {
    /// Never played: goes straight into the opening.
    case newcomer
    /// Played a version from before BREACH: gets one page on what changed.
    case returning
    case regular

    /// The version whose changes everybody has been told about.
    static let greeting = 2

    init(_ save: SaveData) {
        let played = !save.highScores.isEmpty || save.campaignProgress > 0 || !save.dailyStreakDay.isEmpty
        if save.greeted >= Self.greeting {
            self = .regular
        } else if save.breachBestScore > 0 || save.takedown.attempts > 0 {
            self = .regular
        } else if save.starterCreditsGranted || played {
            self = .returning
        } else {
            self = .newcomer
        }
    }
}

/// What to try next, one thing at a time and in the order in which the game makes sense.
/// Nothing is locked: this only decides what lights up.
enum GuideStep: String, CaseIterable, Sendable {
    case upgrade, campaign, daily, look, modifiers

    /// Remembered in the save next to the other lessons.
    var id: String { "guide." + rawValue }

    /// The line on the recap of a run.
    var pitch: String {
        switch self {
        case .upgrade:   return "Spend your Credits on an upgrade that stays"
        case .campaign:  return "Take on four megacorps and their bosses"
        case .daily:     return "Play today's run, the same one for everyone"
        case .look:      return "Dress up your line, daemons and core"
        case .modifiers: return "Make a run harder and earn more Credits"
        }
    }

    /// The few words on its menu tile.
    var invite: String {
        switch self {
        case .upgrade:   return "Buy your first"
        case .campaign:  return "Start here"
        case .daily:     return "Try today's"
        case .look:      return "Pick a look"
        case .modifiers: return "Earn more"
        }
    }

    /// Deep enough that a harder run is a fair thing to offer.
    private static let modifierLayer = 4

    /// True once there is nothing left to point at: visited, or found without help.
    func isDone(_ save: SaveData) -> Bool {
        if save.takedown.taught.contains(id) { return true }
        switch self {
        case .upgrade:
            return CyberdeckUpgrade.allCases.contains { $0.currentLevel(in: save.cyberdeck) > 0 }
        case .campaign:
            return save.takedown.attempts > 0
        case .daily:
            return !save.dailyStreakDay.isEmpty
        case .look:
            return save.equippedPaletteID != "classic" || save.equippedTrailID != "comet" || save.equippedGlyphID != "classic"
                || save.equippedCoreID != "data"
        case .modifiers:
            return !save.enabledModifierIDs.isEmpty
        }
    }

    private func isReady(_ save: SaveData) -> Bool {
        switch self {
        case .upgrade:
            return CyberdeckUpgrade.allCases.contains { $0.cost(atLevel: 0) <= save.cyberdeck.credits }
        case .modifiers:
            return save.breachBestLayer >= Self.modifierLayer
        case .campaign, .daily, .look:
            return true
        }
    }

    /// nil before the first finished run (there is only one thing to do then) and when all is done.
    static func next(_ save: SaveData) -> GuideStep? {
        guard save.breachBestScore > 0 else { return nil }
        return allCases.first { !$0.isDone(save) && $0.isReady(save) }
    }
}

/// One line of help in the first runs, at the moment it is about. Each is given once.
enum RunTip: String, CaseIterable, Sendable {
    case low, ram, fever, circuit, warden

    var id: String { "run." + rawValue }

    /// Has to fit on one line above the grid.
    var text: String {
        switch self {
        case .low:     return "Low RAM. Long lines refill the most"
        case .ram:     return "RAM is your clock. Links refill it"
        case .fever:   return "Fever: harder hits, slower drain"
        case .circuit: return "Close a loop and all red burns"
        case .warden:  return "Warden: tougher core, more traces"
        }
    }

    func applies(to run: BreachSnapshot) -> Bool {
        switch self {
        case .low:     return run.ramFraction < 0.3
        case .ram:     return true
        case .fever:   return run.fever > 0
        case .circuit: return run.layer >= 2 && run.nodes.contains { $0.kind == .firewall }
        case .warden:  return run.isBoss
        }
    }

    static func next(for run: BreachSnapshot, given: Set<String>) -> RunTip? {
        guard run.phase == .play else { return nil }
        return allCases.first { !given.contains($0.id) && $0.applies(to: run) }
    }
}

extension BreachLesson {
    /// The start of the very first run: four of the lessons. The rest comes up while playing.
    static let opening = [all[0], all[1], all[2], all[6]]
    static let openingID = "opening"
}

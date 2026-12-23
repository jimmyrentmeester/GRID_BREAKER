import Foundation

// DAILY HACK: one BREACH run a day, the same for everyone. Every layer opens with the same
// daemons, every draft offers the same exploits, the deck is a standard one, and each
// weekday has a rule of its own. scripts/breach/daily.mjs holds the same numbers.

/// The rule of the day, Monday to Sunday. The order is part of the contract.
enum DailyTwist: Int, CaseIterable, Identifiable, Sendable {
    case floor, gold, lights, swarm, cold, wires, dark

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .floor:  return "SLIDING FLOOR"
        case .gold:   return "GOLD RUSH"
        case .lights: return "SEARCHLIGHTS"
        case .swarm:  return "WORM SWARM"
        case .cold:   return "COLD SNAP"
        case .wires:  return "TRIPWIRES"
        case .dark:   return "LIGHTS OUT"
        }
    }

    var weekday: String {
        ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][rawValue]
    }

    /// SF Symbol for the week strip.
    var symbol: String {
        switch self {
        case .floor:  return "arrow.left.arrow.right"
        case .gold:   return "cube.fill"
        case .lights: return "light.max"
        case .swarm:  return "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .cold:   return "snowflake"
        case .wires:  return "exclamationmark.triangle.fill"
        case .dark:   return "eye.slash.fill"
        }
    }

    var steps: [String] {
        switch self {
        case .floor: return [
            "Every row slides, one to the left, the next to the right.",
            "Touch a daemon and its row stands still for as long as you hold on.",
            "Link across rows to stop more of the floor."]
        case .gold: return [
            "Gold caches are everywhere. Each one is worth four daemons.",
            "They leave sooner than anything else, and today everything leaves sooner.",
            "Long lines multiply the gold. String the caches together."]
        case .lights: return [
            "Lights wander over the grid. The deeper layers have two.",
            "Leave your fingertip in one for too long and your line is cut.",
            "Daemons in the light hit twice as hard. Grab them and get out."]
        case .swarm: return [
            "Almost half of all daemons are worms, from the first layer on.",
            "They coil up, then hop one cell. Today they do it faster.",
            "Once a worm is on your line it stays put, and it pays double."]
        case .cold: return [
            "Frost along the edges is your warning. You have 1 second.",
            "When it freezes, keep holding your line and do not move.",
            "Sit it out and the line counts double. Move and it is cut."]
        case .wires: return [
            "Red lanes aim at the line you are drawing.",
            "Hold on until your line flashes gold, then let go at once.",
            "A clutch hits for 2.5 times as much today. Too late and you are cut."]
        case .dark: return [
            "You only see what is near your line.",
            "Every few seconds a pulse shows the whole floor.",
            "Remember where the firewalls are, then draw."]
        }
    }

    /// One line above the board during the first seconds.
    var hint: String {
        switch self {
        case .floor:  return "Your line holds its rows still"
        case .gold:   return "Gold is everywhere, but not for long"
        case .lights: return "Fingertip out of the light"
        case .swarm:  return "Link the worms before they hop"
        case .cold:   return "Hold still when it freezes"
        case .wires:  return "Let go when the line flashes gold"
        case .dark:   return "Remember what the pulse shows"
        }
    }

    /// The campaign job whose moving parts this day borrows. Gold and worms only change numbers.
    var job: TakedownJob? {
        switch self {
        case .lights:       return .job(3)
        case .dark:         return .job(6)
        case .wires:        return .job(11)
        case .floor:        return .job(14)
        case .cold:         return .job(15)
        case .gold, .swarm: return nil
        }
    }

    var config: BreachConfig {
        var c = BreachConfig()
        switch self {
        case .floor, .lights, .cold:
            break
        case .gold:
            c.cacheChance = 0.28
            c.baseLife = 3.1
        case .swarm:
            c.wormChance = 0.45
            c.wormFrom = 1
            c.wormHop = 0.65
        case .wires:
            c.sweepFrom = 99        // every lane aims at your line instead
            c.clutchWindow = 0.5
            c.clutchMult = 2.5
        case .dark:
            c.firewallChance = 0.08
            c.firewallLife = 4.5
        }
        return c
    }
}

/// One calendar day of the daily, taken from a single instant, so a run across midnight
/// stays one day.
struct DailyHack: Sendable, Equatable {
    /// "yyyy-MM-dd", as the save remembers it.
    let key: String
    /// The day before, for the streak.
    let yesterday: String
    /// The date as a number, 20261223.
    let seed: UInt64
    let twist: DailyTwist

    /// Always the Gregorian calendar, whatever the phone uses, or not everyone gets the same day.
    init(_ date: Date = Date(), timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func parts(_ date: Date) -> (key: String, number: Int) {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            let y = c.year ?? 2000, m = c.month ?? 1, d = c.day ?? 1
            return (String(format: "%04d-%02d-%02d", y, m, d), y * 10000 + m * 100 + d)
        }
        let today = parts(date)
        key = today.key
        yesterday = parts(calendar.date(byAdding: .day, value: -1, to: date) ?? date).key
        seed = UInt64(today.number)
        // Sunday is 1 in Foundation, and the week starts on Monday here.
        twist = DailyTwist(rawValue: (calendar.component(.weekday, from: date) + 5) % 7) ?? .floor
    }

    /// What you did in one layer never changes how the next one opens.
    static func layerSeed(_ day: UInt64, _ layer: Int) -> UInt64 { day * 1000 + UInt64(layer) }
    static func draftSeed(_ day: UInt64, _ layer: Int) -> UInt64 { day * 1000 + 500 + UInt64(layer) }

    /// A result to send to friends: they can play the very same run.
    func shareText(score: Int, layer: Int, longest: Int, streak: Int, link: String) -> String {
        var lines = ["GRID_BREAKER ▦ Daily Hack · \(key)",
                     "\(twist.title)",
                     "◆ \(score.formatted())   ⬇ layer \(layer)   🔗 \(longest)"]
        if streak > 1 { lines.append("📆 \(streak)-day streak") }
        lines.append(link)
        return lines.joined(separator: "\n")
    }
}

extension BreachDeck {
    /// The daily: the same for everyone, or bought upgrades would decide the score.
    static let daily = BreachDeck(ramBonus: 4, linkBonus: 0.05, ghosts: 1, feverBonus: 1)
}

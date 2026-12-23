import Foundation

/// Everything that can sit on a BREACH grid: five kinds in a run, and the pieces that
/// campaign rules add. The raw value doubles as the shape index the renderer uses, so
/// the order is part of the contract.
enum BreachKind: Int, Sendable, Equatable {
    case daemon, armored, cache, firewall, worm
    case packet, port, segment, key, bar, ice

    var title: String {
        switch self {
        case .daemon:   return "DAEMON"
        case .armored:  return "ARMORED"
        case .cache:    return "DATA CACHE"
        case .firewall: return "FIREWALL"
        case .worm:     return "WORM"
        case .packet:   return "PACKET"
        case .port:     return "PORT"
        case .segment:  return "SEGMENT"
        case .key:      return "KEY"
        case .bar:      return "GOLD"
        case .ice:      return "ICE"
        }
    }

    /// One line for the first time you meet it in a run. A daemon needs none.
    var introduction: String? {
        switch self {
        case .daemon, .packet, .port, .segment, .key, .bar, .ice: return nil
        case .armored:  return "Link two others first, then this one"
        case .cache:    return "Pays the most, leaves the soonest"
        case .firewall: return "Cuts your line. Draw around it"
        case .worm:     return "Coils up, then hops one cell"
        }
    }
}

/// Roguelite upgrades for a single BREACH run: after every breached core you draft
/// one of three. They stack up to `maxLevel` and are gone when the run ends. No
/// rarity tiers and nothing to buy: every exploit is equally likely to show up.
///
/// The case order is the draft pool order, so it is load-bearing for replays.
enum BreachExploit: String, CaseIterable, Identifiable, Sendable {
    case fork, amp, ghost, cold, leech, circuit, buffer, honeypot, reboot, surge, primer, burner

    var id: String { rawValue }

    var maxLevel: Int {
        switch self {
        case .reboot, .burner: return 1
        case .circuit, .honeypot, .primer: return 2
        default: return 3
        }
    }

    var title: String {
        switch self {
        case .fork:     return "Fork"
        case .amp:      return "Amplifier"
        case .ghost:    return "Ghost line"
        case .cold:     return "Cold boot"
        case .leech:    return "Leech"
        case .circuit:  return "Short circuit"
        case .buffer:   return "Deep buffer"
        case .honeypot: return "Honeypot"
        case .reboot:   return "Reboot"
        case .surge:    return "Surge"
        case .primer:   return "Primer"
        case .burner:   return "Burner"
        }
    }

    var detail: String {
        switch self {
        case .fork:     return "Every detonation arcs to a neighbouring daemon."
        case .amp:      return "Each extra link multiplies harder."
        case .ghost:    return "Pass through one firewall per layer."
        case .cold:     return "The grid slows down while you hold a line."
        case .leech:    return "Every link feeds you more RAM."
        case .circuit:  return "Close a loop with 3 links. Loops hit harder."
        case .buffer:   return "+5s maximum RAM, filled now."
        case .honeypot: return "Gold caches spawn far more often."
        case .reboot:   return "Once per run: survive running out of RAM."
        case .surge:    return "Fever charges 35% faster."
        case .primer:   return "Every line starts one link stronger."
        case .burner:   return "Lines of 5+ burn the firewalls beside them."
        }
    }

    /// SF Symbol shown on the draft card and in the HUD.
    var symbol: String {
        switch self {
        case .fork:     return "arrow.triangle.branch"
        case .amp:      return "waveform.path.ecg"
        case .ghost:    return "eye.slash.fill"
        case .cold:     return "snowflake"
        case .leech:    return "drop.fill"
        case .circuit:  return "arrow.triangle.2.circlepath"
        case .buffer:   return "memorychip"
        case .honeypot: return "cube.fill"
        case .reboot:   return "power"
        case .surge:    return "bolt.fill"
        case .primer:   return "plus.diamond.fill"
        case .burner:   return "flame.fill"
        }
    }
}

/// Every balance number of BREACH. Tuned with scripted bots (docs/CONCEPTS.md); the
/// golden traces in `scripts/enginecheck` pin the behaviour, so changing a value here
/// means regenerating them.
struct BreachConfig: Sendable {
    // RAM: the clock you are always racing.
    var ramBase = 20.0
    var drain = 1.0
    var drainPerLayer = 0.07
    var drainAccel = 0.008
    /// Extra drain per second while a line is held: greed has a price.
    var holdDrain = 0.5
    var refillLink = 0.42
    var refillSolo = 0.25
    var refillLong = 0.22
    var refillLayer = 12.0
    var cutCost = 3.0

    // Node lifespans.
    var baseLife = 3.6
    var lifeDecay = 0.93
    var minLife = 1.7
    var firewallLife = 3.4

    // Spawning.
    var spawn = 0.50
    var spawnDecay = 0.94
    var minSpawn = 0.24
    var targetBase = 5.0
    var targetPerLayer = 0.55
    var firewallChance = 0.05
    var firewallPerLayer = 0.012
    var firewallMax = 0.15
    var cacheChance = 0.05
    var armoredChance = 0.16
    var armoredFrom = 2
    var wormChance = 0.10
    var wormFrom = 3
    var wormHop = 0.8
    var cooldown = 0.32

    // Scoring. Damage to the core and score are the same number.
    var multPerLink = 0.5
    var ampPerLevel = 0.12
    /// Early cores take several lines from a good player, also in Fever (DECISIONS D30).
    var coreBase = 480.0
    var coreGrowth = 1.34
    var bossFactor = 1.35
    var bossEvery = 4
    var breachBonus = 50

    // Fever and closed circuits.
    var heatPerLink = 0.034
    var feverTime = 6.0
    var feverMult = 1.5
    var circuitMin = 4
    var circuitMult = 1.5

    // Trace sweeps.
    var sweepFrom = 3
    var sweepEvery = 7.0
    var sweepBoss = 3.4
    var sweepWarn = 1.25
    var sweepLive = 0.28

    /// CLUTCH: let go within this many seconds of a trace hitting your line.
    var clutchWindow = 0.4
    var clutchMult = 1.5
    /// OVERKILL: leftover damage carries into the next core, up to this share of it.
    var carryMax = 0.2

    // Grid and touch.
    var gridGrowLayer = 6
    var linkRadius = 0.47
    var wallRadius = 0.31
    var breachTime = 1.5

    /// Credits a finished run pays, before the Salvage bonus. A slow curve: scores grow
    /// with every layer, what they buy should not.
    func credits(forScore score: Int) -> Double {
        score > 0 ? 3.2 * pow(Double(score), 0.55) : 0
    }

    func points(_ kind: BreachKind) -> Int {
        switch kind {
        case .daemon:   return 10
        case .armored:  return 25
        case .cache:    return 40
        case .worm:     return 20
        case .firewall, .packet, .port, .ice: return 0
        case .segment:  return 15
        case .key, .bar: return 20
        }
    }
}

/// What the player's permanent Cyberdeck contributes to a BREACH run. Smaller per
/// level than in Endless, because exploits already grow a run from the inside.
struct BreachDeck: Sendable, Equatable {
    var ramBonus = 0.0
    var linkBonus = 0.0
    /// Firewalls the line may pass through, once each, for the whole run.
    var ghosts = 0
    var feverBonus = 0.0
    /// An exploit that is installed before the first layer.
    var start: BreachExploit?

    static let starter = BreachDeck()

    static let ramPerLevel = 1.5
    static let linkPerLevel = 0.025
    static let feverPerLevel = 0.75
}

extension BreachDeck {
    init(_ deck: Cyberdeck) {
        ramBonus = Self.ramPerLevel * Double(deck.ramLevel)
        linkBonus = Self.linkPerLevel * Double(deck.decodeSpeedLevel)
        ghosts = deck.shieldLevel
        feverBonus = Self.feverPerLevel * Double(deck.feverLevel)
        start = deck.start.flatMap { $0.isMaxed(in: deck) ? $0.startExploit : nil }
    }
}

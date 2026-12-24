import Foundation

// The RAP SHEET: what the corps have on you. Every achievement is a charge, every charge puts a
// price on your head, and the total makes you a bigger threat. All of it is decided here and
// stored in the save; Game Center only gets a copy.

/// Everything that charges count. A total adds up over a lifetime, the rest is a record.
enum Tally: String, CaseIterable, Sendable {
    // BREACH runs. `layer` is also raised from the save.
    case layer, cleanLayer, handicapLayer, strippedLayer
    // Runs: BREACH, the daily and Protocol.
    case cores, fevers, feverRush, clutchesInRun, cutsInRun, lastSecond
    // Any line, anywhere.
    case links, line, loops, clutches, showOff, saves
    // BREACH and the daily: cores without a job attached.
    case oneLine, burned
    // The campaign.
    case jobs, argus, hydra, midas, zero, alerts, stars
    // The other modes.
    case streak, rules, contracts
    // The gear.
    case maxedTracks, looks
    // Classic.
    case classicScore, classicStreak, powerUps, bigGrid

    /// Fevers in one run that make a `feverRush`. In Classic the number of v1.3, elsewhere they come much faster.
    static let classicRush = 3, breachRush = 12

    static func boss(_ corp: Corp) -> Tally {
        switch corp {
        case .halcyon: return .argus
        case .helix:   return .hydra
        case .aurum:   return .midas
        case .kryos:   return .zero
        }
    }
}

/// How bad it is, and what it adds to your bounty.
enum Severity: Int, CaseIterable, Sendable, Comparable {
    case petty = 500, serious = 1_500, federal = 4_000

    var bounty: Int { rawValue }
    var title: String {
        switch self {
        case .petty:   return "Petty"
        case .serious: return "Serious"
        case .federal: return "Federal"
        }
    }

    static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
}

struct Charge: Identifiable, Sendable, Equatable {
    enum Chapter: String, CaseIterable, Identifiable, Sendable {
        case depth = "Break-ins", line = "Line work", takedown = "Takedown", jobs = "Daily and Protocol"
        case gear = "Career", classic = "Classic", sealed = "Sealed"
        var id: String { rawValue }
    }

    /// The last part of the Game Center id, the key in the save and the name of the badge.
    let id: String
    let chapter: Chapter
    let severity: Severity
    let title: String
    /// What to do for it. For a sealed charge: what you did.
    let text: String
    let tally: Tally
    let goal: Int
    /// A sealed charge shows this until it opens.
    var clue: String?

    var isSealed: Bool { clue != nil }
    var bounty: Int { severity.bounty }
    var gameCenterID: String { "nl.gridbreaker.ach.\(id)" }
    /// Counting along makes sense from here on. "0 of 1" tells nobody anything.
    var counts: Bool { goal > 1 }

    static func == (a: Charge, b: Charge) -> Bool { a.id == b.id }
    static func charge(_ id: String) -> Charge? { all.first { $0.id == id } }

    /// Within a chapter from easy to hard. The ids of v1.3 (firstfever, feverloop, streak25, failsafe, toolbelt,
    /// grid4x4, score100, score250, score500, core1, core5, core10, maxtrack) are live in Game Center:
    /// they can never change, and must keep meaning what they meant.
    /// The goals are paced: a first run should bring two or three, and later runs one at a time.
    /// `node scripts/breach/charges-pace.mjs` shows it. Look there before making anything easier.
    static let all: [Charge] = [
        Charge(id: "breach1", chapter: .depth, severity: .petty, title: "Breaking and entering",
               text: "Break your first core.", tally: .cores, goal: 1),
        Charge(id: "layer6", chapter: .depth, severity: .petty, title: "Trespassing",
               text: "Reach layer 6 in Breach.", tally: .layer, goal: 6),
        Charge(id: "layer12", chapter: .depth, severity: .serious, title: "Deep cover",
               text: "Reach layer 12 in Breach.", tally: .layer, goal: 12),
        Charge(id: "handicap5", chapter: .depth, severity: .serious, title: "Reckless conduct",
               text: "Reach layer 5 in Breach with a modifier on.", tally: .handicapLayer, goal: 5),
        Charge(id: "clean10", chapter: .depth, severity: .serious, title: "No fingerprints",
               text: "Reach layer 10 in Breach without a single cut.", tally: .cleanLayer, goal: 10),
        Charge(id: "layer15", chapter: .depth, severity: .federal, title: "Below the radar",
               text: "Reach layer 15 in Breach.", tally: .layer, goal: 15),
        Charge(id: "stripped5", chapter: .depth, severity: .federal, title: "Nothing to lose",
               text: "Reach layer 5 in Breach with all four modifiers on.", tally: .strippedLayer, goal: 5),
        Charge(id: "layer18", chapter: .depth, severity: .federal, title: "Rock bottom",
               text: "Reach layer 18 in Breach.", tally: .layer, goal: 18),

        Charge(id: "firstfever", chapter: .line, severity: .petty, title: "Disturbing the peace",
               text: "Start a Fever.", tally: .fevers, goal: 1),
        Charge(id: "failsafe", chapter: .line, severity: .petty, title: "Plausible deniability",
               text: "Let a ghost charge or a shield take the blame for a mistake.", tally: .saves, goal: 1),
        Charge(id: "clutch25", chapter: .line, severity: .petty, title: "Narrow escape",
               text: "Let go just before a trace cuts your line, 25 times.", tally: .clutches, goal: 25),
        Charge(id: "loop50", chapter: .line, severity: .petty, title: "Loophole",
               text: "Close 50 loops by ending your line where it began.", tally: .loops, goal: 50),
        Charge(id: "feverloop", chapter: .line, severity: .petty, title: "Fever dream",
               text: "Start 3 Fevers in one Classic run, or 12 in any other run.", tally: .feverRush, goal: 1),
        Charge(id: "line8", chapter: .line, severity: .serious, title: "Daisy chain",
               text: "Set off a line of 8.", tally: .line, goal: 8),
        Charge(id: "oneline", chapter: .line, severity: .serious, title: "One clean hit",
               text: "Break a core with a single line.", tally: .oneLine, goal: 1),
        Charge(id: "clutch10", chapter: .line, severity: .serious, title: "Escape artist",
               text: "Get away with 10 clutches in one run.", tally: .clutchesInRun, goal: 10),
        Charge(id: "burn6", chapter: .line, severity: .serious, title: "Arson",
               text: "Burn 6 firewalls with one line in Breach or the daily hack.", tally: .burned, goal: 6),
        Charge(id: "line10", chapter: .line, severity: .serious, title: "Chain reaction",
               text: "Set off a line of 10.", tally: .line, goal: 10),
        Charge(id: "line12", chapter: .line, severity: .federal, title: "Conspiracy",
               text: "Set off a line of 12.", tally: .line, goal: 12),

        Charge(id: "core1", chapter: .takedown, severity: .petty, title: "First job",
               text: "Finish a campaign job.", tally: .jobs, goal: 1),
        Charge(id: "core5", chapter: .takedown, severity: .petty, title: "Career criminal",
               text: "Finish 5 campaign jobs.", tally: .jobs, goal: 5),
        Charge(id: "argus", chapter: .takedown, severity: .serious, title: "Blindsided",
               text: "Beat ARGUS.", tally: .argus, goal: 1),
        Charge(id: "hydra", chapter: .takedown, severity: .serious, title: "Heartbreaker",
               text: "Beat HYDRA.", tally: .hydra, goal: 1),
        Charge(id: "midas", chapter: .takedown, severity: .serious, title: "Bank robbery",
               text: "Beat MIDAS.", tally: .midas, goal: 1),
        Charge(id: "zero", chapter: .takedown, severity: .serious, title: "Meltdown",
               text: "Beat ZERO.", tally: .zero, goal: 1),
        Charge(id: "alert1", chapter: .takedown, severity: .serious, title: "Full alert",
               text: "Beat a boss with every defence online.", tally: .alerts, goal: 1),
        Charge(id: "core10", chapter: .takedown, severity: .federal, title: "Hostile takeover",
               text: "Finish the whole campaign.", tally: .jobs, goal: Campaign.count),
        Charge(id: "alert4", chapter: .takedown, severity: .federal, title: "Against all odds",
               text: "Beat all four bosses with every defence online.", tally: .alerts, goal: 4),
        Charge(id: "stars48", chapter: .takedown, severity: .federal, title: "The perfect crime",
               text: "Earn every star in the campaign.", tally: .stars, goal: Campaign.count * 3),

        Charge(id: "streak3", chapter: .jobs, severity: .petty, title: "Repeat offender",
               text: "Play the daily hack 3 days in a row.", tally: .streak, goal: 3),
        Charge(id: "contract4", chapter: .jobs, severity: .petty, title: "Under contract",
               text: "Finish 4 jobs in one Protocol run.", tally: .contracts, goal: 4),
        Charge(id: "streak7", chapter: .jobs, severity: .serious, title: "Creature of habit",
               text: "Play the daily hack 7 days in a row.", tally: .streak, goal: 7),
        Charge(id: "week", chapter: .jobs, severity: .serious, title: "Full rotation",
               text: "Play the daily hack under each of its 7 rules.", tally: .rules, goal: 7),
        Charge(id: "contract12", chapter: .jobs, severity: .federal, title: "Organized crime",
               text: "Finish 12 jobs in one Protocol run.", tally: .contracts, goal: 12),

        Charge(id: "links3k", chapter: .gear, severity: .petty, title: "Identity theft",
               text: "Link \(3_000.formatted()) daemons.", tally: .links, goal: 3_000),
        Charge(id: "maxtrack", chapter: .gear, severity: .serious, title: "Illegal upgrade",
               text: "Finish a Cyberdeck upgrade.", tally: .maxedTracks, goal: 1),
        Charge(id: "looks", chapter: .gear, severity: .serious, title: "Master of disguise",
               text: "Change your line, daemons, core and colours, all at once.", tally: .looks, goal: 4),
        Charge(id: "cores100", chapter: .gear, severity: .serious, title: "Demolition crew",
               text: "Break 100 cores.", tally: .cores, goal: 100),
        Charge(id: "maxall", chapter: .gear, severity: .federal, title: "Armed and dangerous",
               text: "Finish every Cyberdeck upgrade.", tally: .maxedTracks, goal: CyberdeckUpgrade.allCases.count),
        Charge(id: "links25k", chapter: .gear, severity: .federal, title: "Grand larceny",
               text: "Link \(25_000.formatted()) daemons.", tally: .links, goal: 25_000),

        Charge(id: "score100", chapter: .classic, severity: .petty, title: "Juvenile record",
               text: "Score 100 in Classic.", tally: .classicScore, goal: 100),
        Charge(id: "toolbelt", chapter: .classic, severity: .petty, title: "Possession of tools",
               text: "Grab a power-up in Classic.", tally: .powerUps, goal: 1),
        Charge(id: "grid4x4", chapter: .classic, severity: .petty, title: "Land grab",
               text: "Make the grid grow to 4×4 in Classic.", tally: .bigGrid, goal: 1),
        Charge(id: "streak25", chapter: .classic, severity: .petty, title: "Steady hands",
               text: "Make 25 clean hits in a row in Classic.", tally: .classicStreak, goal: 25),
        Charge(id: "score250", chapter: .classic, severity: .petty, title: "Old habits",
               text: "Score 250 in Classic.", tally: .classicScore, goal: 250),
        Charge(id: "score500", chapter: .classic, severity: .serious, title: "Cold case",
               text: "Score 500 in Classic.", tally: .classicScore, goal: 500),

        Charge(id: "worstenemy", chapter: .sealed, severity: .petty, title: "Own worst enemy",
               text: "Get cut 10 times in one run.", tally: .cutsInRun, goal: 10,
               clue: "Nobody does this on purpose."),
        Charge(id: "flatline", chapter: .sealed, severity: .serious, title: "Flatline",
               text: "Break a core with less than a second of RAM left.", tally: .lastSecond, goal: 1,
               clue: "Dead people do not finish jobs. Usually."),
        Charge(id: "showoff", chapter: .sealed, severity: .serious, title: "Show-off",
               text: "Close a loop just before a trace cuts it.", tally: .showOff, goal: 1,
               clue: "Two tricks, one move."),
    ]
}

/// Where the total bounty puts you. Higher levels bring looks for the Loadout, never power.
struct Threat: Sendable, Equatable, Identifiable {
    let level: Int
    let name: String
    let bounty: Int
    var id: Int { level }

    static let all = [
        Threat(level: 1, name: "Nobody", bounty: 0),
        Threat(level: 2, name: "Nuisance", bounty: 2_500),
        Threat(level: 3, name: "Suspect", bounty: 8_000),
        Threat(level: 4, name: "Fugitive", bounty: 18_000),
        Threat(level: 5, name: "Public enemy", bounty: 35_000),
        Threat(level: 6, name: "Most wanted", bounty: 55_000),
    ]

    static func at(_ bounty: Int) -> Threat { all.last { $0.bounty <= bounty } ?? all[0] }
    var next: Threat? { Self.all.first { $0.level == level + 1 } }
}

/// The part of the save about achievements. Nothing in it ever goes down.
struct RapSheet: Codable, Sendable, Equatable {
    /// `Tally` raw values.
    var tally: [String: Int] = [:]
    /// Charge id, and when it was filed.
    var filed: [String: Date] = [:]
    /// Filed since the sheet was last opened.
    var unread: Set<String> = []
    /// The daily rules that have been played.
    var rules: Set<Int> = []
    /// What Game Center already had was taken over. Once, or erasing progress would not last.
    var imported = false

    subscript(_ key: Tally) -> Int { tally[key.rawValue] ?? 0 }

    mutating func raise(_ key: Tally, to value: Int) {
        if value > self[key] { tally[key.rawValue] = value }
    }
    mutating func add(_ count: Int, to key: Tally) { if count > 0 { tally[key.rawValue] = self[key] + count } }

    func isFiled(_ charge: Charge) -> Bool { filed[charge.id] != nil }
    var bounty: Int { Charge.all.filter(isFiled).reduce(0) { $0 + $1.bounty } }
    var threat: Threat { .at(bounty) }
    var count: Int { Charge.all.filter(isFiled).count }

    /// How far along, never past the goal. A filed charge is always full.
    func progress(_ charge: Charge) -> Int { isFiled(charge) ? charge.goal : min(self[charge.tally], charge.goal) }
    func fraction(_ charge: Charge) -> Double { Double(progress(charge)) / Double(charge.goal) }

    /// Files everything that is due, in the order of the list.
    mutating func settle(on date: Date) -> [Charge] {
        let due = Charge.all.filter { !isFiled($0) && self[$0.tally] >= $0.goal }
        for charge in due { file(charge, on: date) }
        return due
    }

    mutating func file(_ charge: Charge, on date: Date) {
        guard !isFiled(charge) else { return }
        filed[charge.id] = date
        unread.insert(charge.id)
    }

    /// Takes over what Game Center remembers from an older version or another device. Old news, so not unread.
    mutating func adopt(_ ids: Set<String>, on date: Date) {
        imported = true
        for charge in Charge.all where ids.contains(charge.gameCenterID) && !isFiled(charge) { filed[charge.id] = date }
    }

    /// Takes over what another copy of this sheet has learned since.
    mutating func merge(_ other: RapSheet) {
        tally.merge(other.tally, uniquingKeysWith: max)
        unread.formUnion(other.filed.keys.filter { filed[$0] == nil })
        filed.merge(other.filed) { mine, _ in mine }
        rules.formUnion(other.rules)
        imported = imported || other.imported
    }

    /// What you are closest to. Only charges that count along and have a start; one per tally,
    /// because the next rung of the same ladder is not another plan.
    func nearest(_ limit: Int) -> [Charge] {
        var seen: Set<Tally> = []
        return Charge.all.filter { !isFiled($0) && !$0.isSealed && $0.counts && self[$0.tally] > 0 }
            .sorted { fraction($0) == fraction($1) ? $0.goal < $1.goal : fraction($0) > fraction($1) }
            .filter { seen.insert($0.tally).inserted }
            .prefix(limit).map { $0 }
    }

    /// The next step for whoever has no start on anything: the first open charge of the list.
    var suggestion: Charge? { Charge.all.first { !isFiled($0) && !$0.isSealed } }
}

extension RapSheet {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        tally = c.lenient(.tally, or: tally)
        filed = c.lenient(.filed, or: filed)
        unread = c.lenient(.unread, or: unread)
        rules = c.lenient(.rules, or: rules)
        imported = c.lenient(.imported, or: imported)
    }

    /// Everything that the rest of the save already knows. Safe to call at any time.
    mutating func read(_ save: SaveData) {
        raise(.layer, to: save.breachBestLayer)
        // Older saves kept no count: whoever got to layer n broke at least the cores above it.
        raise(.cores, to: save.breachBestLayer - 1)
        raise(.jobs, to: max(save.campaignProgress, save.takedown.finished))
        for corp in Corp.allCases where save.takedown.isDone(corp.boss) { raise(.boss(corp), to: 1) }
        raise(.alerts, to: save.takedown.fullAlert.count)
        raise(.stars, to: max(save.campaignStars.reduce(0, +), save.takedown.totalStars))
        raise(.streak, to: save.dailyStreak)
        raise(.rules, to: rules.count)
        raise(.contracts, to: save.protocolBestLayer - 1)
        raise(.maxedTracks, to: CyberdeckUpgrade.allCases.filter { $0.isMaxed(in: save.cyberdeck) }.count)
        raise(.looks, to: [!["comet", "none"].contains(save.equippedTrailID), save.equippedGlyphID != "classic",
                           save.equippedCoreID != "data", save.equippedPaletteID != "classic"].filter { $0 }.count)
        raise(.classicScore, to: save.highScores.map(\.score).max() ?? 0)
    }
}

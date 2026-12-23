import Foundation

// TAKEDOWN: the campaign, played with the line of BREACH. Four corps with three jobs and
// a boss each. Every job adds one rule and takes one of the boss's defences offline. The
// design is in docs/TAKEDOWN.md; scripts/breach/takedown.mjs holds the same numbers.

enum Corp: String, CaseIterable, Identifiable, Sendable, Codable {
    case halcyon, helix, aurum, kryos

    var id: String { rawValue }
    var name: String { rawValue.uppercased() }

    var trade: String {
        switch self {
        case .halcyon: return "Surveillance"
        case .helix:   return "Living code"
        case .aurum:   return "Private banking"
        case .kryos:   return "Cold storage"
        }
    }

    var line: String {
        switch self {
        case .halcyon: return "They watch nine billion people. Go look back."
        case .helix:   return "Their security has a pulse. And an appetite."
        case .aurum:   return "Every vault opens for the right pattern."
        case .kryos:   return "Whole cities on ice. Bring heat."
        }
    }

    var weapon: StolenWeapon {
        switch self {
        case .halcyon: return .overseer
        case .helix:   return .fang
        case .aurum:   return .touch
        case .kryos:   return .stasis
        }
    }

    var jobs: [TakedownJob] { TakedownJob.all.filter { $0.corp == self && !$0.isBoss } }
    var boss: TakedownJob { TakedownJob.all.first { $0.corp == self && $0.isBoss }! }
}

/// What a beaten boss leaves behind. One comes along to any fight.
enum StolenWeapon: String, CaseIterable, Identifiable, Sendable, Codable {
    case overseer, fang, touch, stasis

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overseer: return "OVERSEER"
        case .fang:     return "HYDRA FANG"
        case .touch:    return "GOLDEN TOUCH"
        case .stasis:   return "STASIS"
        }
    }

    var detail: String {
        switch self {
        case .overseer: return "At 5 links the world slows down for a moment."
        case .fang:     return "Lines of 4 or more bite two extra daemons."
        case .touch:    return "The first daemon of every line turns to gold and pays 1 second of RAM."
        case .stasis:   return "Once per fight, a cut freezes and your line survives."
        }
    }
}

/// What a boss can lose before the fight, one per job.
enum BossDefence: String, CaseIterable, Identifiable, Sendable {
    case unblinking, shield, secondEye, venom, dark, brood
    case hidden, interest, tripwires, armour, drift, snaps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unblinking: return "Never blinks"
        case .shield:     return "Number shield"
        case .secondEye:  return "Second eye"
        case .venom:      return "Venom trail"
        case .dark:       return "Fights in the dark"
        case .brood:      return "Calls its brood"
        case .hidden:     return "Hidden combination"
        case .interest:   return "Compound interest"
        case .tripwires:  return "Tripwires"
        case .armour:     return "Ice armour"
        case .drift:      return "Sliding floor"
        case .snaps:      return "Cold snaps"
        }
    }

    /// What changes in the boss fight once this is gone.
    func offline(_ boss: String) -> String {
        switch self {
        case .unblinking: return "\(boss) blinks now. Blinks take double damage."
        case .shield:     return "The shield is gone."
        case .secondEye:  return "One eye left."
        case .venom:      return "\(boss) no longer leaves firewalls behind."
        case .dark:       return "The lights stay on."
        case .brood:      return "\(boss) fights alone."
        case .hidden:     return "The combination of \(boss) stays in view."
        case .interest:   return "\(boss) no longer heals behind closed doors."
        case .tripwires:  return "The tripwires are gone."
        case .armour:     return "No more ice to soak up your hits."
        case .drift:      return "The floor stands still."
        case .snaps:      return "\(boss) can no longer freeze you."
        }
    }
}

struct TakedownJob: Identifiable, Sendable, Equatable {
    enum Rule: String, Sendable {
        case courier, tumbler, lights, infection, dark, brood
        case pattern, interest, tripwire, thaw, drift, snap
        case argus, hydra, midas, zero
    }

    /// 1-based. Four per corp, the boss last, so ids match the sixteen cores of old.
    let id: Int
    let corp: Corp
    let name: String
    let rule: Rule
    let columns: Int
    /// The BREACH layer whose pace and pieces this job borrows.
    var tier: Int
    /// PROTOCOL plays the same jobs with goals and paces of its own.
    var goal: Int
    let unit: String
    /// Seconds to beat for the third star.
    let par: Int
    let verb: String
    let detail: String
    /// One line above the board during the first seconds.
    let hint: String
    /// The boss defence that goes offline; nil for a boss.
    var defence: BossDefence?
    /// Overrides on `TakedownJob.baseConfig`.
    var tune: @Sendable (inout BreachConfig) -> Void = { _ in }

    var isBoss: Bool { defence == nil }
    var countsDamage: Bool { unit == "damage" }

    static func == (a: TakedownJob, b: TakedownJob) -> Bool { a.id == b.id }
    static func job(_ id: Int) -> TakedownJob? { all.first { $0.id == id } }

    /// Jobs are short, so the clock is kinder than in a run, and lanes only come from rules.
    static var baseConfig: BreachConfig {
        var c = BreachConfig()
        c.ramBase = 24
        c.drain = 0.72
        c.sweepFrom = 99
        return c
    }

    var config: BreachConfig {
        var c = Self.baseConfig
        tune(&c)
        return c
    }

    /// One star for the job, one for never being cut, one for beating par.
    func stars(won: Bool, cuts: Int, seconds: Double) -> Int {
        won ? 1 + (cuts == 0 ? 1 : 0) + (seconds <= Double(par) ? 1 : 0) : 0
    }

    /// Credits, before the Salvage bonus. A lost job still pays for what got done.
    func credits(progress: Double, newStars: Int) -> Double {
        (isBoss ? 140 : 70) * max(0, min(1, progress)) + 40 * Double(newStars)
    }

    static let all: [TakedownJob] = [
        TakedownJob(id: 1, corp: .halcyon, name: "DEAD DROP", rule: .courier, columns: 4, tier: 1,
                    goal: 44, unit: "data", par: 30,
                    verb: "Carry the packet from IN to OUT in one line.",
                    detail: "Every daemon on the way makes it worth more.",
                    hint: "Start on IN, end on OUT", defence: .unblinking,
                    tune: { $0.firewallChance = 0.08 }),
        TakedownJob(id: 2, corp: .halcyon, name: "TUMBLERS", rule: .tumbler, columns: 4, tier: 2,
                    goal: 8, unit: "tumblers", par: 32,
                    verb: "Let go at exactly the number in the lock.",
                    detail: "A closed loop opens any number.",
                    hint: "Big number = links you need", defence: .shield,
                    tune: { $0.firewallChance = 0.05 }),
        TakedownJob(id: 3, corp: .halcyon, name: "SEARCHLIGHT", rule: .lights, columns: 5, tier: 2,
                    goal: 1300, unit: "damage", par: 34,
                    verb: "Keep your fingertip out of the light.",
                    detail: "Daemons caught in the light hit twice as hard.",
                    hint: "Fingertip out of the light", defence: .secondEye,
                    tune: { $0.firewallChance = 0.03 }),
        TakedownJob(id: 4, corp: .halcyon, name: "ARGUS", rule: .argus, columns: 5, tier: 3,
                    goal: 3200, unit: "damage", par: 60,
                    verb: "The eye follows your finger. Stay ahead of it.",
                    detail: "Hit it between looks.",
                    hint: "It hunts your fingertip",
                    tune: { $0.firewallChance = 0.03 }),
        TakedownJob(id: 5, corp: .helix, name: "QUARANTINE", rule: .infection, columns: 5, tier: 2,
                    goal: 44, unit: "spores", par: 34,
                    verb: "Close a loop to burn every spore on the grid.",
                    detail: "They spread. Wait for more, but not too long.",
                    hint: "Loop: end where you began", defence: .venom,
                    tune: {
                        $0.firewallChance = 0
                        $0.heatPerLink = 0
                        $0.targetBase = 9
                        $0.armoredChance = 0
                        $0.cacheChance = 0.03
                        $0.spawn = 0.3
                    }),
        TakedownJob(id: 6, corp: .helix, name: "THE NEST", rule: .dark, columns: 5, tier: 2,
                    goal: 1500, unit: "damage", par: 34,
                    verb: "No lights. Your line is the lamp.",
                    detail: "A pulse shows the whole floor every few seconds.",
                    hint: "Remember what the pulse shows", defence: .dark,
                    tune: { $0.firewallChance = 0.10; $0.firewallLife = 5.5 }),
        TakedownJob(id: 7, corp: .helix, name: "BROOD", rule: .brood, columns: 5, tier: 2,
                    goal: 150, unit: "segments", par: 28,
                    verb: "Start at the bright tail and follow the body.",
                    detail: "Take a whole hatchling in one line and it counts double.",
                    hint: "Start at the ringed tail", defence: .brood,
                    tune: { $0.firewallChance = 0.03; $0.armoredChance = 0 }),
        TakedownJob(id: 8, corp: .helix, name: "HYDRA", rule: .hydra, columns: 5, tier: 3,
                    goal: 5000, unit: "damage", par: 50,
                    verb: "Strip the body from the tail, then hit the heart.",
                    detail: "Never touch the head.",
                    hint: "Tail first. Never the head",
                    tune: { $0.firewallChance = 0; $0.armoredChance = 0; $0.targetBase = 6 }),
        TakedownJob(id: 9, corp: .aurum, name: "COMBINATION", rule: .pattern, columns: 4, tier: 2,
                    goal: 36, unit: "keys", par: 38,
                    verb: "Watch the keys light up, then draw them in that order.",
                    detail: "The order hides. A wrong key costs a second and shows it again.",
                    hint: "Watch, then draw 1, 2, 3", defence: .hidden,
                    tune: { $0.firewallChance = 0.03; $0.armoredChance = 0; $0.targetBase = 4 }),
        TakedownJob(id: 10, corp: .aurum, name: "INTEREST", rule: .interest, columns: 5, tier: 2,
                    goal: 150, unit: "gold", par: 40,
                    verb: "Bars grow until they are gone. Cash in late.",
                    detail: "Three bars in one line count double.",
                    hint: "Higher numbers pay more", defence: .interest,
                    tune: {
                        $0.firewallChance = 0.07
                        $0.armoredChance = 0
                        $0.cacheChance = 0
                        $0.targetBase = 4
                    }),
        TakedownJob(id: 11, corp: .aurum, name: "TRIPWIRE", rule: .tripwire, columns: 5, tier: 2,
                    goal: 2400, unit: "damage", par: 28,
                    verb: "Let go just before a tripwire fires through your line.",
                    detail: "Playing it safe hardly leaves a scratch.",
                    hint: "Let go when your line turns gold", defence: .tripwires,
                    tune: { $0.firewallChance = 0.02; $0.clutchWindow = 0.6; $0.sweepWarn = 1.4 }),
        TakedownJob(id: 12, corp: .aurum, name: "MIDAS", rule: .midas, columns: 5, tier: 3,
                    goal: 3200, unit: "damage", par: 48,
                    verb: "Draw the combination, then empty the vault.",
                    detail: "While it stands open, everything turns to gold.",
                    hint: "Open it with the keys first",
                    tune: { $0.firewallChance = 0.03; $0.armoredChance = 0 }),
        TakedownJob(id: 13, corp: .kryos, name: "THAW", rule: .thaw, columns: 5, tier: 2,
                    goal: 36, unit: "blocks", par: 38,
                    verb: "Set lines off beside the ice.",
                    detail: "It takes two blasts. Lines of 5 or more melt it at once.",
                    hint: "Lines only melt ice beside them", defence: .armour,
                    tune: { $0.firewallChance = 0.02; $0.armoredChance = 0; $0.targetBase = 7 }),
        TakedownJob(id: 14, corp: .kryos, name: "DRIFT", rule: .drift, columns: 5, tier: 2,
                    goal: 1500, unit: "damage", par: 40,
                    verb: "The floor slides. Catch what comes past.",
                    detail: "A row you hold stands still.",
                    hint: "Hold a row to stop it", defence: .drift,
                    tune: { $0.firewallChance = 0.07 }),
        TakedownJob(id: 15, corp: .kryos, name: "COLD SNAP", rule: .snap, columns: 5, tier: 2,
                    goal: 1500, unit: "damage", par: 32,
                    verb: "When it freezes, hold still.",
                    detail: "A line that sits out a freeze counts double.",
                    hint: "Frost means: stop moving", defence: .snaps,
                    tune: { $0.firewallChance = 0.04 }),
        TakedownJob(id: 16, corp: .kryos, name: "ZERO", rule: .zero, columns: 5, tier: 3,
                    goal: 4500, unit: "damage", par: 50,
                    verb: "Keep hitting it. Every hit burns hotter.",
                    detail: "Leave it alone and it cools down and heals.",
                    hint: "Lines of 3 or more heat it up",
                    tune: { $0.firewallChance = 0.04 }),
    ]
}

/// What a player brings into a job.
struct TakedownLoadout: Sendable, Equatable {
    var exploits: [BreachExploit: Int] = [:]
    var weapon: StolenWeapon?
    /// Boss defences that are still online.
    var defences: Set<BossDefence> = []
}

/// Everything the campaign remembers. Stars never buy power, only cosmetics.
struct TakedownSave: Codable, Sendable, Equatable {
    /// Best stars per job, indexed by `job.id - 1`.
    var stars = [Int](repeating: 0, count: TakedownJob.all.count)
    /// Bosses beaten with every defence online.
    var fullAlert: Set<Int> = []
    /// Exploits kept per corp: corp id, then exploit id, then level.
    var loot: [String: [String: Int]] = [:]
    var weapon: StolenWeapon?
    /// Lessons that have been given (`JobLesson.id`), so time slows down for each only once.
    var taught: Set<String> = []
    /// Fights started, so every offer of exploits is a different one.
    var attempts = 0

    func stars(_ job: TakedownJob) -> Int { stars.indices.contains(job.id - 1) ? stars[job.id - 1] : 0 }
    func isDone(_ job: TakedownJob) -> Bool { stars(job) > 0 }
    var totalStars: Int { stars.reduce(0, +) }
    var finished: Int { TakedownJob.all.filter(isDone).count }
    var isComplete: Bool { finished == TakedownJob.all.count }

    var weapons: [StolenWeapon] { Corp.allCases.filter { isDone($0.boss) }.map(\.weapon) }
    func defences(of corp: Corp) -> Set<BossDefence> { Set(corp.jobs.filter { !isDone($0) }.compactMap(\.defence)) }

    func exploits(in corp: Corp) -> [BreachExploit: Int] {
        var out: [BreachExploit: Int] = [:]
        for (key, level) in loot[corp.id] ?? [:] {
            if let exploit = BreachExploit(rawValue: key) { out[exploit] = level }
        }
        return out
    }

    func loadout(for job: TakedownJob, fullAlert: Bool = false) -> TakedownLoadout {
        TakedownLoadout(exploits: exploits(in: job.corp), weapon: weapon.flatMap { weapons.contains($0) ? $0 : nil },
                        defences: !job.isBoss ? [] : fullAlert ? Set(job.corp.jobs.compactMap(\.defence)) : defences(of: job.corp))
    }

    /// Banks a won fight. Returns whether it was the first win.
    mutating func bank(_ job: TakedownJob, stars earned: Int, fullAlert: Bool) -> Bool {
        guard earned > 0 else { return false }
        let first = !isDone(job)
        while stars.count < job.id { stars.append(0) }
        stars[job.id - 1] = max(stars[job.id - 1], min(3, earned))
        if job.isBoss {
            if fullAlert { self.fullAlert.insert(job.id) }
            if first { weapon = job.corp.weapon }
        }
        return first
    }

    /// Three exploits to choose from after a job.
    func offer(for job: TakedownJob) -> [BreachExploit] {
        let owned = exploits(in: job.corp)
        var rng = SeededRNG(seed: UInt64(job.id * 97 + attempts))
        var pool = BreachExploit.allCases.filter { (owned[$0] ?? 0) < $0.maxLevel }
        var picks: [BreachExploit] = []
        while picks.count < 3 && !pool.isEmpty { picks.append(pool.remove(at: rng.index(pool.count))) }
        return picks
    }

    mutating func keep(_ exploit: BreachExploit, in corp: Corp) {
        loot[corp.id, default: [:]][exploit.rawValue, default: 0] += 1
    }
}

extension TakedownSave {
    /// One unreadable field costs that field, never the campaign (see SaveData).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        stars = c.lenient(.stars, or: stars)
        while stars.count < TakedownJob.all.count { stars.append(0) }
        fullAlert = c.lenient(.fullAlert, or: fullAlert)
        loot = c.lenient(.loot, or: loot)
        weapon = c.lenient(.weapon, or: weapon)
        attempts = c.lenient(.attempts, or: attempts)
        taught = c.lenient(.taught, or: taught)
    }
}

extension BreachExploit {
    /// Some exploits recharge per layer or per run. In the campaign that is once per job.
    var jobDetail: String {
        switch self {
        case .ghost:  return "Pass through one firewall per job."
        case .reboot: return "Once per job: survive running out of RAM."
        default:      return detail
        }
    }
}

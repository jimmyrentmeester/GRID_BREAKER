import Foundation

/// A short "what's new" briefing shown the first time a core introduces a mechanic.
struct CoreFeature: Sendable, Equatable {
    let title: String       // e.g. "Armored daemons"
    let detail: String      // one-line how-to
    let symbol: String      // SF Symbol
}

/// A campaign chapter — a themed group of cores that introduces ONE new mechanic
/// family and gives the player room to practise it before the next chapter. The
/// climax of each chapter is a `isBoss` core. Pure data; the level select reads it.
struct Chapter: Identifiable, Sendable, Equatable {
    let id: Int             // 1-based chapter number
    let title: String       // e.g. "The Outer Net"
    let tagline: String     // one-line netrunner flavour for the chapter header
}

/// One campaign "data core" — a hand-tuned **time-attack** level: reach
/// `targetScore` before the `timeBudget`-second RAM countdown runs out.
/// `difficultyBias` offsets the engine's difficulty scaling so later cores run at
/// a faster, busier pace. Mechanics are gated in **cumulatively**; a new one is
/// introduced only at the start of a chapter (with a `briefing`), then practised.
/// Pure data; the engine and UI read it.
/// The PROTOCOL objective a boss core runs during the fight (none on normal cores).
enum BossObjective: Sendable, Equatable { case none, daemonSet, dmz, both }

struct DataCore: Identifiable, Sendable, Equatable {
    let id: Int            // 1-based core number / order
    let chapter: Int       // which chapter this core belongs to
    let name: String
    let targetScore: Int
    let timeBudget: TimeInterval
    let difficultyBias: Int
    /// Chapter finale — a tougher climax that runs a PROTOCOL objective (see bossObjective).
    var isBoss: Bool = false
    /// On a boss, which PROTOCOL objective layers onto the time-attack fight.
    var bossObjective: BossObjective = .none
    // Cumulative feature gates.
    var armored: Bool = false
    var bombs: Bool = false
    var fever: Bool = false
    var cache: Bool = false
    var worm: Bool = false
    var powerKinds: [PowerUpKind] = []
    var grid4x4: Bool = false
    /// What's newly introduced on this core (nil = nothing new to explain).
    var briefing: CoreFeature? = nil
}

enum Campaign {
    /// The chapters. One new mechanic per chapter, then practice, then a boss — so a new
    /// idea always gets breathing room (fixes the "introduces new things too fast" feedback).
    static let chapters: [Chapter] = [
        Chapter(id: 1, title: "The Outer Net",
                tagline: "Low ICE, fat data. A good place to learn the trade."),
        Chapter(id: 2, title: "Corporate ICE",
                tagline: "Live firewalls now. Stay clean and the grid catches Fever."),
        Chapter(id: 3, title: "Deep Systems",
                tagline: "Caches worth a fortune, worms that won't sit still."),
        Chapter(id: 4, title: "The Core",
                tagline: "Every system, full tilt. Crack the Monolith."),
    ]

    /// The tuned ladder, grouped into 4 chapters (16 cores). A new mechanic appears only on
    /// a chapter's intro core (with a briefing); the next core(s) practise it before the
    /// chapter boss. Targets dip slightly at each chapter open (a breather to learn the new
    /// mechanic) then climb within the chapter — a gentle sawtooth, not a single steep ramp.
    /// `difficultyBias` (spawn speed + density + hazards) flattens within a chapter and steps
    /// up between chapters. Calibrate with the multi-skill headless sim before shipping.
    static let cores: [DataCore] = [
        // ── Chapter 1 · The Outer Net — new: armored ───────────────────────────────
        DataCore(id: 1, chapter: 1, name: "Sector-7 Cache", targetScore: 18, timeBudget: 55, difficultyBias: 0,
                 briefing: CoreFeature(title: "Decode the grid",
                                       detail: "Tap glowing daemons before they expire. Hit the target before RAM runs out.",
                                       symbol: "circle.grid.cross.fill")),
        DataCore(id: 2, chapter: 1, name: "Open Relay", targetScore: 26, timeBudget: 55, difficultyBias: 10),
        DataCore(id: 3, chapter: 1, name: "Sentinel Gate", targetScore: 34, timeBudget: 58, difficultyBias: 25,
                 armored: true,
                 briefing: CoreFeature(title: "Armored daemons",
                                       detail: "Shells take two taps: crack the shell, then decode.",
                                       symbol: "lock.shield.fill")),
        DataCore(id: 4, chapter: 1, name: "Lockchain", targetScore: 44, timeBudget: 60, difficultyBias: 45,
                 isBoss: true, bossObjective: .daemonSet, armored: true,
                 briefing: CoreFeature(title: "Daemon set",
                                       detail: "Numbered daemons appear. Tap them in order, from 1 up, for a big bonus. Wrong order is a miss.",
                                       symbol: "list.number")),
        // ── Chapter 2 · Corporate ICE — new: firewall bombs, Fever ──────────────────
        DataCore(id: 5, chapter: 2, name: "Cold Storage Node", targetScore: 40, timeBudget: 60, difficultyBias: 55,
                 armored: true, bombs: true,
                 briefing: CoreFeature(title: "Firewalls",
                                       detail: "Never tap a red firewall, it ends the run. Let it expire safely.",
                                       symbol: "exclamationmark.triangle.fill")),
        DataCore(id: 6, chapter: 2, name: "Minefield", targetScore: 52, timeBudget: 64, difficultyBias: 75,
                 armored: true, bombs: true),
        DataCore(id: 7, chapter: 2, name: "Overload", targetScore: 62, timeBudget: 66, difficultyBias: 95,
                 armored: true, bombs: true, fever: true,
                 briefing: CoreFeature(title: "Fever mode",
                                       detail: "Chain 8 clean decodes to trigger Fever: ×2 score and golden nodes.",
                                       symbol: "bolt.fill")),
        DataCore(id: 8, chapter: 2, name: "Trap Room", targetScore: 74, timeBudget: 68, difficultyBias: 120,
                 isBoss: true, bossObjective: .dmz, armored: true, bombs: true, fever: true,
                 briefing: CoreFeature(title: "DMZ purge",
                                       detail: "A red intrusion zone spreads: clear every cell in it before the overrun fills the grid.",
                                       symbol: "hexagon.fill")),
        // ── Chapter 3 · Deep Systems — new: data caches, worms ──────────────────────
        DataCore(id: 9, chapter: 3, name: "Data Vault", targetScore: 70, timeBudget: 68, difficultyBias: 130,
                 armored: true, bombs: true, fever: true, cache: true,
                 briefing: CoreFeature(title: "Data cache",
                                       detail: "Grab the data cache fast, it's a big score spike. Missing it is harmless.",
                                       symbol: "square.stack.3d.up.fill")),
        DataCore(id: 10, chapter: 3, name: "Black Market Ledger", targetScore: 84, timeBudget: 70, difficultyBias: 160,
                 armored: true, bombs: true, fever: true, cache: true, worm: true,
                 briefing: CoreFeature(title: "Worm daemon",
                                       detail: "The worm hops to a nearby cell. Catch it where it lands.",
                                       symbol: "scribble.variable")),
        DataCore(id: 11, chapter: 3, name: "Infestation", targetScore: 100, timeBudget: 70, difficultyBias: 195,
                 armored: true, bombs: true, fever: true, cache: true, worm: true),
        DataCore(id: 12, chapter: 3, name: "The Hunt", targetScore: 116, timeBudget: 72, difficultyBias: 225,
                 isBoss: true, bossObjective: .daemonSet, armored: true, bombs: true, fever: true, cache: true, worm: true,
                 briefing: CoreFeature(title: "Daemon set",
                                       detail: "Longer ordered chains now, on a busy board. Crack the sequence in order for the bonus.",
                                       symbol: "list.number")),
        // ── Chapter 4 · The Core — new: power-ups, grid 4×4 ─────────────────────────
        DataCore(id: 13, chapter: 4, name: "Daemon Foundry", targetScore: 110, timeBudget: 72, difficultyBias: 230,
                 armored: true, bombs: true, fever: true, cache: true, worm: true,
                 powerKinds: [.timeFreeze],
                 briefing: CoreFeature(title: "Power-up: Freeze",
                                       detail: "Tap the ❄ pickup to freeze the RAM clock and the grid for a few seconds.",
                                       symbol: "snowflake")),
        DataCore(id: 14, chapter: 4, name: "Quarantine Vault", targetScore: 130, timeBudget: 74, difficultyBias: 260,
                 armored: true, bombs: true, fever: true, cache: true, worm: true,
                 powerKinds: [.timeFreeze, .overclock, .purge],
                 briefing: CoreFeature(title: "Power-ups: Overclock and Purge",
                                       detail: "⚡ doubles your score for a while; 🌀 instantly clears every firewall.",
                                       symbol: "sparkles")),
        DataCore(id: 15, chapter: 4, name: "Black ICE Core", targetScore: 150, timeBudget: 70, difficultyBias: 285,
                 armored: true, bombs: true, fever: true, cache: true, worm: true,
                 powerKinds: [.timeFreeze, .overclock, .purge], grid4x4: true,
                 briefing: CoreFeature(title: "Grid expansion",
                                       detail: "Reach the halfway mark and the grid grows to 4×4: more targets, faster.",
                                       symbol: "square.grid.4x3.fill")),
        DataCore(id: 16, chapter: 4, name: "The Monolith", targetScore: 180, timeBudget: 72, difficultyBias: 310,
                 isBoss: true, bossObjective: .both, armored: true, bombs: true, fever: true, cache: true, worm: true,
                 powerKinds: [.timeFreeze, .overclock, .purge], grid4x4: true,
                 briefing: CoreFeature(title: "The Monolith",
                                       detail: "Every system at once: daemon sets and purge zones, full tilt. Crack it and the grid is yours.",
                                       symbol: "crown.fill")),
    ]

    static func core(id: Int) -> DataCore? { cores.first { $0.id == id } }
    static var count: Int { cores.count }

    /// Chapter lookup + the cores within a chapter (in order).
    static func chapter(id: Int) -> Chapter? { chapters.first { $0.id == id } }
    static func cores(inChapter chapterID: Int) -> [DataCore] { cores.filter { $0.chapter == chapterID } }
}

extension DataCore {
    /// Mastery rating (0–3) for a finished attempt. Time-attack-friendly + cumulative:
    /// ★ clear · ★★ clear flawless OR fast · ★★★ clear flawless AND fast. "Flawless" =
    /// zero mistakes (pure skill — a shield can't buy it); "fast" = cleared with ≥25% of
    /// the RAM clock still left. Stars only ever unlock cosmetics, never access or power.
    func stars(ramRemaining: TimeInterval, mistakes: Int, won: Bool) -> Int {
        guard won else { return 0 }
        let flawless = mistakes == 0
        let fast = ramRemaining >= timeBudget * 0.25
        return 1 + ((flawless || fast) ? 1 : 0) + ((flawless && fast) ? 1 : 0)
    }
}

/// What the player has done so far, as far as earned cosmetics care.
struct Feats: Sendable, Equatable {
    var stars = 0
    var campaignProgress = 0
    /// The last *counted* streak: grants are permanent, so one that lapses later revokes nothing.
    var dailyStreak = 0
    /// The deepest BREACH layer ever reached.
    var breachLayer = 0
    /// Corps whose boss is beaten.
    var bosses: Set<Corp> = []
    /// The threat level on the rap sheet, from 1.
    var threat = 1
}

/// An earn-only unlock condition for a prestige cosmetic (Cosmetics 2.0 —
/// docs/MONETIZATION.md). This is where the "stars only ever unlock cosmetics"
/// promise above is cashed in. Prestige cosmetics can NEVER be bought: money buys
/// patronage, skill buys prestige — separate axes. Pure rule, no UI, no I/O.
enum Prestige: Sendable, Equatable {
    case stars(Int)          // total campaign stars ≥ n
    case campaignComplete    // every core cleared
    case allStars            // every core at 3★
    case dailyStreak(Int)    // a counted Daily-Hack streak ≥ n days
    case breachLayer(Int)    // a BREACH run that reached layer n
    case boss(Corp)          // this corp's boss beaten in the campaign
    case threat(Int)         // a threat level on the rap sheet

    /// How far along, and how far to go. Never past the goal.
    func progress(_ feats: Feats) -> (now: Int, goal: Int) {
        let (now, goal): (Int, Int)
        switch self {
        case .stars(let n):       (now, goal) = (feats.stars, n)
        case .allStars:           (now, goal) = (feats.stars, Campaign.count * 3)
        case .campaignComplete:   (now, goal) = (feats.campaignProgress, Campaign.count)
        case .dailyStreak(let n): (now, goal) = (feats.dailyStreak, n)
        case .breachLayer(let n): (now, goal) = (feats.breachLayer, n)
        case .boss(let corp):     (now, goal) = (feats.bosses.contains(corp) ? 1 : 0, 1)
        case .threat(let n):      (now, goal) = (feats.threat, n)
        }
        return (min(now, goal), goal)
    }

    func met(_ feats: Feats) -> Bool {
        let (now, goal) = progress(feats)
        return now >= goal
    }

    /// Shop label: what to do to earn it — a transparent goal, never a mystery.
    var goal: String {
        switch self {
        case .stars(let n):       return "Earn \(n)★ in Campaign"
        case .campaignComplete:   return "Finish all \(Campaign.count) campaign jobs"
        case .allStars:           return "Earn all \(Campaign.count * 3)★"
        case .dailyStreak(let n): return "\(n)-day Daily streak"
        case .breachLayer(let n): return "Reach Breach layer \(n)"
        case .boss(let corp):     return "Beat \(corp.boss.name)"
        case .threat(let n):      return "Be a \(Threat.all[n - 1].name.lowercased()) on your rap sheet"
        }
    }

    /// Progress for the shop card ("18/24★" style).
    func progressLabel(_ feats: Feats) -> String {
        let (now, goal) = progress(feats)
        switch self {
        case .stars, .allStars:   return "\(now)/\(goal)★"
        case .campaignComplete:   return "\(now)/\(goal)"
        case .dailyStreak:        return "\(now)/\(goal) days"
        case .breachLayer:        return "Layer \(now)/\(goal)"
        case .boss:               return self.goal
        case .threat:             return "Threat level \(now)/\(goal)"
        }
    }
}

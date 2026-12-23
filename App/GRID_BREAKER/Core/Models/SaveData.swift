import Foundation

/// One persisted high-score entry.
struct HighScoreEntry: Codable, Sendable, Identifiable, Equatable {
    var id = UUID()
    var score: Int
    var date: Date

    enum CodingKeys: String, CodingKey { case id, score, date }
}

/// The whole persisted save: meta-progression + leaderboard.
///
/// Versioned + tolerant: every field has a default so older saves decode without
/// crashing when new fields are added (ground-truth Part 3.3). Bump `version`
/// when a migration is needed.
struct SaveData: Codable, Sendable {
    var version: Int = 1
    var cyberdeck: Cyberdeck = .starter
    var highScores: [HighScoreEntry] = []
    var soundEnabled: Bool = true
    var hapticsEnabled: Bool = true
    var musicVolume: Double = 0.85
    var sfxVolume: Double = 0.7
    /// Soundtrack: the tracks (`MusicSector` raw values) that are switched off, and whether
    /// the rest plays in random order.
    var tracksOff: [String] = []
    var shuffleTracks: Bool = false
    /// Best score on the daily challenge, and the day key ("yyyy-MM-dd") it belongs
    /// to — a new day resets the comparison.
    var dailyBestScore: Int = 0
    var dailyBestDay: String = ""
    /// Consecutive-day streak on the Daily Hack, and the day key it was last counted on
    /// — the retention ritual (a reason to open the app every day).
    var dailyStreak: Int = 0
    var dailyStreakDay: String = ""
    /// The campaign: TAKEDOWN.
    var takedown = TakedownSave()
    /// The tap campaign that came before it: cores cleared, best scores and stars. Kept,
    /// because what was earned with it still counts toward the prestige cosmetics.
    var campaignProgress: Int = 0
    var campaignBests: [Int] = []
    var campaignStars: [Int] = []
    /// Whether the how-to-play explainer has been shown once.
    var tutorialSeen: Bool = false
    /// Whether the one-time starter-CR "payday" has been granted (during onboarding).
    var starterCreditsGranted: Bool = false
    /// Cosmetic palette IDs the player owns (Classic is always owned).
    var ownedPaletteIDs: [String] = ["classic"]
    /// Currently equipped palette ID.
    var equippedPaletteID: String = "classic"
    /// Tap-trail skin IDs owned ("none" + "comet" are free/default).
    var ownedTrailIDs: [String] = ["none", "comet"]
    /// Currently equipped tap-trail skin ID.
    var equippedTrailID: String = "comet"
    /// Node glyph-set IDs owned ("classic" is always owned).
    var ownedGlyphIDs: [String] = ["classic"]
    /// Currently equipped node glyph set.
    var equippedGlyphID: String = "classic"
    /// Core IDs owned ("data" is always owned; the rest is earned) and the one that is equipped.
    var ownedCoreIDs: [String] = ["data"]
    var equippedCoreID: String = "data"
    /// App-icon style IDs owned ("classic" is always owned). Which icon is *equipped*
    /// lives in iOS itself (`UIApplication.alternateIconName`), not here.
    var ownedIconIDs: [String] = ["classic"]
    /// BREACH run-modifier IDs currently enabled (harder run → more Credits). Persisted
    /// so the choice carries between runs.
    var enabledModifierIDs: [String] = []

    /// Best BREACH run: its score, and the deepest layer ever reached.
    var breachBestScore: Int = 0
    var breachBestLayer: Int = 0
    /// Best PROTOCOL run since it is a run of TAKEDOWN jobs.
    var protocolBestScore: Int = 0
    var protocolBestLayer: Int = 0
    /// Raw values of the `BreachKind`s that have been introduced, so each is explained once.
    var breachSeenKinds: [Int] = []
    /// The version whose changes this player has been told about (`Arrival.greeting`).
    var greeted: Int = 0
    /// The achievements: what was filed, and the counts behind them.
    var rapSheet = RapSheet()

    enum CodingKeys: String, CodingKey {
        case version, cyberdeck, highScores, soundEnabled, hapticsEnabled, campaignProgress, tutorialSeen
        case musicVolume, sfxVolume, tracksOff, shuffleTracks, dailyBestScore, dailyBestDay, dailyStreak, dailyStreakDay
        case ownedPaletteIDs, equippedPaletteID, ownedTrailIDs, equippedTrailID
        case ownedGlyphIDs, equippedGlyphID, ownedCoreIDs, equippedCoreID, ownedIconIDs
        case starterCreditsGranted, campaignBests, campaignStars
        case enabledModifierIDs
        case breachBestScore, breachBestLayer, breachSeenKinds, takedown, rapSheet
        case protocolBestScore, protocolBestLayer
        case greeted
    }

    static let empty = SaveData()

    /// Insert a score, keep the top `limit` sorted descending.
    mutating func insertScore(_ score: Int, on date: Date, limit: Int = 5) {
        guard score > 0 else { return }
        highScores.append(HighScoreEntry(score: score, date: date))
        highScores.sort { $0.score > $1.score }
        if highScores.count > limit { highScores.removeLast(highScores.count - limit) }
    }

    /// True if `score` would land on the (descending, capped) leaderboard.
    func isHighScore(_ score: Int, limit: Int = 5) -> Bool {
        guard score > 0 else { return false }
        return highScores.count < limit || score > (highScores.map(\.score).min() ?? 0)
    }
}

// MARK: - Tolerant decoding (back-compatible persistence, ground-truth Part 3.3)
//
// Synthesized Codable does NOT apply property defaults for missing keys, so a
// save written by an older build (lacking a newer field) would otherwise fail to
// decode and silently wipe the player's progress. These custom decoders fill any
// missing or unreadable field with its default: one bad value may cost that value, never
// the rest of the save. Defined in extensions so the memberwise inits
// (e.g. `Cyberdeck()`, `.starter`) are preserved.

extension KeyedDecodingContainer {
    /// The stored value, or `fallback` when it is missing or not what it should be.
    func lenient<T: Decodable>(_ key: Key, or fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

/// A list element that may be unreadable, so that it does not take the list with it.
private struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

extension Cyberdeck {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        ramLevel = c.lenient(.ramLevel, or: ramLevel)
        decodeSpeedLevel = c.lenient(.decodeSpeedLevel, or: decodeSpeedLevel)
        shieldLevel = c.lenient(.shieldLevel, or: shieldLevel)
        feverLevel = c.lenient(.feverLevel, or: feverLevel)
        salvageLevel = c.lenient(.salvageLevel, or: salvageLevel)
        credits = c.lenient(.credits, or: credits)
        start = c.lenient(.start, or: start)
    }
}

extension HighScoreEntry {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = c.lenient(.id, or: UUID())
        let score = try c.decode(Int.self, forKey: .score)
        let date = c.lenient(.date, or: Date(timeIntervalSince1970: 0))
        self.init(id: id, score: score, date: date)
    }
}

extension SaveData {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        version = c.lenient(.version, or: version)
        cyberdeck = c.lenient(.cyberdeck, or: cyberdeck)
        highScores = c.lenient(.highScores, or: [Lenient<HighScoreEntry>]()).compactMap(\.value)
        soundEnabled = c.lenient(.soundEnabled, or: soundEnabled)
        hapticsEnabled = c.lenient(.hapticsEnabled, or: hapticsEnabled)
        musicVolume = c.lenient(.musicVolume, or: musicVolume)
        sfxVolume = c.lenient(.sfxVolume, or: sfxVolume)
        tracksOff = c.lenient(.tracksOff, or: tracksOff)
        shuffleTracks = c.lenient(.shuffleTracks, or: shuffleTracks)
        dailyBestScore = c.lenient(.dailyBestScore, or: dailyBestScore)
        dailyBestDay = c.lenient(.dailyBestDay, or: dailyBestDay)
        dailyStreak = c.lenient(.dailyStreak, or: dailyStreak)
        dailyStreakDay = c.lenient(.dailyStreakDay, or: dailyStreakDay)
        takedown = c.lenient(.takedown, or: takedown)
        campaignProgress = c.lenient(.campaignProgress, or: campaignProgress)
        campaignBests = c.lenient(.campaignBests, or: campaignBests)
        campaignStars = c.lenient(.campaignStars, or: campaignStars)
        tutorialSeen = c.lenient(.tutorialSeen, or: tutorialSeen)
        starterCreditsGranted = c.lenient(.starterCreditsGranted, or: starterCreditsGranted)
        ownedPaletteIDs = c.lenient(.ownedPaletteIDs, or: ownedPaletteIDs)
        if !ownedPaletteIDs.contains("classic") { ownedPaletteIDs.append("classic") }
        equippedPaletteID = c.lenient(.equippedPaletteID, or: equippedPaletteID)
        ownedTrailIDs = c.lenient(.ownedTrailIDs, or: ownedTrailIDs)
        if !ownedTrailIDs.contains("none") { ownedTrailIDs.append("none") }
        if !ownedTrailIDs.contains("comet") { ownedTrailIDs.append("comet") }
        equippedTrailID = c.lenient(.equippedTrailID, or: equippedTrailID)
        ownedGlyphIDs = c.lenient(.ownedGlyphIDs, or: ownedGlyphIDs)
        if !ownedGlyphIDs.contains("classic") { ownedGlyphIDs.append("classic") }
        equippedGlyphID = c.lenient(.equippedGlyphID, or: equippedGlyphID)
        ownedCoreIDs = c.lenient(.ownedCoreIDs, or: ownedCoreIDs)
        if !ownedCoreIDs.contains("data") { ownedCoreIDs.append("data") }
        equippedCoreID = c.lenient(.equippedCoreID, or: equippedCoreID)
        ownedIconIDs = c.lenient(.ownedIconIDs, or: ownedIconIDs)
        if !ownedIconIDs.contains("classic") { ownedIconIDs.append("classic") }
        enabledModifierIDs = c.lenient(.enabledModifierIDs, or: enabledModifierIDs)
        breachBestScore = c.lenient(.breachBestScore, or: breachBestScore)
        breachBestLayer = c.lenient(.breachBestLayer, or: breachBestLayer)
        protocolBestScore = c.lenient(.protocolBestScore, or: protocolBestScore)
        protocolBestLayer = c.lenient(.protocolBestLayer, or: protocolBestLayer)
        breachSeenKinds = c.lenient(.breachSeenKinds, or: breachSeenKinds)
        greeted = c.lenient(.greeted, or: greeted)
        rapSheet = c.lenient(.rapSheet, or: rapSheet)
    }
}

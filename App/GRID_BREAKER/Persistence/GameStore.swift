import Foundation

/// Owns the persisted meta-state (Cyberdeck + high scores) and the only paths
/// that mutate it. The authority for meta-progression (ground-truth Part 1.1):
/// the game session reads the deck, and reports its score here exactly once.
///
/// Persists JSON to UserDefaults — simple, non-secret save data. Decoding is
/// tolerant: a missing/corrupt blob falls back to a fresh save (Part 3.3).
@MainActor
@Observable
final class GameStore {
    private(set) var save: SaveData
    private let config: GameConfig
    private let defaults: UserDefaults
    private let key = "gridbreaker.save.v1"

    init(config: GameConfig = .default, defaults: UserDefaults = .standard) {
        self.config = config
        self.defaults = defaults
        let data = defaults.data(forKey: key)
        if let data, let decoded = try? JSONDecoder().decode(SaveData.self, from: data) {
            self.save = decoded
        } else {
            self.save = .empty
            // Not even readable as a save: keep the bytes, the next write replaces the original.
            if let data { defaults.set(data, forKey: key + ".damaged") }
        }
    }

    var cyberdeck: Cyberdeck { save.cyberdeck }
    var highScores: [HighScoreEntry] { save.highScores }
    var soundEnabled: Bool { save.soundEnabled }

    func setSoundEnabled(_ on: Bool) {
        save.soundEnabled = on
        persist()
    }

    var hapticsEnabled: Bool { save.hapticsEnabled }
    func setHapticsEnabled(_ on: Bool) {
        save.hapticsEnabled = on
        persist()
    }

    // MARK: BREACH run modifiers (harder run → more Credits)

    var enabledModifiers: [RunModifier] { RunModifier.from(ids: save.enabledModifierIDs) }
    /// Credit multiplier from the currently-enabled modifiers (1.0 = none).
    var runCreditMultiplier: Double { RunModifier.creditMultiplier(enabledModifiers) }
    func isModifierOn(_ id: String) -> Bool { save.enabledModifierIDs.contains(id) }
    func toggleModifier(_ id: String) {
        if let i = save.enabledModifierIDs.firstIndex(of: id) { save.enabledModifierIDs.remove(at: i) }
        else { save.enabledModifierIDs.append(id) }
        persist()
    }

    var musicVolume: Double { save.musicVolume }
    func setMusicVolume(_ v: Double) {
        save.musicVolume = min(1, max(0, v))
        persist()
    }

    var sfxVolume: Double { save.sfxVolume }
    func setSfxVolume(_ v: Double) {
        save.sfxVolume = min(1, max(0, v))
        persist()
    }

    var shuffleTracks: Bool { save.shuffleTracks }
    func setShuffleTracks(_ on: Bool) {
        save.shuffleTracks = on
        persist()
    }

    func playlist(seed: UInt64, turn: Int) -> MusicPlaylist {
        MusicPlaylist(off: save.tracksOff, shuffled: save.shuffleTracks, seed: seed, turn: turn)
    }
    func isTrackOn(_ track: MusicSector) -> Bool { playlist(seed: 0, turn: 0).tracks.contains(track) }
    /// Returns false when nothing changed: the last track stays on.
    func setTrack(_ track: MusicSector, on: Bool) -> Bool {
        var tracks = Set(playlist(seed: 0, turn: 0).tracks)
        if on { tracks.insert(track) } else { tracks.remove(track) }
        guard !tracks.isEmpty else { return false }
        save.tracksOff = MusicSector.allCases.filter { !tracks.contains($0) }.map(\.rawValue)
        persist()
        return true
    }

    /// Whether the one-time starter Credits have been granted — also the reliable
    /// "this is a brand-new player" flag the launch flow keys off.
    var starterCreditsGranted: Bool { save.starterCreditsGranted }

    // MARK: Onboarding meta-loop (Phase B)

    /// The one-time "payday" granted at the end of onboarding so the shops aren't
    /// abstract — enough for a first Cyberdeck upgrade + a cheap cosmetic.
    static let starterCredits = 150

    /// Grant the starter CR once (idempotent). Returns the amount granted (0 if already
    /// granted), so the caller can drive a count-up to the right number.
    @discardableResult
    func grantStarterCredits() -> Int {
        guard !save.starterCreditsGranted else { return 0 }
        save.starterCreditsGranted = true
        save.cyberdeck.credits += Self.starterCredits
        persist()
        return Self.starterCredits
    }

    var arrival: Arrival { Arrival(save) }
    func markGreeted() {
        guard save.greeted < Arrival.greeting else { return }
        save.greeted = Arrival.greeting
        persist()
    }

    /// The first run starts with the opening, until it has been played or skipped.
    var needsOpening: Bool { breachBestScore == 0 && !campaign.taught.contains(BreachLesson.openingID) }
    var guideStep: GuideStep? { GuideStep.next(save) }

    /// Wipe gameplay progress (Credits, upgrades, scores, cosmetics, campaign) to a
    /// fresh start. Keeps the player's *preferences* (sound/haptics) and that they've
    /// already seen the tutorial — those aren't "progress".
    func resetProgress() {
        var fresh = SaveData.empty
        fresh.soundEnabled = save.soundEnabled
        fresh.hapticsEnabled = save.hapticsEnabled
        fresh.musicVolume = save.musicVolume
        fresh.sfxVolume = save.sfxVolume
        fresh.tracksOff = save.tracksOff
        fresh.shuffleTracks = save.shuffleTracks
        fresh.tutorialSeen = save.tutorialSeen
        // Onboarding state isn't "gameplay progress" — keep it so we don't re-grant CR.
        fresh.starterCreditsGranted = save.starterCreditsGranted
        fresh.greeted = save.greeted
        // Or Game Center would hand every old achievement back at the next launch.
        fresh.rapSheet.imported = true
        save = fresh
        persist()
    }

    // MARK: Cosmetics (palettes) — color-agnostic; the UI owns the catalog.

    var equippedPaletteID: String { save.equippedPaletteID }
    func ownsPalette(_ id: String) -> Bool { save.ownedPaletteIDs.contains(id) }

    // MARK: Prestige cosmetics (earn-only — Cosmetics 2.0)

    /// Campaign stars (0…48). Stars from the tap campaign of before count if they were more.
    var totalStars: Int { max(save.campaignStars.reduce(0, +), save.takedown.totalStars) }
    /// The last *counted* Daily-Hack streak, regardless of whether it has lapsed
    /// since — prestige grants are permanent, so "reached 7 at some point" counts.
    var lastDailyStreak: Int { save.dailyStreak }
    var feats: Feats {
        Feats(stars: totalStars, campaignProgress: campaignProgress, dailyStreak: lastDailyStreak,
              breachLayer: breachBestLayer, bosses: Set(Corp.allCases.filter { save.takedown.isDone($0.boss) }),
              threat: save.rapSheet.threat.level)
    }

    /// Grant an earn-only palette (idempotent, no Credits involved).
    /// Returns true only when newly granted — the caller celebrates on true.
    @discardableResult
    func grantPalette(id: String) -> Bool {
        guard !ownsPalette(id) else { return false }
        save.ownedPaletteIDs.append(id)
        persist()
        return true
    }

    /// Grant an earn-only trail (same contract as `grantPalette`).
    @discardableResult
    func grantTrail(id: String) -> Bool {
        guard !ownsTrail(id) else { return false }
        save.ownedTrailIDs.append(id)
        persist()
        return true
    }

    /// Buy a palette with Credits. Returns true on success.
    @discardableResult
    func buyPalette(id: String, cost: Int) -> Bool {
        guard !ownsPalette(id), save.cyberdeck.credits >= cost else { return false }
        save.cyberdeck.credits -= cost
        save.ownedPaletteIDs.append(id)
        persist()
        return true
    }

    /// Equip an owned palette.
    func equipPalette(_ id: String) {
        guard ownsPalette(id) else { return }
        save.equippedPaletteID = id
        persist()
    }

    var equippedTrailID: String { save.equippedTrailID }
    func ownsTrail(_ id: String) -> Bool { save.ownedTrailIDs.contains(id) }

    @discardableResult
    func buyTrail(id: String, cost: Int) -> Bool {
        guard !ownsTrail(id), save.cyberdeck.credits >= cost else { return false }
        save.cyberdeck.credits -= cost
        save.ownedTrailIDs.append(id)
        persist()
        return true
    }

    func equipTrail(_ id: String) {
        guard ownsTrail(id) else { return }
        save.equippedTrailID = id
        persist()
    }

    // MARK: Cosmetics (node glyph sets) — same contract as palettes/trails.

    var equippedGlyphID: String { save.equippedGlyphID }
    func ownsGlyphs(_ id: String) -> Bool { save.ownedGlyphIDs.contains(id) }

    @discardableResult
    func buyGlyphs(id: String, cost: Int) -> Bool {
        guard !ownsGlyphs(id), save.cyberdeck.credits >= cost else { return false }
        save.cyberdeck.credits -= cost
        save.ownedGlyphIDs.append(id)
        persist()
        return true
    }

    func equipGlyphs(_ id: String) {
        guard ownsGlyphs(id) else { return }
        save.equippedGlyphID = id
        persist()
    }

    // MARK: Cosmetics (cores) — earn-only, same contract as the rest.

    var equippedCoreID: String { save.equippedCoreID }
    func ownsCore(_ id: String) -> Bool { save.ownedCoreIDs.contains(id) }

    @discardableResult
    func grantCore(id: String) -> Bool {
        guard !ownsCore(id) else { return false }
        save.ownedCoreIDs.append(id)
        persist()
        return true
    }

    func equipCore(_ id: String) {
        guard ownsCore(id) else { return }
        save.equippedCoreID = id
        persist()
    }

    @discardableResult
    func grantGlyphs(id: String) -> Bool {
        guard !ownsGlyphs(id) else { return false }
        save.ownedGlyphIDs.append(id)
        persist()
        return true
    }

    // MARK: Cosmetics (app icons) — earn-only; equip state lives in iOS itself.

    func ownsIcon(_ id: String) -> Bool { save.ownedIconIDs.contains(id) }

    /// Grant an earn-only app icon (same contract as `grantPalette`).
    @discardableResult
    func grantIcon(id: String) -> Bool {
        guard !ownsIcon(id) else { return false }
        save.ownedIconIDs.append(id)
        persist()
        return true
    }

    // MARK: Campaign

    var campaign: TakedownSave { save.takedown }
    /// Jobs done. Progress in the tap campaign of before counts if it was further.
    var campaignProgress: Int { max(save.campaignProgress, save.takedown.finished) }

    /// Call when a job starts, so that the next offer of exploits is a new one.
    func startJob() {
        save.takedown.attempts += 1
        persist()
    }

    /// Banks a finished job, won or lost, and pays for what got done.
    func recordJob(_ result: JobResult) -> (first: Bool, credits: Int) {
        let job = result.job, before = save.takedown.stars(job)
        let first = save.takedown.bank(job, stars: result.stars, fullAlert: result.fullAlert)
        let base = job.credits(progress: result.progress, newStars: max(0, result.stars - before))
        let earned = Int((base * (1 + config.salvageBonusPerLevel * Double(save.cyberdeck.salvageLevel))).rounded())
        save.cyberdeck.credits += earned
        persist()
        return (first, earned)
    }

    func keepLoot(_ exploit: BreachExploit, in corp: Corp) {
        save.takedown.keep(exploit, in: corp)
        persist()
    }

    /// nil leaves every stolen weapon at home.
    func carry(_ weapon: StolenWeapon?) {
        save.takedown.weapon = weapon
        persist()
    }

    /// Credits a final score awards, after the Salvage-Protocol bonus.
    private func salvaged(forScore score: Int) -> Int {
        let base = config.credits(forScore: score)
        let bonus = config.salvageBonusPerLevel * Double(save.cyberdeck.salvageLevel)
        return Int((Double(base) * (1 + bonus)).rounded())
    }

    /// Credits a given final score will award (for previewing on the HUD).
    func creditsForScore(_ score: Int) -> Int { salvaged(forScore: score) }

    func isHighScore(_ score: Int) -> Bool { save.isHighScore(score) }

    /// Record a finished session: pay credits once and update the leaderboard.
    /// Returns the credits awarded (for the game-over screen).
    @discardableResult
    func recordSession(score: Int, on date: Date) -> Int {
        let earned = salvaged(forScore: score)
        save.cyberdeck.credits += earned
        save.insertScore(score, on: date)
        persist()
        return earned
    }

    // MARK: BREACH

    var breachBestScore: Int { save.breachBestScore }
    var breachBestLayer: Int { save.breachBestLayer }
    var breachSeenKinds: Set<BreachKind> { Set(save.breachSeenKinds.compactMap(BreachKind.init)) }

    func teach(_ lesson: String) {
        guard save.takedown.taught.insert(lesson).inserted else { return }
        persist()
    }

    func meetBreachKind(_ kind: BreachKind) {
        guard !save.breachSeenKinds.contains(kind.rawValue) else { return }
        save.breachSeenKinds.append(kind.rawValue)
        persist()
    }

    /// Record a finished BREACH run. Its scores run far higher than Endless, so they pay
    /// on their own curve and stay off the Endless leaderboard. Modifiers raise the Credits,
    /// never the score. Returns Credits earned.
    @discardableResult
    func recordBreach(score: Int, layer: Int, creditMultiplier: Double = 1) -> Int {
        let earned = payBreach(score, multiplier: creditMultiplier)
        save.breachBestScore = max(save.breachBestScore, score)
        save.breachBestLayer = max(save.breachBestLayer, layer)
        persist()
        return earned
    }

    var protocolBestScore: Int { save.protocolBestScore }
    var protocolBestLayer: Int { save.protocolBestLayer }
    /// Jobs beaten in the campaign, which PROTOCOL adds to its pool.
    var clearedJobs: Set<Int> { Set(TakedownJob.all.filter(save.takedown.isDone).map(\.id)) }

    /// Record a finished PROTOCOL run. It scores in the range of BREACH and pays on the same curve,
    /// but it is its own game with its own best. Returns Credits earned.
    func recordProtocol(score: Int, layer: Int) -> Int {
        let earned = payBreach(score)
        save.protocolBestScore = max(save.protocolBestScore, score)
        save.protocolBestLayer = max(save.protocolBestLayer, layer)
        persist()
        return earned
    }

    /// Credits for a BREACH score, Salvage included.
    private func payBreach(_ score: Int, multiplier: Double = 1) -> Int {
        let bonus = GameConfig().salvageBonusPerLevel * Double(save.cyberdeck.salvageLevel)
        let earned = Int((BreachConfig().credits(forScore: score) * (1 + bonus) * multiplier).rounded())
        save.cyberdeck.credits += earned
        return earned
    }

    // MARK: Rap sheet

    var rapSheet: RapSheet { save.rapSheet }

    /// The one way to change the sheet. Reads the rest of the save first, then files what is due.
    func updateSheet(on date: Date = Date(), _ change: (inout RapSheet) -> Void = { _ in }) -> [Charge] {
        var sheet = save.rapSheet
        change(&sheet)
        sheet.read(save)
        let filed = sheet.settle(on: date)
        guard sheet != save.rapSheet else { return [] }
        save.rapSheet = sheet
        persist()
        return filed
    }

    // MARK: Daily hack

    /// Today's best on the daily hack (0 if the stored best is from another day).
    func dailyBest(forDay day: String) -> Int {
        save.dailyBestDay == day ? save.dailyBestScore : 0
    }

    /// The current Daily-Hack streak (consecutive days played), valid only relative to
    /// `today`/`yesterday`: today keeps it, yesterday means it's still alive, an older day
    /// means it has lapsed (shown as broken). The menu uses this for the streak chip.
    func dailyStreak(today: String, yesterday: String) -> Int {
        (save.dailyStreakDay == today || save.dailyStreakDay == yesterday) ? save.dailyStreak : 0
    }

    /// Record a finished daily run: pays Credits like any BREACH run, updates the day's best,
    /// and advances the streak (once per day; +1 if yesterday was played, back to 1 after a
    /// gap). It stays off the BREACH best: the daily has its own deck and rules.
    func recordDaily(score: Int, on day: DailyHack) -> (credits: Int, isBest: Bool, streak: Int) {
        let earned = payBreach(score)
        let isBest = score > dailyBest(forDay: day.key)
        if isBest { save.dailyBestDay = day.key; save.dailyBestScore = score }
        if save.dailyStreakDay != day.key {
            save.dailyStreak = (save.dailyStreakDay == day.yesterday) ? save.dailyStreak + 1 : 1
            save.dailyStreakDay = day.key
        }
        save.rapSheet.rules.insert(day.twist.rawValue)
        persist()
        return (earned, isBest, save.dailyStreak)
    }

    /// Public link for shares. Points at the marketing page (stable, redirects to the App
    /// Store); swap to the direct App Store URL once the numeric app ID is known.
    static let shareURL = "https://jimmyrentmeester.github.io/gridbreaker/"

    /// Attempt to buy one level of an upgrade. Returns true on success.
    @discardableResult
    func purchase(_ upgrade: CyberdeckUpgrade) -> Bool {
        let level = upgrade.currentLevel(in: save.cyberdeck)
        guard level < upgrade.maxLevel else { return false }
        let cost = upgrade.cost(atLevel: level)
        guard save.cyberdeck.credits >= cost else { return false }

        save.cyberdeck.credits -= cost
        switch upgrade {
        case .ram:            save.cyberdeck.ramLevel += 1
        case .decodeSpeed:    save.cyberdeck.decodeSpeedLevel += 1
        case .shield:         save.cyberdeck.shieldLevel += 1
        case .feverCapacitor: save.cyberdeck.feverLevel += 1
        case .salvage:        save.cyberdeck.salvageLevel += 1
        }
        // The first finished track is used right away; after that the choice is the player's.
        if save.cyberdeck.start == nil, upgrade.isMaxed(in: save.cyberdeck),
           CyberdeckUpgrade.allCases.filter({ $0.isMaxed(in: save.cyberdeck) }).count == 1 {
            save.cyberdeck.start = upgrade
        }
        persist()
        return true
    }

    /// Choose which finished upgrade gives its exploit at the start of a BREACH run; nil for none.
    func startRuns(with upgrade: CyberdeckUpgrade?) {
        guard upgrade?.isMaxed(in: save.cyberdeck) != false else { return }
        save.cyberdeck.start = upgrade
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(save) {
            defaults.set(data, forKey: key)
        }
    }
}

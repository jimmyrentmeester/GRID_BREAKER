package nl.gridbreaker.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import nl.gridbreaker.core.*
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/// Owns the persisted meta-state (Cyberdeck + high scores) and the only paths
/// that mutate it. The authority for meta-progression (ground-truth Part 1.1):
/// the game session reads the deck, and reports its score here exactly once.
///
/// The save is one JSON text. Reading it is tolerant: what is missing or damaged falls back
/// to a fresh value, and a text that cannot be read at all is kept under another name.
class GameStore(private val disk: Disk) {
    interface Disk {
        fun read(key: String): String?
        fun write(key: String, text: String)
    }

    private val config = GameConfig.standard
    private var data: SaveData
    /// Goes up with every change, so that a screen showing the save follows it.
    private var version by mutableIntStateOf(0)
    private val save: SaveData get() { version; return data }

    init {
        val text = disk.read(KEY)
        val read = text?.let(::readSave)
        data = read ?: SaveData.empty
        if (text != null && read == null) { disk.write("$KEY.damaged", text) }
    }

    // Copies, so that a screen sees a new value after every change.
    val cyberdeck: Cyberdeck get() = save.cyberdeck.copy()
    val highScores: List<HighScoreEntry> get() = save.highScores
    val soundEnabled: Boolean get() = save.soundEnabled

    fun setSoundEnabled(on: Boolean) {
        save.soundEnabled = on
        persist()
    }

    val hapticsEnabled: Boolean get() = save.hapticsEnabled
    fun setHapticsEnabled(on: Boolean) {
        save.hapticsEnabled = on
        persist()
    }

    // MARK: Endless run modifiers (harder run → more Credits)

    val enabledModifiers: List<RunModifier> get() = RunModifier.from(save.enabledModifierIDs)
    /// Credit multiplier from the currently-enabled modifiers (1.0 = none).
    val runCreditMultiplier: Double get() = RunModifier.creditMultiplier(enabledModifiers)
    fun isModifierOn(id: String): Boolean = save.enabledModifierIDs.contains(id)
    fun toggleModifier(id: String) {
        if (!save.enabledModifierIDs.remove(id)) { save.enabledModifierIDs.add(id) }
        persist()
    }

    val musicVolume: Double get() = save.musicVolume
    fun setMusicVolume(v: Double) {
        save.musicVolume = min(1.0, max(0.0, v))
        persist()
    }

    val sfxVolume: Double get() = save.sfxVolume
    fun setSfxVolume(v: Double) {
        save.sfxVolume = min(1.0, max(0.0, v))
        persist()
    }

    val shuffleTracks: Boolean get() = save.shuffleTracks
    fun setShuffleTracks(on: Boolean) {
        save.shuffleTracks = on
        persist()
    }

    fun playlist(seed: ULong, turn: Int): MusicPlaylist {
        return MusicPlaylist(off = save.tracksOff, shuffled = save.shuffleTracks, seed = seed, turn = turn)
    }
    fun isTrackOn(track: MusicSector): Boolean = playlist(0uL, 0).tracks.contains(track)
    /// Returns false when nothing changed: the last track stays on.
    fun setTrack(track: MusicSector, on: Boolean): Boolean {
        val tracks = playlist(0uL, 0).tracks.toMutableSet()
        if (on) { tracks.add(track) } else { tracks.remove(track) }
        if (tracks.isEmpty()) return false
        save.tracksOff = MusicSector.entries.filter { !tracks.contains(it) }.mapTo(mutableListOf()) { it.name }
        persist()
        return true
    }

    val tutorialSeen: Boolean get() = save.tutorialSeen
    /// Whether the one-time starter Credits have been granted — also the reliable
    /// "this is a brand-new player" flag the launch flow keys off.
    val starterCreditsGranted: Boolean get() = save.starterCreditsGranted
    fun markTutorialSeen() {
        if (save.tutorialSeen) return
        save.tutorialSeen = true
        persist()
    }

    // MARK: Onboarding meta-loop (Phase B)

    /// Grant the starter CR once (idempotent). Returns the amount granted (0 if already
    /// granted), so the caller can drive a count-up to the right number.

    fun grantStarterCredits(): Int {
        if (save.starterCreditsGranted) return 0
        save.starterCreditsGranted = true
        save.cyberdeck.credits += starterCredits
        persist()
        return starterCredits
    }

    /// Wipe gameplay progress (Credits, upgrades, scores, cosmetics, campaign) to a
    /// fresh start. Keeps the player's *preferences* (sound/haptics) and that they've
    /// already seen the tutorial — those aren't "progress".
    fun resetProgress() {
        val fresh = SaveData.empty
        fresh.soundEnabled = save.soundEnabled
        fresh.hapticsEnabled = save.hapticsEnabled
        fresh.musicVolume = save.musicVolume
        fresh.sfxVolume = save.sfxVolume
        fresh.tracksOff = save.tracksOff
        fresh.shuffleTracks = save.shuffleTracks
        fresh.tutorialSeen = save.tutorialSeen
        // Onboarding state isn't "gameplay progress" — keep it so we don't re-grant CR.
        fresh.starterCreditsGranted = save.starterCreditsGranted
        data = fresh
        persist()
    }

    // MARK: Cosmetics (palettes) — color-agnostic; the UI owns the catalog.

    val equippedPaletteID: String get() = save.equippedPaletteID
    fun ownsPalette(id: String): Boolean = save.ownedPaletteIDs.contains(id)

    /// What earned cosmetics look at.
    val feats: Feats get() = Feats(stars = totalStars, dailyStreak = lastDailyStreak, breachLayer = save.breachBestLayer,
        bosses = Corp.entries.filter { save.takedown.isDone(it.boss) }.toSet(), threat = save.rapSheet.threat.level)

    // MARK: Prestige cosmetics (earn-only — Cosmetics 2.0)

    /// Campaign stars (0…48). Stars from the tap campaign of before count if they were more.
    val totalStars: Int get() = max(save.campaignStars.sum(), save.takedown.totalStars)
    /// The last *counted* Daily-Hack streak, regardless of whether it has lapsed
    /// since — prestige grants are permanent, so "reached 7 at some point" counts.
    val lastDailyStreak: Int get() = save.dailyStreak

    /// Grant an earn-only palette (idempotent, no Credits involved).
    /// Returns true only when newly granted — the caller celebrates on true.

    fun grantPalette(id: String): Boolean {
        if (ownsPalette(id)) return false
        save.ownedPaletteIDs.add(id)
        persist()
        return true
    }

    /// Grant an earn-only trail (same contract as `grantPalette`).

    fun grantTrail(id: String): Boolean {
        if (ownsTrail(id)) return false
        save.ownedTrailIDs.add(id)
        persist()
        return true
    }

    /// Buy a palette with Credits. Returns true on success.

    fun buyPalette(id: String, cost: Int): Boolean {
        if (!(!ownsPalette(id) && save.cyberdeck.credits >= cost)) return false
        save.cyberdeck.credits -= cost
        save.ownedPaletteIDs.add(id)
        persist()
        return true
    }

    /// Equip an owned palette.
    fun equipPalette(id: String) {
        if (!ownsPalette(id)) return
        save.equippedPaletteID = id
        persist()
    }

    val equippedTrailID: String get() = save.equippedTrailID
    fun ownsTrail(id: String): Boolean = save.ownedTrailIDs.contains(id)

    fun buyTrail(id: String, cost: Int): Boolean {
        if (!(!ownsTrail(id) && save.cyberdeck.credits >= cost)) return false
        save.cyberdeck.credits -= cost
        save.ownedTrailIDs.add(id)
        persist()
        return true
    }

    fun equipTrail(id: String) {
        if (!ownsTrail(id)) return
        save.equippedTrailID = id
        persist()
    }

    // MARK: Cosmetics (node glyph sets) — same contract as palettes/trails.

    val equippedGlyphID: String get() = save.equippedGlyphID
    fun ownsGlyphs(id: String): Boolean = save.ownedGlyphIDs.contains(id)

    fun buyGlyphs(id: String, cost: Int): Boolean {
        if (!(!ownsGlyphs(id) && save.cyberdeck.credits >= cost)) return false
        save.cyberdeck.credits -= cost
        save.ownedGlyphIDs.add(id)
        persist()
        return true
    }

    fun equipGlyphs(id: String) {
        if (!ownsGlyphs(id)) return
        save.equippedGlyphID = id
        persist()
    }

    // MARK: Campaign

    val campaign: TakedownSave get() = save.takedown.copy()
    /// Jobs done. Progress in the tap campaign of before counts if it was further.
    val campaignProgress: Int get() = max(save.campaignProgress, save.takedown.finished)

    /// Call when a job starts, so that the next offer of exploits is a new one.
    fun startJob() {
        save.takedown.attempts += 1
        persist()
    }

    /// Banks a finished job, won or lost, and pays for what got done.
    fun recordJob(result: JobResult): Paid {
        val job = result.job; val before = save.takedown.stars(job)
        val first = save.takedown.bank(job, result.stars, result.fullAlert)
        val base = job.credits(result.progress, max(0, result.stars - before))
        val earned = (base * (1 + config.salvageBonusPerLevel * save.cyberdeck.salvageLevel)).rounded().toInt()
        save.cyberdeck.credits += earned
        persist()
        return Paid(first, earned)
    }

    data class Paid(val first: Boolean, val credits: Int)

    fun keepLoot(exploit: BreachExploit, corp: Corp) {
        save.takedown.keep(exploit, corp)
        persist()
    }

    /// nil leaves every stolen weapon at home.
    fun carry(weapon: StolenWeapon?) {
        save.takedown.weapon = weapon
        persist()
    }

    /// Credits a score awards, after the Salvage-Protocol bonus.
    private fun salvaged(score: Int): Int {
        val base = config.credits(score)
        val bonus = config.salvageBonusPerLevel * save.cyberdeck.salvageLevel
        return (base * (1 + bonus)).rounded().toInt()
    }

    /// Credits a given score will award (for previewing on the HUD).
    fun creditsForScore(score: Int): Int = salvaged(score)

    fun isHighScore(score: Int): Boolean = save.isHighScore(score)

    /// Record a finished session: pay credits once and update the leaderboard.
    /// `creditMultiplier` (>1 with endless run modifiers) boosts the Credits only — the
    /// raw `score` still goes to the leaderboard so the global board stays fair.
    /// Returns the credits awarded (for the game-over screen).

    fun recordSession(score: Int, date: Long, creditMultiplier: Double = 1.0): Int {
        val earned = (salvaged(score) * creditMultiplier).rounded().toInt()
        save.cyberdeck.credits += earned
        save.insertScore(score, date)
        persist()
        return earned
    }

    /// Record a finished PROTOCOL run: pays Credits (shared economy) but does NOT touch
    /// the Endless high-score list / leaderboard — PROTOCOL's score isn't comparable to
    /// Endless, so it must not pollute that board.

    fun recordProtocolRun(score: Int): Int {
        val earned = salvaged(score)
        save.cyberdeck.credits += earned
        persist()
        return earned
    }

    // MARK: BREACH

    val breachBestScore: Int get() = save.breachBestScore
    val breachBestLayer: Int get() = save.breachBestLayer
    val breachSeenKinds: Set<BreachKind> get() = save.breachSeenKinds.mapNotNull(BreachKind.entries::getOrNull).toSet()

    fun teach(lesson: String) {
        if (!save.takedown.taught.add(lesson)) return
        persist()
    }

    fun meetBreachKind(kind: BreachKind) {
        if (save.breachSeenKinds.contains(kind.ordinal)) return
        save.breachSeenKinds.add(kind.ordinal)
        persist()
    }

    /// Record a finished BREACH run. Its scores run far higher than Endless, so they pay
    /// on their own curve and stay off the Endless leaderboard. Returns Credits earned.

    fun recordBreach(score: Int, layer: Int): Int {
        val bonus = GameConfig().salvageBonusPerLevel * save.cyberdeck.salvageLevel
        val earned = (BreachConfig().credits(score) * (1 + bonus)).rounded().toInt()
        save.cyberdeck.credits += earned
        save.breachBestScore = max(save.breachBestScore, score)
        save.breachBestLayer = max(save.breachBestLayer, layer)
        persist()
        return earned
    }

    // MARK: Daily challenge

    /// Today's best on the daily challenge (0 if the stored best is from another day).
    fun dailyBest(day: String): Int {
        return if (save.dailyBestDay == day) save.dailyBestScore else 0
    }

    /// The current Daily-Hack streak (consecutive days played), valid only relative to
    /// `today`/`yesterday`: today keeps it, yesterday means it's still alive, an older day
    /// means it has lapsed (shown as broken). The menu uses this for the streak chip.
    fun dailyStreak(today: String, yesterday: String): Int {
        return if ((save.dailyStreakDay == today || save.dailyStreakDay == yesterday)) save.dailyStreak else 0
    }

    /// Record a finished daily run: pays Credits, updates the day's best, and advances the
    /// consecutive-day streak (once per day; +1 if yesterday was played, reset to 1 after a
    /// gap). `isHighScore` means "new daily best". Returns the streak in the outcome.

    fun recordDaily(score: Int, day: String, yesterday: String): SessionOutcome {
        val earned = salvaged(score)
        save.cyberdeck.credits += earned
        val prev = dailyBest(day)
        val isBest = score > prev
        if (isBest) { save.dailyBestDay = day; save.dailyBestScore = score }
        // Streak: count once per day; consecutive if the last counted day was yesterday.
        if (save.dailyStreakDay != day) {
            save.dailyStreak = if ((save.dailyStreakDay == yesterday)) save.dailyStreak + 1 else 1
            save.dailyStreakDay = day
        }
        persist()
        return SessionOutcome(creditsEarned = earned, isHighScore = isBest, dailyStreak = save.dailyStreak)
    }

    /// Attempt to buy one level of an upgrade. Returns true on success.

    fun purchase(upgrade: CyberdeckUpgrade): Boolean {
        val level = upgrade.currentLevel(save.cyberdeck)
        if (level >= upgrade.maxLevel) return false
        val cost = upgrade.cost(level)
        if (save.cyberdeck.credits < cost) return false

        save.cyberdeck.credits -= cost
        when (upgrade) {
            CyberdeckUpgrade.ram -> save.cyberdeck.ramLevel += 1
            CyberdeckUpgrade.decodeSpeed -> save.cyberdeck.decodeSpeedLevel += 1
            CyberdeckUpgrade.shield -> save.cyberdeck.shieldLevel += 1
            CyberdeckUpgrade.feverCapacitor -> save.cyberdeck.feverLevel += 1
            CyberdeckUpgrade.salvage -> save.cyberdeck.salvageLevel += 1
        }
        persist()
        return true
    }

    private fun persist() {
        version += 1
        disk.write(KEY, data.toJson())
    }

    companion object {
        private const val KEY = "gridbreaker.save.v1"
        /// Given once, so the shops are not abstract: enough for a first upgrade or a cheap look.
        const val starterCredits = 150
        const val shareURL = "https://jimmyrentmeester.github.io/gridbreaker/"

        /// The text to share after a daily run.
        fun dailyShareText(day: String, score: Int, bestStreak: Int, fevers: Int, dayStreak: Int): String =
            listOfNotNull("GRID_BREAKER ▦ Daily Hack · $day", "◆ SCORE ${score.grouped}   🔥 ×$bestStreak   ⚡ $fevers",
                if (dayStreak > 1) "📆 $dayStreak-day streak" else null, shareURL).joinToString("\n")
    }
}

/// 12345 as "12,345": the game speaks English everywhere.
val Int.grouped: String get() = "%,d".format(java.util.Locale.US, this)

/// What a finished run in the tap modes yielded.
data class SessionOutcome(
    val creditsEarned: Int,
    val isHighScore: Boolean,
    /// Daily hack only: days in a row, and the text to share.
    val dailyStreak: Int? = null,
    val shareText: String? = null,
)

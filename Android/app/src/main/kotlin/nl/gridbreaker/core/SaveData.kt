package nl.gridbreaker.core

/// One persisted high-score entry.
data class HighScoreEntry(
    var score: Int,
    /// Milliseconds since 1970.
    var date: Long,
)

/// The whole persisted save: meta-progression + leaderboard.
///
/// Versioned + tolerant: every field has a default so older saves decode without
/// crashing when new fields are added (ground-truth Part 3.3). Bump `version`
/// when a migration is needed.
data class SaveData(
    var version: Int = 1,
    var cyberdeck: Cyberdeck = Cyberdeck(),
    var highScores: MutableList<HighScoreEntry> = mutableListOf(),
    var soundEnabled: Boolean = true,
    var hapticsEnabled: Boolean = true,
    var musicVolume: Double = 0.85,
    var sfxVolume: Double = 0.7,
    /// Soundtrack: the tracks (`MusicSector` raw values) that are switched off, and whether
    /// the rest plays in random order.
    var tracksOff: MutableList<String> = mutableListOf(),
    var shuffleTracks: Boolean = false,
    /// Best score on the daily challenge, and the day key ("yyyy-MM-dd") it belongs
    /// to — a new day resets the comparison.
    var dailyBestScore: Int = 0,
    var dailyBestDay: String = "",
    /// Consecutive-day streak on the Daily Hack, and the day key it was last counted on
    /// — the retention ritual (a reason to open the app every day).
    var dailyStreak: Int = 0,
    var dailyStreakDay: String = "",
    /// The campaign: TAKEDOWN.
    var takedown: TakedownSave = TakedownSave(),
    /// The tap campaign that came before it: cores cleared, best scores and stars. Kept,
    /// because what was earned with it still counts toward the prestige cosmetics.
    var campaignProgress: Int = 0,
    var campaignBests: MutableList<Int> = mutableListOf(),
    var campaignStars: MutableList<Int> = mutableListOf(),
    /// Whether the how-to-play explainer has been shown once.
    var tutorialSeen: Boolean = false,
    /// Whether the one-time starter-CR "payday" has been granted (during onboarding).
    var starterCreditsGranted: Boolean = false,
    /// Cosmetic palette IDs the player owns (Classic is always owned).
    var ownedPaletteIDs: MutableList<String> = mutableListOf("classic"),
    /// Currently equipped palette ID.
    var equippedPaletteID: String = "classic",
    /// Tap-trail skin IDs owned ("none" + "comet" are free/default).
    var ownedTrailIDs: MutableList<String> = mutableListOf("none", "comet"),
    /// Currently equipped tap-trail skin ID.
    var equippedTrailID: String = "comet",
    /// Node glyph-set IDs owned ("classic" is always owned).
    var ownedGlyphIDs: MutableList<String> = mutableListOf("classic"),
    /// Currently equipped node glyph set.
    var equippedGlyphID: String = "classic",
    /// Core IDs owned ("data" is always owned; the rest is earned) and the one that is equipped.
    var ownedCoreIDs: MutableList<String> = mutableListOf("data"),
    var equippedCoreID: String = "data",
    /// App-icon style IDs owned ("classic" is always owned). Which icon is *equipped*
    /// lives in iOS itself (`UIApplication.alternateIconName`), not here.
    var ownedIconIDs: MutableList<String> = mutableListOf("classic"),
    /// BREACH run-modifier IDs currently enabled (harder run → more Credits). Persisted
    /// so the choice carries between runs.
    var enabledModifierIDs: MutableList<String> = mutableListOf(),
    /// Best BREACH run: its score, and the deepest layer ever reached.
    var breachBestScore: Int = 0,
    var breachBestLayer: Int = 0,
    /// Best PROTOCOL run since it is a run of TAKEDOWN jobs.
    var protocolBestScore: Int = 0,
    var protocolBestLayer: Int = 0,
    /// Raw values of the `BreachKind`s that have been introduced, so each is explained once.
    var breachSeenKinds: MutableList<Int> = mutableListOf(),
    /// The version whose changes this player has been told about (`Arrival.greeting`).
    var greeted: Int = 0,
    /// The achievements: what was filed, and the counts behind them.
    var rapSheet: RapSheet = RapSheet(),
) {

    /// Insert a score, keep the top `limit` sorted descending.
    fun insertScore(score: Int, date: Long, limit: Int = 5) {
        if (score <= 0) return
        highScores.add(HighScoreEntry(score = score, date = date))
        highScores.sortByDescending { it.score }
        while (highScores.size > limit) { highScores.removeAt(highScores.size - 1) }
    }

    /// True if `score` would land on the (descending, capped) leaderboard.
    fun isHighScore(score: Int, limit: Int = 5): Boolean {
        if (score <= 0) return false
        return highScores.size < limit || score > (highScores.minOfOrNull { it.score } ?: 0)
    }

    companion object {
        val empty: SaveData get() = SaveData()
    }
}

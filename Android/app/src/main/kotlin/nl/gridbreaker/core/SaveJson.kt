package nl.gridbreaker.core

import org.json.JSONArray
import org.json.JSONObject

// The save as JSON. Reading is tolerant: a field that is missing or unreadable falls back to
// its default, so one bad value costs that value and never the rest of the save.

fun SaveData.toJson(): String = JSONObject()
    .put("version", version)
    .put("cyberdeck", JSONObject()
        .put("ramLevel", cyberdeck.ramLevel)
        .put("decodeSpeedLevel", cyberdeck.decodeSpeedLevel)
        .put("shieldLevel", cyberdeck.shieldLevel)
        .put("feverLevel", cyberdeck.feverLevel)
        .put("salvageLevel", cyberdeck.salvageLevel)
        .put("credits", cyberdeck.credits)
        .put("start", cyberdeck.start?.name))
    .put("highScores", JSONArray(highScores.map { JSONObject().put("score", it.score).put("date", it.date) }))
    .put("soundEnabled", soundEnabled)
    .put("hapticsEnabled", hapticsEnabled)
    .put("musicVolume", musicVolume)
    .put("sfxVolume", sfxVolume)
    .put("tracksOff", JSONArray(tracksOff))
    .put("shuffleTracks", shuffleTracks)
    .put("dailyBestScore", dailyBestScore)
    .put("dailyBestDay", dailyBestDay)
    .put("dailyStreak", dailyStreak)
    .put("dailyStreakDay", dailyStreakDay)
    .put("takedown", takedown.toJson())
    .put("tutorialSeen", tutorialSeen)
    .put("starterCreditsGranted", starterCreditsGranted)
    .put("ownedPaletteIDs", JSONArray(ownedPaletteIDs))
    .put("equippedPaletteID", equippedPaletteID)
    .put("ownedTrailIDs", JSONArray(ownedTrailIDs))
    .put("equippedTrailID", equippedTrailID)
    .put("ownedGlyphIDs", JSONArray(ownedGlyphIDs))
    .put("equippedGlyphID", equippedGlyphID)
    .put("ownedCoreIDs", JSONArray(ownedCoreIDs))
    .put("equippedCoreID", equippedCoreID)
    .put("enabledModifierIDs", JSONArray(enabledModifierIDs))
    .put("breachBestScore", breachBestScore)
    .put("breachBestLayer", breachBestLayer)
    .put("protocolBestScore", protocolBestScore)
    .put("protocolBestLayer", protocolBestLayer)
    .put("breachSeenKinds", JSONArray(breachSeenKinds))
    .put("greeted", greeted)
    .put("rapSheet", rapSheet.toJson())
    .toString()

private fun RapSheet.toJson(): JSONObject = JSONObject()
    .put("tally", JSONObject(tally.toMap()))
    .put("filed", JSONObject(filed.toMap()))
    .put("unread", JSONArray(unread))
    .put("rules", JSONArray(rules))

private fun TakedownSave.toJson(): JSONObject = JSONObject()
    .put("stars", JSONArray(stars))
    .put("fullAlert", JSONArray(fullAlert))
    .put("loot", JSONObject(loot.mapValues { JSONObject(it.value.toMap()) }))
    .put("weapon", weapon?.name)
    .put("taught", JSONArray(taught))
    .put("attempts", attempts)

/// Null when the text is not even JSON.
fun readSave(text: String): SaveData? {
    val json = try { JSONObject(text) } catch (_: Exception) { return null }
    return SaveData().apply {
        version = json.optInt("version", version)
        json.optJSONObject("cyberdeck")?.let {
            cyberdeck.ramLevel = it.optInt("ramLevel")
            cyberdeck.decodeSpeedLevel = it.optInt("decodeSpeedLevel")
            cyberdeck.shieldLevel = it.optInt("shieldLevel")
            cyberdeck.feverLevel = it.optInt("feverLevel")
            cyberdeck.salvageLevel = it.optInt("salvageLevel")
            cyberdeck.credits = it.optInt("credits")
            cyberdeck.start = CyberdeckUpgrade.entries.firstOrNull { up -> up.name == it.optString("start") }
        }
        highScores = json.items("highScores") { list, i ->
            list.getJSONObject(i).let { HighScoreEntry(it.getInt("score"), it.optLong("date")) }
        } ?: highScores
        soundEnabled = json.optBoolean("soundEnabled", soundEnabled)
        hapticsEnabled = json.optBoolean("hapticsEnabled", hapticsEnabled)
        musicVolume = json.optDouble("musicVolume", musicVolume)
        sfxVolume = json.optDouble("sfxVolume", sfxVolume)
        tracksOff = json.strings("tracksOff") ?: tracksOff
        shuffleTracks = json.optBoolean("shuffleTracks", shuffleTracks)
        dailyBestScore = json.optInt("dailyBestScore")
        dailyBestDay = json.optString("dailyBestDay")
        dailyStreak = json.optInt("dailyStreak")
        dailyStreakDay = json.optString("dailyStreakDay")
        json.optJSONObject("takedown")?.let { takedown = readTakedown(it) }
        tutorialSeen = json.optBoolean("tutorialSeen", tutorialSeen)
        starterCreditsGranted = json.optBoolean("starterCreditsGranted", starterCreditsGranted)
        ownedPaletteIDs = json.owned("ownedPaletteIDs", ownedPaletteIDs)
        equippedPaletteID = json.optString("equippedPaletteID", equippedPaletteID)
        ownedTrailIDs = json.owned("ownedTrailIDs", ownedTrailIDs)
        equippedTrailID = json.optString("equippedTrailID", equippedTrailID)
        ownedGlyphIDs = json.owned("ownedGlyphIDs", ownedGlyphIDs)
        equippedGlyphID = json.optString("equippedGlyphID", equippedGlyphID)
        ownedCoreIDs = json.owned("ownedCoreIDs", ownedCoreIDs)
        equippedCoreID = json.optString("equippedCoreID", equippedCoreID)
        enabledModifierIDs = json.strings("enabledModifierIDs") ?: enabledModifierIDs
        breachBestScore = json.optInt("breachBestScore")
        breachBestLayer = json.optInt("breachBestLayer")
        breachSeenKinds = json.items("breachSeenKinds", JSONArray::getInt) ?: breachSeenKinds
        protocolBestScore = json.optInt("protocolBestScore")
        protocolBestLayer = json.optInt("protocolBestLayer")
        greeted = json.optInt("greeted")
        json.optJSONObject("rapSheet")?.let { rapSheet = readRapSheet(it) }
    }
}

private fun readTakedown(json: JSONObject) = TakedownSave().apply {
    json.items("stars", JSONArray::getInt)?.let { stars = it }
    while (stars.size < TakedownJob.all.size) stars.add(0)
    fullAlert = json.items("fullAlert", JSONArray::getInt)?.toMutableSet() ?: fullAlert
    json.optJSONObject("loot")?.let { corps ->
        for (corp in corps.keys()) {
            val kept = corps.optJSONObject(corp) ?: continue
            loot[corp] = kept.keys().asSequence().associateWithTo(mutableMapOf()) { kept.optInt(it) }
        }
    }
    weapon = StolenWeapon.entries.firstOrNull { it.name == json.optString("weapon") }
    taught = json.strings("taught")?.toMutableSet() ?: taught
    attempts = json.optInt("attempts")
}

private fun readRapSheet(json: JSONObject) = RapSheet().apply {
    json.optJSONObject("tally")?.let { all -> for (key in all.keys()) { tally[key] = all.optInt(key) } }
    json.optJSONObject("filed")?.let { all -> for (id in all.keys()) { filed[id] = all.optLong(id) } }
    unread = json.strings("unread")?.toMutableSet() ?: unread
    rules = json.items("rules", JSONArray::getInt)?.toMutableSet() ?: rules
}

/// The readable elements of a list, or null when it is not there.
private fun <T> JSONObject.items(key: String, read: (JSONArray, Int) -> T): MutableList<T>? {
    val list = optJSONArray(key) ?: return null
    return (0..<list.length()).mapNotNullTo(mutableListOf()) {
        try { read(list, it) } catch (_: Exception) { null }
    }
}

private fun JSONObject.strings(key: String) = items(key, JSONArray::getString)

/// What everyone owns from the start stays owned, whatever the save says.
private fun JSONObject.owned(key: String, free: List<String>): MutableList<String> =
    (free + (strings(key) ?: listOf())).distinct().toMutableList()

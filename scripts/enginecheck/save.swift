import Foundation

// One bad value in the save may cost that value, never the player's progress.

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if !ok { failures += 1; print("  FAIL \(message)") }
}
func load(_ json: String) -> SaveData? { try? JSONDecoder().decode(SaveData.self, from: Data(json.utf8)) }

let damaged = load("""
{"cyberdeck": {"credits": 4321, "ramLevel": "three", "shieldLevel": 2}, "campaignProgress": 9,
 "musicVolume": "loud", "tracksOff": "all", "shuffleTracks": 3, "ownedPaletteIDs": ["sunset", 7], "equippedTrailID": null,
 "highScores": [{"score": 900, "date": 0}, {"date": 0}, {"score": 500, "id": "not a uuid"}]}
""")
check(damaged?.cyberdeck.credits == 4321 && damaged?.cyberdeck.shieldLevel == 2, "the deck survives a bad level")
check(damaged?.cyberdeck.ramLevel == 0, "the bad level itself falls back")
check(damaged?.campaignProgress == 9, "campaign progress survives")
check(damaged?.musicVolume == SaveData.empty.musicVolume, "a bad volume falls back")
check(damaged?.tracksOff == [] && damaged?.shuffleTracks == false, "a bad playlist falls back to every track in order")
check(damaged?.highScores.map(\.score) == [900, 500], "a score without a number is dropped, the rest stay")
check(damaged?.ownedPaletteIDs == ["classic"], "an unreadable list falls back to the default")

check(load("{}")?.equippedTrailID == "comet", "an empty save is a fresh one")
check(load("[1, 2]") == nil, "something that is no save at all is refused")

var full = SaveData.empty
full.cyberdeck.credits = 77
full.insertScore(120, on: Date(timeIntervalSince1970: 5))
full.breachBestScore = 9000
full.breachSeenKinds = [1, 3]
full.tracksOff = ["kernel"]
full.shuffleTracks = true
let back = try JSONDecoder().decode(SaveData.self, from: JSONEncoder().encode(full))
check(back.cyberdeck.credits == 77 && back.highScores == full.highScores && back.breachBestScore == 9000
      && back.breachSeenKinds == [1, 3] && back.tracksOff == ["kernel"] && back.shuffleTracks, "writing and reading gives the same save")

// The Loadout: an old save starts with the plain core and no start exploit, and keeps what it owned.
let before = load(#"{"ownedTrailIDs": ["void"], "equippedTrailID": "void", "ownedGlyphIDs": ["runes"], "cyberdeck": {"ramLevel": 8, "start": "warp"}}"#)
check(before?.ownedCoreIDs == ["data"] && before?.equippedCoreID == "data", "an old save has the data core")
check(before?.equippedTrailID == "void" && before?.ownedGlyphIDs == ["runes", "classic"], "bought looks stay")
check(before?.cyberdeck.ramLevel == 8 && before?.cyberdeck.start == nil, "an unknown start exploit is none")
full.cyberdeck.start = .shield
full.ownedCoreIDs = ["data", "argus"]
full.equippedCoreID = "argus"
let dressed = try JSONDecoder().decode(SaveData.self, from: JSONEncoder().encode(full))
check(dressed.cyberdeck.start == .shield && dressed.equippedCoreID == "argus", "core and start exploit are saved")

// An older save has no TAKEDOWN yet; a damaged one costs only the campaign's bad fields.
check(load(#"{"campaignStars": [3, 2], "campaignProgress": 2}"#)?.takedown == TakedownSave(), "an old save starts the new map fresh")
let job = TakedownJob.all[0]
full.takedown.attempts = 4
_ = full.takedown.bank(job, stars: 2, fullAlert: false)
full.takedown.keep(.amp, in: .halcyon)
let again = try JSONDecoder().decode(SaveData.self, from: JSONEncoder().encode(full))
check(again.takedown == full.takedown && again.takedown.stars(job) == 2, "the campaign is part of the save")
check(load(#"{"takedown": 5, "cyberdeck": {"credits": 9}}"#)?.cyberdeck.credits == 9, "a broken campaign never takes the rest along")

print(failures == 0 ? "PASS save" : "FAILED save (\(failures))")
exit(failures == 0 ? 0 : 1)

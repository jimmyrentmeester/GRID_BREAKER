import Foundation

// Standalone verification of the Prestige unlock rule (Cosmetics 2.0 — the
// earn-only cosmetics tied to campaign stars / completion / the daily streak).
// The rule is pure data in Core/Models/Campaign.swift; the UI sweep and the
// GameStore grants are thin plumbing around it.
//
// Run from the repo root:  scripts/enginecheck/run.sh prestige

var failures = 0
func check(_ cond: Bool, _ msg: String) {
    print((cond ? "✅ " : "❌ FAIL: ") + msg)
    if !cond { failures += 1 }
}

let maxStars = Campaign.count * 3

// MARK: thresholds — each requirement flips exactly at its boundary
check(!Prestige.stars(12).met(Feats(stars: 11, campaignProgress: 0, dailyStreak: 0)), "11★ does not unlock .stars(12)")
check(Prestige.stars(12).met(Feats(stars: 12, campaignProgress: 0, dailyStreak: 0)), "12★ unlocks .stars(12)")
check(!Prestige.stars(24).met(Feats(stars: 23, campaignProgress: 16, dailyStreak: 99)), "23★ does not unlock .stars(24) (other progress is irrelevant)")
check(Prestige.stars(24).met(Feats(stars: 24, campaignProgress: 0, dailyStreak: 0)), "24★ unlocks .stars(24)")

check(!Prestige.campaignComplete.met(Feats(stars: maxStars, campaignProgress: Campaign.count - 1, dailyStreak: 0)),
      "\(Campaign.count - 1)/\(Campaign.count) cores does not unlock .campaignComplete")
check(Prestige.campaignComplete.met(Feats(stars: 0, campaignProgress: Campaign.count, dailyStreak: 0)),
      "\(Campaign.count)/\(Campaign.count) cores unlocks .campaignComplete")

check(!Prestige.allStars.met(Feats(stars: maxStars - 1, campaignProgress: Campaign.count, dailyStreak: 0)),
      "\(maxStars - 1)★ does not unlock .allStars")
check(Prestige.allStars.met(Feats(stars: maxStars, campaignProgress: 0, dailyStreak: 0)),
      "\(maxStars)★ unlocks .allStars")

check(!Prestige.dailyStreak(7).met(Feats(stars: 0, campaignProgress: 0, dailyStreak: 6)), "6-day streak does not unlock .dailyStreak(7)")
check(Prestige.dailyStreak(7).met(Feats(stars: 0, campaignProgress: 0, dailyStreak: 7)), "7-day streak unlocks .dailyStreak(7)")

// MARK: labels — transparent goals + clamped progress chips
check(Prestige.stars(24).goal == "Earn 24★ in Campaign", "goal label for .stars")
check(Prestige.allStars.goal == "Earn all \(maxStars)★", "goal label for .allStars")
check(Prestige.campaignComplete.goal == "Finish all \(Campaign.count) campaign jobs", "goal label for .campaignComplete")
check(Prestige.dailyStreak(7).goal == "7-day Daily streak", "goal label for .dailyStreak")

check(Prestige.stars(24).progressLabel(Feats(stars: 18, campaignProgress: 0, dailyStreak: 0)) == "18/24★", "progress 18/24★")
check(Prestige.stars(24).progressLabel(Feats(stars: 99, campaignProgress: 0, dailyStreak: 0)) == "24/24★", "progress clamps at the goal")
check(Prestige.campaignComplete.progressLabel(Feats(stars: 0, campaignProgress: 5, dailyStreak: 0)) == "5/\(Campaign.count)", "progress 5/\(Campaign.count) cores")
check(Prestige.dailyStreak(7).progressLabel(Feats(stars: 0, campaignProgress: 0, dailyStreak: 3)) == "3/7 days", "progress 3/7 days")

// MARK: BREACH depth and bosses
check(!Prestige.breachLayer(8).met(Feats(stars: 48, breachLayer: 7)), "layer 7 does not unlock .breachLayer(8)")
check(Prestige.breachLayer(8).met(Feats(breachLayer: 8)), "layer 8 unlocks .breachLayer(8)")
check(Prestige.breachLayer(8).progressLabel(Feats(breachLayer: 11)) == "Layer 8/8", "depth clamps at the goal")
check(!Prestige.boss(.helix).met(Feats(bosses: [.halcyon])), "another boss does not count")
check(Prestige.boss(.helix).met(Feats(bosses: [.halcyon, .helix])), "beating HYDRA unlocks .boss(.helix)")
check(Prestige.boss(.halcyon).goal == "Beat ARGUS", "goal label for .boss")

// MARK: start exploits — one per upgrade, only from a finished track, and never in a replay
check(Set(CyberdeckUpgrade.allCases.map(\.startExploit)).count == CyberdeckUpgrade.allCases.count, "every upgrade has its own start exploit")
var deck = Cyberdeck()
deck.start = .ram
deck.ramLevel = CyberdeckUpgrade.ram.maxLevel - 1
check(BreachDeck(deck).start == nil, "an unfinished track gives no start exploit")
deck.ramLevel += 1
check(BreachDeck(deck).start == .buffer, "a finished RAM track starts with Deep buffer")
deck.start = nil
check(BreachDeck(deck).start == nil, "it is the player's choice")
var plain = BreachDeck()
for upgrade in CyberdeckUpgrade.allCases {
    plain.start = upgrade.startExploit
    let engine = BreachEngine(seed: 3, deck: plain), bare = BreachEngine(seed: 3)
    check(engine.level(upgrade.startExploit) == 1 && engine.exploits.count == 1, "\(upgrade.title) installs \(upgrade.startExploit.title)")
    check(engine.ramMax == bare.ramMax + (upgrade == .ram ? 5 : 0) && engine.ram == engine.ramMax, "\(upgrade.title): RAM is full")
    check(engine.layerGhosts == (upgrade == .shield ? 1 : 0), "\(upgrade.title): ghosts of layer 1")
}
check(BreachDeck.starter.start == nil, "the campaign's own deck has none")

// MARK: the board of the Loadout screen plays itself
var room = BreachEngine.fittingRoom(seed: 4)
var hand = LoadoutHand(seed: 4)
var lines = 0, cuts = 0, kinds = Set<Int>()
for _ in 0..<(60 * 90) {
    let events = room.tick(1.0 / 60) + hand.advance(1.0 / 60, &room)
    for event in events {
        if case .cut = event { cuts += 1 }
        if case .detonated = event { lines += 1 }
    }
    room.nodes.forEach { kinds.insert($0.kind.rawValue) }
    if room.phase == .draft { room = .fittingRoom(seed: 5) }
}
check(lines > 20, "the hand draws lines (\(lines) in 90 s)")
check(cuts <= 3, "and hardly ever cuts one (\(cuts))")
check(kinds.isSuperset(of: 0...4), "every kind shows up")
check(room.phase != .over && room.layer == 3, "the room never ends")

// MARK: the star economy — the ladder can actually pay out every threshold
check(maxStars == 48, "16 cores × 3★ = 48 obtainable stars (thresholds 12/24/48 all reachable)")

print(failures == 0 ? "\n🎉 ALL PRESTIGE CHECKS PASSED" : "\n💥 \(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)

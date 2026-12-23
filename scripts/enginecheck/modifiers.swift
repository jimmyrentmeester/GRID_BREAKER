import Foundation

// The BREACH run modifiers: what each does to the numbers and to a real run, what they pay,
// and that switches from the old tap mode do not come along.
//
//   scripts/enginecheck/run.sh modifiers

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if !ok { failures += 1; print("  FAIL \(message)") }
}

let plain = BreachConfig(), all = RunModifier.allCases

check(RunModifier.creditMultiplier([]) == 1, "no modifiers pay the usual Credits")
check(abs(RunModifier.creditMultiplier(all) - 2.8) < 1e-9, "all four pay ×2.80")
check(all.allSatisfy { $0.creditBonus > 0 }, "every modifier pays")
check(RunModifier.config([]).drain == plain.drain && RunModifier.config([]).baseLife == plain.baseLife, "none change nothing")
check(RunModifier.config([.noFever]).heatPerLink == 0, "No Fever stops the heat")
check(RunModifier.config([.firewallStorm]).firewallChance > plain.firewallChance * 2, "Firewall storm")
check(abs(RunModifier.config([.suddenDrain]).drain - plain.drain * 1.4) < 1e-9, "Sudden drain")
check(RunModifier.config([.shortFuse]).minLife < plain.minLife, "Short fuse")
let stacked = RunModifier.config(all)
check(stacked.heatPerLink == 0 && stacked.drain > plain.drain && stacked.baseLife < plain.baseLife
      && stacked.firewallMax > plain.firewallMax, "they stack")
check(RunModifier.from(ids: ["noFever", "blitz", "suddenDrain", "doubleFirewalls"]).isEmpty, "old tap switches are ignored")
check(RunModifier.from(ids: all.map(\.id)) == all, "ids survive a save")

/// Idle seconds until the RAM is gone.
func seconds(_ mods: [RunModifier]) -> Double {
    var engine = BreachEngine(seed: 3, config: RunModifier.config(mods))
    while engine.phase == .play { _ = engine.tick(1.0 / 60) }
    return engine.clock
}
check(abs(seconds([]) / seconds([.suddenDrain]) - 1.4) < 0.01, "a drained run is 1.4 times as short")

// Without Fever, Surge would be a wasted card. It is only offered when heat exists.
func offersSurge(_ config: BreachConfig) -> Bool {
    (0..<200).contains { seed in
        var engine = BreachEngine(seed: UInt64(seed), config: config)
        return engine.rollDraft().contains(.surge)
    }
}
check(offersSurge(plain) && !offersSurge(RunModifier.config([.noFever])), "no Surge without Fever")

print(failures == 0 ? "PASS modifiers" : "FAILED modifiers (\(failures))")
exit(failures == 0 ? 0 : 1)

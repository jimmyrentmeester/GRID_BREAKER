import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Confirm dialog (purchases)

/// Neon-styled confirmation overlay used before spending Credits.
struct ConfirmDialog: View {
    let title: String
    let message: String
    var confirmLabel: String = "Buy"
    var confirmColor: Color = NeonTheme.gold
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            // Far past its own column: on iPad that is only the middle of the screen.
            Color.black.opacity(0.8).padding(-2000)
                .onTapGesture(perform: onCancel)
            VStack(spacing: 16) {
                Text(title)
                    .font(.neonBody(13, .semibold))
                    .foregroundStyle(NeonTheme.textDim)
                Text(message)
                    .font(.neonTitle(18))
                    .foregroundStyle(NeonTheme.textPrimary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 14) {
                    TerminalButton(title: confirmLabel, color: confirmColor, action: onConfirm)
                    TerminalButton(title: "Cancel", color: NeonTheme.textDim, action: onCancel)
                }
                .padding(.top, 6)
            }
            .padding(28)
            .neonPanel(confirmColor, lit: true, cut: 20)
            .padding(40)
        }
    }
}

// MARK: - Purchase celebration (shared by the shops)

/// Fire the rewarding feedback for a completed purchase: a sound, a success haptic,
/// and a brief "ACQUIRED" flash (auto-dismissed). Shared by Cyberdeck + Cosmetics.
@MainActor
func celebratePurchase(_ bought: Binding<String?>, _ name: String) {
    AudioEngine.shared.play(.install)
    Haptics().success()
    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { bought.wrappedValue = name }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
        withAnimation(.easeOut(duration: 0.3)) {
            if bought.wrappedValue == name { bought.wrappedValue = nil }
        }
    }
}

/// A brief gold "ACQUIRED" reward card shown over a shop on a completed buy.
struct PurchaseFlash: View {
    let name: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 46, weight: .bold))
                .foregroundStyle(NeonTheme.gold).neonGlow(NeonTheme.gold, radius: 16)
            Text("Installed")
                .font(.neonTitle(24))
                .foregroundStyle(NeonTheme.gold).neonGlow(NeonTheme.gold, radius: 8)
            Text(name)
                .font(.neonBody(14, .bold))
                .foregroundStyle(NeonTheme.textPrimary)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .neonPanel(NeonTheme.gold, lit: true, cut: 20)
        .neonGlow(NeonTheme.gold, radius: 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}

// MARK: - Guided onboarding hint (Phase C)

/// A one-step coaching banner shown atop a shop during the onboarding meta-loop tour:
/// a cyan prompt nudging the required action, flipping to a gold "done" state with a
/// forward button once the player completes it (buy / equip). Plain banner, no overlay.
struct GuidedHint: View {
    let icon: String
    let text: String
    var done: Bool = false
    var actionLabel: String? = nil
    var action: () -> Void = {}

    private var tint: Color { done ? NeonTheme.gold : NeonTheme.cyan }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : icon)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(tint)
                .neonGlow(tint, radius: 5)
            Text(text)
                .font(.neonBody(12))
                .foregroundStyle(NeonTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if done, let actionLabel {
                Button(action: action) {
                    Text(actionLabel)
                        .font(.neonBody(12, .bold))
                        .foregroundStyle(NeonTheme.cyan)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(CutCorner(8).stroke(NeonTheme.cyan, lineWidth: 1.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(TerminalButtonStyle())
            }
        }
        .padding(12)
        .neonPanel(tint, lit: true)
    }
}

// MARK: - Cyberdeck upgrade screen

/// Spend Credits on permanent Cyberdeck upgrades. The store is the authority for
/// the purchase (deterministic cost/effect); this view only presents it.
struct CyberdeckView: View {
    @Bindable var store: GameStore
    /// When true (entered from the onboarding meta-loop intro), shows a one-step guided
    /// hint nudging the first purchase, then offers to continue to Cosmetics.
    var guided: Bool = false
    var onGuidedDone: () -> Void = {}
    let onBack: () -> Void
    @State private var pending: CyberdeckUpgrade?
    @State private var bought: String?
    @State private var guidedDone = false

    var body: some View {
        ZStack {
            VStack(spacing: 20) {
                ScreenHeader("Cyberdeck") { CreditsLabel(credits: store.cyberdeck.credits) }

                if guided {
                    GuidedHint(
                        icon: "cpu.fill",
                        text: guidedDone ? "Upgrade installed! Now see what you can wear."
                                         : "Tap a price to buy your first upgrade. RAM Buffer is a great start.",
                        done: guidedDone,
                        actionLabel: guidedDone ? "Loadout" : nil,
                        action: onGuidedDone)
                }

                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(CyberdeckUpgrade.allCases) { upgrade in
                            UpgradeRow(upgrade: upgrade, deck: store.cyberdeck,
                                       onBuy: { pending = upgrade },        // confirm before spending
                                       onStart: {
                                           AudioEngine.shared.play(.uiTap)
                                           store.startRuns(with: store.cyberdeck.start == upgrade ? nil : upgrade)
                                       })
                        }
                        Text("Upgrades work in Breach and the tap modes. The campaign and the Daily Hack are the same for everyone.")
                            .font(.neonBody(12)).foregroundStyle(NeonTheme.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .scrollIndicators(.hidden)
                TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
            }
            .padding(24)

            if let p = pending {
                let lvl = p.currentLevel(in: store.cyberdeck)
                ConfirmDialog(title: "Confirm purchase",
                              message: "\(p.title) → Lv \(lvl + 1)\n\(p.cost(atLevel: lvl).formatted()) CR",
                              onConfirm: {
                                  let ok = store.purchase(p)
                                  pending = nil
                                  if ok {
                                      celebratePurchase($bought, "\(p.title) Lv \(lvl + 1)")
                                      if guided { withAnimation(.easeOut(duration: 0.3)) { guidedDone = true } }
                                  }
                              },
                              onCancel: { pending = nil })
            }
            if let bought { PurchaseFlash(name: bought) }
        }
    }
}

private struct UpgradeRow: View {
    let upgrade: CyberdeckUpgrade
    let deck: Cyberdeck
    let onBuy: () -> Void
    let onStart: () -> Void

    private var level: Int { upgrade.currentLevel(in: deck) }
    private var maxed: Bool { level >= upgrade.maxLevel }
    private var cost: Int { upgrade.cost(atLevel: level) }
    private var affordable: Bool { !maxed && deck.credits >= cost }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            effect
            start
        }
        .padding(14)
        .neonPanel(affordable ? NeonTheme.gold : NeonTheme.cyan)
    }

    /// The last level brings something to play with: its exploit, from the first layer on.
    @ViewBuilder private var start: some View {
        let exploit = upgrade.startExploit, isOn = deck.start == upgrade
        if maxed {
            Button(action: onStart) {
                HStack(spacing: 10) {
                    Image(systemName: exploit.symbol).font(.system(size: 15, weight: .bold)).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Start with \(exploit.title)").font(.neonBody(14, .bold))
                        Text(exploit.detail).font(.neonBody(12)).opacity(0.8)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 18, weight: .bold))
                }
                .foregroundStyle(isOn ? NeonTheme.gold : NeonTheme.textPrimary)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(CutCorner(8).fill(NeonTheme.gold.opacity(isOn ? 0.14 : 0.04)))
                .overlay(CutCorner(8).stroke(NeonTheme.gold.opacity(isOn ? 1 : 0.35), lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(TerminalButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Start every Breach run with \(exploit.title). \(exploit.detail) One at a time.")
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        } else {
            Label("Level \(upgrade.maxLevel): start Breach runs with \(exploit.title)", systemImage: exploit.symbol)
                .font(.neonBody(12, .semibold))
                .foregroundStyle(NeonTheme.gold.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var effect: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(upgrade.title)
                        .font(.neonBody(15, .bold))
                        .foregroundStyle(NeonTheme.textPrimary)
                    Text("Lv \(level)/\(upgrade.maxLevel)")
                        .font(.neonBody(12))
                        .foregroundStyle(NeonTheme.textDim)
                }
                Text(upgrade.detail)
                    .font(.neonBody(12))
                    .foregroundStyle(NeonTheme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                // What the purchases add up to so far.
                if level > 0 {
                    Text("Now: \(upgrade.cumulativeEffect(at: level))")
                        .font(.neonBody(12, .semibold))
                        .foregroundStyle(NeonTheme.cyan)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Level pips.
                HStack(spacing: 4) {
                    ForEach(0..<upgrade.maxLevel, id: \.self) { i in
                        SlantBar()
                            .fill(i < level ? NeonTheme.cyan : Color.white.opacity(0.15))
                            .frame(width: 22, height: 7)
                    }
                }
                .accessibilityHidden(true)   // decorative; level is in the label below
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(upgrade.title), level \(level) of \(upgrade.maxLevel). \(level > 0 ? "Now \(upgrade.cumulativeEffect(at: level)). " : "")\(upgrade.detail)")
            Button(action: onBuy) {
                NeonTag(text: maxed ? "Max" : "\(cost.formatted()) CR", tint: affordable ? NeonTheme.gold : NeonTheme.textDim,
                        filled: affordable)
                    .frame(minHeight: 44)          // ≥44pt tap target (Apple HIG)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TerminalButtonStyle())
            .disabled(!affordable)
            .accessibilityLabel(maxed ? "\(upgrade.title) fully upgraded"
                                      : "Upgrade \(upgrade.title), costs \(cost) credits")
            .accessibilityHint(affordable ? "" : maxed ? "" : "Not enough credits")
        }
    }
}

// MARK: - Codex (rules reference)

/// A scannable, always-available reference for every mechanic — node types, the RAM
/// clock, Fever, the streak multiplier, grid growth, Cyberdeck upgrades, and the modes.
/// Reachable from the menu, Settings, and the pause menu, so a player can re-read what
/// anything means at any time (the campaign teaches by doing; this is the manual).
/// Cyberdeck rows reuse `CyberdeckUpgrade.detail` so the reference can't drift from the
/// real numbers.
struct CodexView: View {
    let onBack: () -> Void

    /// One reference row: a color-coded glyph, a name, and a short explanation.
    private struct Entry: Identifiable {
        let icon: String
        let color: Color
        let name: String
        let text: String
        var id: String { name }
    }

    private var breach: [Entry] {
        [
            Entry(icon: "scribble", color: NeonTheme.cyan, name: "The line",
                  text: "Drag through daemons and let go. Every link raises the multiplier, does damage to the core and refills RAM."),
            Entry(icon: "circle.dashed", color: NeonTheme.gold, name: "Closed circuit",
                  text: "End a line of four or more on the daemon where you started. It hits harder and burns every firewall."),
            Entry(icon: "scissors", color: NeonTheme.danger, name: "Cut",
                  text: "Touch a firewall while you draw and your line is gone. That costs RAM."),
            Entry(icon: "arrow.left.and.right", color: NeonTheme.danger, name: "Trace",
                  text: "A red lane lights up, then fires. It cuts any line in its way."),
            Entry(icon: "stopwatch.fill", color: NeonTheme.gold, name: "Clutch",
                  text: "Let go in the last instant before a trace hits your line: damage times 1.5."),
            Entry(icon: "slowmo", color: NeonTheme.cyan, name: "Slow motion",
                  text: "Time slows down when a trace is about to hit your line, and once per layer when your RAM is nearly gone. Use it."),
            Entry(icon: "arrow.down.to.line", color: NeonTheme.cyan, name: "Overkill",
                  text: "Damage left over when a core breaks carries into the next one."),
            Entry(icon: "square.stack.fill", color: NeonTheme.magenta, name: "Exploits",
                  text: "After every core you install one of three. They stack for the rest of the run."),
            Entry(icon: "crown.fill", color: NeonTheme.danger, name: "Warden",
                  text: "Every fourth layer. A far tougher core."),
        ]
    }

    private var targets: [Entry] {
        let colors = BreachScene.Colors.equipped()
        return [
            Entry(icon: "circle.grid.cross.fill", color: NeonTheme.cyan, name: "Daemon",
                  text: "A single crystal, the basic target. Gives score and RAM."),
            Entry(icon: "lock.square.fill", color: Color(colors.armored), name: "Armored daemon",
                  text: "A locked cube with two clamps. In Breach each link you hold opens one, in the tap modes each tap does."),
            Entry(icon: "sparkles", color: Color(colors.cache), name: "Data cache",
                  text: "A gem that throws rays, gone in no time. Worth a lot of score and RAM, harmless to miss."),
            Entry(icon: "scribble.variable", color: Color(colors.worm), name: "Worm",
                  text: "Crawls in circles and coils up right before it hops to a cell nearby."),
            Entry(icon: "exclamationmark.triangle.fill", color: NeonTheme.danger, name: "Firewall",
                  text: "A red star on striped ground. Never touch it. In the tap modes it ends the run at once."),
        ]
    }

    private var powerUps: [Entry] {
        [
            Entry(icon: "snowflake", color: NeonTheme.cyan, name: "Freeze",
                  text: "Stops the RAM clock and the whole grid for a few seconds."),
            Entry(icon: "bolt.fill", color: NeonTheme.gold, name: "Overclock",
                  text: "Doubles your score for a few seconds, on top of Fever."),
            Entry(icon: "wind", color: NeonTheme.magenta, name: "Purge",
                  text: "Clears every firewall on the board."),
        ]
    }

    private var systems: [Entry] {
        [
            Entry(icon: "memorychip.fill", color: NeonTheme.cyan, name: "RAM",
                  text: "Your clock. It always drains, good hits refill it, mistakes cost you. Empty means the run is over."),
            Entry(icon: "bolt.fill", color: NeonTheme.gold, name: "Fever",
                  text: "Clean hits fill the thin bar. When it is full, everything turns gold and scores double for a while."),
            Entry(icon: "flame.fill", color: NeonTheme.magenta, name: "Clean streak",
                  text: "In Classic, a long run without mistakes raises your score multiplier. One miss resets it."),
            Entry(icon: "square.grid.4x3.fill", color: NeonTheme.cyan, name: "Bigger grid",
                  text: "The grid grows as you get further."),
            Entry(icon: "slider.horizontal.3", color: NeonTheme.magenta, name: "Modifiers",
                  text: "Optional handicaps for Breach. Harder runs, more Credits."),
        ]
    }

    private var protocolObjectives: [Entry] {
        [
            Entry(icon: "list.number", color: NeonTheme.gold, name: "Daemon set",
                  text: "Numbered daemons. Tap them in order. A finished set multiplies your next hit by 4."),
            Entry(icon: "hexagon.fill", color: NeonTheme.danger, name: "Intrusion",
                  text: "Hostile, one tap clears it. It does not charge Fever."),
            Entry(icon: "square.dashed", color: NeonTheme.danger, name: "DMZ purge",
                  text: "Clear every cell of the red zone. Until you do, intrusions creep over the rest of the grid. A full grid ends the run."),
        ]
    }

    private var modes: [Entry] {
        [
            Entry(icon: "scribble", color: NeonTheme.cyan, name: "Breach",
                  text: "Draw lines, break cores, dive deeper. Every run builds a different set of exploits."),
            Entry(icon: "flag.fill", color: NeonTheme.cyan, name: "Campaign",
                  text: "Four corps, three jobs each, and a boss. Every job takes away one of the boss's defences."),
            Entry(icon: "infinity", color: NeonTheme.cyan, name: "Classic",
                  text: "The original game: tap for as long as your reflexes hold."),
            Entry(icon: "scope", color: NeonTheme.magenta, name: "Protocol",
                  text: "Classic with orders: daemon sets and DMZ purges take turns."),
            Entry(icon: "calendar", color: NeonTheme.magenta, name: "Daily hack",
                  text: "One Breach run a day, the same for everyone, with a rule for every weekday. Play every day to build a streak."),
        ]
    }

    var body: some View {
        VStack(spacing: 16) {
            ScreenHeader("Codex")
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    section("Breach", breach)
                    section("Exploits", BreachExploit.allCases.map {
                        Entry(icon: $0.symbol, color: NeonTheme.cyan, name: $0.title, text: $0.detail)
                    })
                    section("On the grid", targets)
                    section("Clock and score", systems)
                    section("Power-ups in the tap modes", powerUps)
                    section("Protocol", protocolObjectives)
                    // The upgrades' own descriptions, so this can't drift from the real effects.
                    section("Cyberdeck", CyberdeckUpgrade.allCases.map {
                        Entry(icon: "cpu.fill", color: NeonTheme.gold, name: $0.title, text: $0.detail)
                    } + [Entry(icon: "square.stack.fill", color: NeonTheme.magenta, name: "Start exploit",
                               text: "A finished upgrade can put its exploit in your deck at the start of every Breach run. You choose one.")])
                    section("Modes", modes)
                }
                .padding(18)
                .neonPanel(cut: 16)
            }
            .scrollIndicators(.hidden)
            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(24)
    }

    private func section(_ title: String, _ entries: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.neonTitle(20)).foregroundStyle(NeonTheme.textPrimary).accessibilityAddTraits(.isHeader)
            ForEach(entries) { row($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ e: Entry) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: e.icon)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(e.color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.name).font(.neonBody(15, .bold)).foregroundStyle(NeonTheme.textPrimary)
                Text(e.text).font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Run modifiers (endless depth)

/// Pick optional Endless challenges. Each makes the run harder and multiplies the Credits
/// earned (never the leaderboard score — that stays fair). The choice persists.
struct ModifiersView: View {
    @Bindable var store: GameStore
    let onPlay: () -> Void
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ScreenHeader("Modifiers") {
                Text(String(format: "×%.2f CR", store.runCreditMultiplier))
                    .font(.neonBody(16, .bold))
                    .foregroundStyle(NeonTheme.gold)
            }
            Text("Handicaps for your Breach runs. Each makes a run harder and pays more Credits. Your score counts the same.")
                .font(.neonBody(13))
                .foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .leading)

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(RunModifier.allCases) { mod in
                        ModifierRow(mod: mod, isOn: store.isModifierOn(mod.id)) {
                            store.toggleModifier(mod.id)
                            AudioEngine.shared.play(.uiTap)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)

            NeonCTA(title: "Jack in", detail: store.breachBestScore > 0 ? "Best \(store.breachBestScore.formatted())" : nil, action: onPlay)
            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(24)
    }
}

private struct ModifierRow: View {
    let mod: RunModifier
    let isOn: Bool
    let onToggle: () -> Void
    private var accent: Color { isOn ? NeonTheme.magenta : NeonTheme.textDim }

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                Image(systemName: mod.symbol)
                    .font(.system(size: 16)).foregroundStyle(accent).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(mod.label)
                            .font(.neonBody(14, .bold))
                            .foregroundStyle(NeonTheme.textPrimary)
                        Text(String(format: "+%.0f%%", mod.creditBonus * 100))
                            .font(.neonBody(12, .heavy))
                            .foregroundStyle(NeonTheme.gold)
                    }
                    Text(mod.detail)
                        .font(.neonBody(12))
                        .foregroundStyle(NeonTheme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                NeonTag(text: isOn ? "On" : "Off", tint: accent, filled: isOn)
            }
            .padding(14)
            .neonPanel(accent, lit: isOn)
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(mod.label). \(mod.detail). Plus \(Int(mod.creditBonus * 100)) percent credits")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - High scores

struct HighScoresView: View {
    let breachBest: Int
    let breachLayer: Int
    let scores: [HighScoreEntry]
    let dailyBest: Int
    let campaignProgress: Int
    let campaignTotal: Int
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ScreenHeader("Top runs")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .lastTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Breach").font(.neonBody(14, .semibold)).foregroundStyle(NeonTheme.textDim)
                            Text(breachBest > 0 ? breachBest.formatted() : "No run yet")
                                .font(.neonTitle(breachBest > 0 ? 44 : 24))
                                .foregroundStyle(NeonTheme.textPrimary)
                                .shadow(color: NeonTheme.cyan, radius: 14)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        Spacer()
                        if breachLayer > 0 {
                            Text("Layer \(breachLayer)").font(.neonTitle(20)).foregroundStyle(NeonTheme.gold)
                        }
                    }
                    .padding(18)
                    .neonPanel(lit: true, cut: 16)
                    .accessibilityElement(children: .combine)

                    HStack(spacing: 12) {
                        statBox("Daily hack today", dailyBest > 0 ? dailyBest.formatted() : "None", NeonTheme.magenta)
                        statBox("Campaign", "\(campaignProgress)/\(campaignTotal)", NeonTheme.gold)
                    }

                    Text("Classic").font(.neonTitle(18)).foregroundStyle(NeonTheme.textPrimary).padding(.top, 8)
                    if scores.isEmpty {
                        Text("Your five best Classic runs will show up here.")
                            .font(.neonBody(14)).foregroundStyle(NeonTheme.textDim)
                    }
                    ForEach(Array(scores.enumerated()), id: \.element.id) { index, entry in
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text("\(index + 1)").foregroundStyle(NeonTheme.textDim)
                            Text(entry.score.formatted()).foregroundStyle(index == 0 ? NeonTheme.gold : NeonTheme.textPrimary)
                            Spacer()
                            Text(entry.date, format: .dateTime.day().month().year())
                                .font(.neonBody(13)).foregroundStyle(NeonTheme.textDim)
                        }
                        .font(.neonTitle(19))
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .neonPanel(index == 0 ? NeonTheme.gold : NeonTheme.gridLineDim)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .scrollIndicators(.hidden)
            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(24)
    }

    private func statBox(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.neonTitle(22)).foregroundStyle(color)
            Text(label).font(.neonBody(12)).foregroundStyle(NeonTheme.textDim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .neonPanel(color)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Settings / About

/// Preferences (sound, haptics), accessibility status, help, a guarded progress
/// reset, and an about/version block. Preferences persist via `GameStore`; the
/// reset wipes gameplay progress but keeps your preferences (see `resetProgress`).
struct SettingsView: View {
    @Bindable var store: GameStore
    let onTutorial: () -> Void
    var onCodex: () -> Void = {}
    let onBack: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmingReset = false
    @State private var playing = AudioEngine.shared.score.sector
    @State private var lastTrackNote = false

    private func applyPlaylist() {
        let audio = AudioEngine.shared
        audio.playlist = store.playlist(seed: audio.playlist.seed, turn: audio.playlist.turn)
        playing = audio.score.sector
    }

    private func listen(to track: MusicSector) {
        AudioEngine.shared.audition(track)
        playing = track
    }

    /// Switching a track on also plays it, so you know which one it is.
    private func toggle(_ track: MusicSector) {
        let on = !store.isTrackOn(track)
        lastTrackNote = !store.setTrack(track, on: on)
        applyPlaylist()
        if on { listen(to: track) }
    }

    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "—"
        let b = info?["CFBundleVersion"] as? String ?? "—"
        return "v\(v) (build \(b))"
    }

    var body: some View {
        ZStack {
            // Title and Back stay put; only the settings scroll, as on every other screen.
            VStack(spacing: 16) {
                ScreenHeader("Settings")
                ScrollView {
                    VStack(spacing: 22) {
                        section("Sound and touch") {
                            SettingToggleRow(label: "Sound",
                                             systemImage: store.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                                             isOn: store.soundEnabled) {
                                let on = !store.soundEnabled
                                store.setSoundEnabled(on)
                                AudioEngine.shared.enabled = on
                                if on { AudioEngine.shared.play(.uiTap) }
                            }
                            SettingSliderRow(label: "Music", systemImage: "music.note",
                                             value: store.musicVolume) { v in
                                store.setMusicVolume(v); AudioEngine.shared.musicVolume = v
                            }
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                if let note = AudioEngine.shared.musicNote {
                                    Text(note).font(.neonBody(13)).foregroundStyle(NeonTheme.gold)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            SettingSliderRow(label: "Effects", systemImage: "waveform",
                                             value: store.sfxVolume,
                                             onCommit: { AudioEngine.shared.play(.decode) }) { v in
                                store.setSfxVolume(v); AudioEngine.shared.sfxVolume = v
                            }
                            SettingToggleRow(label: "Haptics",
                                             systemImage: "iphone.radiowaves.left.and.right",
                                             isOn: store.hapticsEnabled) {
                                let on = !store.hapticsEnabled
                                store.setHapticsEnabled(on)
                                Haptics.enabled = on
                                if on { Haptics().impact(.light) }
                            }
                        }

                        section("Soundtrack") {
                            Text("The tracks take turns. Tap a note to listen.")
                                .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.75))
                            SettingToggleRow(label: "Shuffle", systemImage: "shuffle", isOn: store.shuffleTracks) {
                                store.setShuffleTracks(!store.shuffleTracks)
                                applyPlaylist()
                            }
                            ForEach(MusicSector.allCases, id: \.self) { track in
                                TrackRow(track: track, isOn: store.isTrackOn(track), isPlaying: playing == track,
                                         onListen: { listen(to: track) }, onToggle: { toggle(track) })
                            }
                            if lastTrackNote {
                                Text("One track stays on. For silence, turn Music down.")
                                    .font(.neonBody(13)).foregroundStyle(NeonTheme.gold)
                            }
                        }

                        section("Accessibility") {
                            SettingInfoRow(label: "Reduce motion",
                                           value: reduceMotion ? "On" : "Off",
                                           note: "Follows iOS")
                        }

                        section("Help") {
                            SettingActionRow(label: "How to play", systemImage: "graduationcap",
                                             color: NeonTheme.cyan, action: onTutorial)
                            SettingActionRow(label: "Codex", systemImage: "book.closed.fill",
                                             color: NeonTheme.cyan, action: onCodex)
                        }

                        section("Data") {
                            SettingActionRow(label: "Reset progress", systemImage: "trash",
                                             color: NeonTheme.danger) { confirmingReset = true }
                        }

                        VStack(spacing: 4) {
                            Text("GRID_BREAKER")
                                .font(.neonBody(14, .heavy))
                                .foregroundStyle(NeonTheme.magenta)
                                .neonGlow(NeonTheme.magenta, radius: 5)
                            Text(versionLine)
                                .font(.neonBody(12))
                                .foregroundStyle(NeonTheme.textDim)
                        }
                        .padding(.vertical, 8)
                    }
                }
                .scrollIndicators(.hidden)
                TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
            }
            .padding(24)
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity)
            .onDisappear { AudioEngine.shared.enterMenu() }     // an auditioned track may be off

            if confirmingReset {
                ConfirmDialog(title: "Reset progress",
                              message: "Wipe all Credits, upgrades,\nhigh scores, cosmetics and\ncampaign progress?",
                              confirmLabel: "Reset",
                              confirmColor: NeonTheme.danger,
                              onConfirm: {
                                  store.resetProgress()
                                  // Re-apply cosmetics defaults globally (they were just wiped).
                                  LoadoutItem.applyEquipped(from: store)
                                  confirmingReset = false
                              },
                              onCancel: { confirmingReset = false })
            }
        }
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.neonBody(12, .semibold))
                .foregroundStyle(NeonTheme.textDim)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One track of the soundtrack: listen to it on the left, on or off on the right.
private struct TrackRow: View {
    let track: MusicSector
    let isOn: Bool
    let isPlaying: Bool
    let onListen: () -> Void
    let onToggle: () -> Void

    private var about: String {
        switch track {
        case .skyline:  return "Coastal night drive"
        case .undertow: return "Side-street electro"
        case .kernel:   return "The chase"
        case .warden:   return "Slow, huge, for bosses"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onListen) {
                HStack(spacing: 12) {
                    Image(systemName: isPlaying ? "speaker.wave.2.fill" : "music.note")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(isPlaying ? NeonTheme.magenta : NeonTheme.cyan)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.neonBody(15, .bold)).foregroundStyle(NeonTheme.textPrimary)
                        Text(about).font(.neonBody(12)).foregroundStyle(NeonTheme.textPrimary.opacity(0.7))
                    }
                    Spacer(minLength: 8)
                }
                .padding(.leading, 16).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Listen to \(track.title)")
            .accessibilityHint(about)
            Button(action: onToggle) {
                NeonTag(text: isOn ? "On" : "Off", tint: isOn ? NeonTheme.cyan : NeonTheme.textDim, filled: isOn)
                    .padding(.horizontal, 16).padding(.vertical, 13)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(track.title)
            .accessibilityValue(isOn ? "On" : "Off")
        }
        .buttonStyle(TerminalButtonStyle())
        .opacity(isOn ? 1 : 0.7)
        .neonPanel(isPlaying ? NeonTheme.magenta : NeonTheme.cyan)
    }
}

/// A labelled ON/OFF preference toggle (tap to flip).
private struct SettingToggleRow: View {
    let label: String
    let systemImage: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label(label, systemImage: systemImage)
                    .font(.neonBody(15, .bold))
                    .foregroundStyle(NeonTheme.textPrimary)
                Spacer()
                NeonTag(text: isOn ? "On" : "Off", tint: isOn ? NeonTheme.cyan : NeonTheme.textDim, filled: isOn)
            }
            .padding(.horizontal, 16).padding(.vertical, 13)
            .neonPanel()
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityHint("Double tap to turn \(isOn ? "off" : "on")")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// A labelled 0–100% volume slider. Applies live via `onChange`; `onCommit` fires
/// when the drag ends (used to preview the new SFX level).
private struct SettingSliderRow: View {
    let label: String
    let systemImage: String
    var onCommit: (() -> Void)? = nil
    let onChange: (Double) -> Void
    @State private var live: Double

    init(label: String, systemImage: String, value: Double,
         onCommit: (() -> Void)? = nil, onChange: @escaping (Double) -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.onCommit = onCommit
        self.onChange = onChange
        _live = State(initialValue: value)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Label(label, systemImage: systemImage)
                    .font(.neonBody(15, .bold))
                    .foregroundStyle(NeonTheme.textPrimary)
                Spacer()
                Text("\(Int((live * 100).rounded()))%")
                    .font(.neonBody(13, .heavy))
                    .foregroundStyle(NeonTheme.cyan)
                    .frame(width: 52, alignment: .trailing)
            }
            Slider(value: $live, in: 0...1) { editing in if !editing { onCommit?() } }
                .tint(NeonTheme.cyan)
                .onChange(of: live) { _, v in onChange(v) }
                .accessibilityLabel("\(label) volume")
                .accessibilityValue("\(Int((live * 100).rounded())) percent")
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .neonPanel()
    }
}

/// A read-only status row (e.g. an OS-driven setting we only reflect).
private struct SettingInfoRow: View {
    let label: String
    let value: String
    let note: String

    var body: some View {
        HStack {
            Text(label)
                .font(.neonBody(15, .bold))
                .foregroundStyle(NeonTheme.textPrimary)
            Spacer()
            Text(note)
                .font(.neonBody(12))
                .foregroundStyle(NeonTheme.textDim)
            Text(value)
                .font(.neonBody(13, .heavy))
                .foregroundStyle(NeonTheme.textDim)
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .neonPanel()
    }
}

/// A tappable action row (launches a flow / triggers a guarded action).
private struct SettingActionRow: View {
    let label: String
    let systemImage: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label(label, systemImage: systemImage)
                    .font(.neonBody(15, .bold))
                    .foregroundStyle(color)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(NeonTheme.textDim)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 13)
            .neonPanel()
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityLabel(label)
    }
}

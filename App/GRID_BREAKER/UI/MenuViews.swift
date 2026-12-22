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
                        text: guidedDone ? "Upgrade installed! Now pick a look."
                                         : "Tap a price to buy your first upgrade. RAM Buffer is a great start.",
                        done: guidedDone,
                        actionLabel: guidedDone ? "Cosmetics" : nil,
                        action: onGuidedDone)
                }

                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(CyberdeckUpgrade.allCases) { upgrade in
                            UpgradeRow(upgrade: upgrade, deck: store.cyberdeck) {
                                pending = upgrade            // confirm before spending
                            }
                        }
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

    private var level: Int { upgrade.currentLevel(in: deck) }
    private var maxed: Bool { level >= upgrade.maxLevel }
    private var cost: Int { upgrade.cost(atLevel: level) }
    private var affordable: Bool { !maxed && deck.credits >= cost }

    var body: some View {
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
                // Cumulative effect bought so far (dimmed until you own a level, so
                // the player sees what their purchases add up to at a glance).
                Text("▸ \(upgrade.cumulativeEffect(at: level))")
                    .font(.neonBody(12, .semibold))
                    .foregroundStyle(level > 0 ? NeonTheme.cyan : NeonTheme.textDim.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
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
            .accessibilityLabel("\(upgrade.title), level \(level) of \(upgrade.maxLevel). Currently \(upgrade.cumulativeEffect(at: level)). \(upgrade.detail)")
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
        .padding(14)
        .neonPanel(affordable ? NeonTheme.gold : NeonTheme.cyan)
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
                  text: "In Endless, a long run without mistakes raises your score multiplier. One miss resets it."),
            Entry(icon: "square.grid.4x3.fill", color: NeonTheme.cyan, name: "Bigger grid",
                  text: "The grid grows as you get further."),
            Entry(icon: "slider.horizontal.3", color: NeonTheme.magenta, name: "Modifiers",
                  text: "Optional rules that make Endless harder and pay more Credits."),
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
                  text: "\(Campaign.count) cores in \(Campaign.chapters.count) chapters. Tap to decode, reach the target, earn stars."),
            Entry(icon: "infinity", color: NeonTheme.cyan, name: "Endless",
                  text: "Tap for as long as your reflexes hold."),
            Entry(icon: "scope", color: NeonTheme.magenta, name: "Protocol",
                  text: "Endless with orders: daemon sets and DMZ purges take turns."),
            Entry(icon: "calendar", color: NeonTheme.magenta, name: "Daily hack",
                  text: "One board a day, the same for everyone. Play every day to build a streak."),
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
                    })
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

// MARK: - Cosmetics (palettes)

struct CosmeticsView: View {
    @Bindable var store: GameStore
    /// The palette being live-previewed (owned by RootView so the full-screen
    /// backdrop re-themes too). Transient — never persisted, ends on any exit.
    @Binding var previewPaletteID: String?
    /// When true (entered from the onboarding meta-loop intro), nudges the player to
    /// equip a look, then wraps up the guided tour.
    var guided: Bool = false
    var onGuidedDone: () -> Void = {}
    let onBack: () -> Void
    @State private var pending: Palette?
    @State private var pendingTrail: TrailSkin?
    @State private var pendingGlyphs: GlyphSet?
    /// Transient feedback strip for trails/glyphs ("NEED 240 MORE CR…"); auto-clears.
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?

    /// The four cosmetic categories, one list at a time (the catalog outgrew one scroll).
    enum Tab: String, CaseIterable { case palettes = "PALETTES", trails = "TRAILS", glyphs = "GLYPHS", icons = "ICONS" }
    @State private var tab: Tab = .palettes
    /// Which app icon iOS reports as active ("classic" when on the primary icon).
    @State private var equippedIconID: String = "classic"

    private var previewingPalette: Palette? {
        previewPaletteID.map(Palettes.byID)
    }
    @State private var bought: String?
    @State private var guidedDone = false

    private func sectionLabel(_ s: String) -> some View {
        Text(s).font(.neonBody(12, .semibold))
            .foregroundStyle(NeonTheme.textDim)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 14) {
                ScreenHeader("Cosmetics") { CreditsLabel(credits: store.cyberdeck.credits) }

                if guided {
                    GuidedHint(
                        icon: "paintpalette.fill",
                        text: guidedDone ? "Looking sharp. You're all set."
                                         : "Tap a palette to recolour the whole game.",
                        done: guidedDone,
                        actionLabel: guidedDone ? "Done" : nil,
                        action: onGuidedDone)
                }

                // Live-preview strip (palette being tried on) or a transient notice
                // (trail affordability/goal feedback). Preview wins when both exist.
                if let p = previewingPalette {
                    PreviewStrip(text: previewText(for: p), accent: p.primary) {
                        endPreview()
                    }
                } else if let notice {
                    PreviewStrip(text: notice, accent: NeonTheme.gold, onEnd: nil)
                }

                ShopTabs(selected: $tab)

                ScrollView {
                    VStack(spacing: 12) {
                        switch tab {
                        case .palettes:
                            ForEach(Palettes.all) { palette in
                                PaletteRow(palette: palette,
                                           owned: store.ownsPalette(palette.id),
                                           equipped: store.equippedPaletteID == palette.id,
                                           affordable: store.cyberdeck.credits >= palette.cost,
                                           lockGoal: palette.prestige?.goal,
                                           lockProgress: palette.prestige.map(progress)) {
                                    tapped(palette)
                                }
                            }
                        case .trails:
                            ForEach(TrailSkins.all) { skin in
                                TrailRow(skin: skin,
                                         owned: store.ownsTrail(skin.id),
                                         equipped: store.equippedTrailID == skin.id,
                                         affordable: store.cyberdeck.credits >= skin.cost,
                                         lockGoal: skin.prestige?.goal,
                                         lockProgress: skin.prestige.map(progress)) {
                                    tappedTrail(skin)
                                }
                            }
                        case .glyphs:
                            ForEach(GlyphSets.all) { set in
                                GlyphRow(set: set,
                                         owned: store.ownsGlyphs(set.id),
                                         equipped: store.equippedGlyphID == set.id,
                                         affordable: store.cyberdeck.credits >= set.cost) {
                                    tappedGlyphs(set)
                                }
                            }
                        case .icons:
                            ForEach(AppIconStyles.all) { style in
                                IconRow(style: style,
                                        owned: store.ownsIcon(style.id),
                                        equipped: equippedIconID == style.id,
                                        lockGoal: style.prestige?.goal,
                                        lockProgress: style.prestige.map(progress)) {
                                    tappedIcon(style)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }

                TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
            }
            .padding(24)

            if let p = pending {
                ConfirmDialog(title: "Confirm purchase",
                              message: "\(p.name) palette\n\(p.cost.formatted()) CR",
                              confirmLabel: "Buy and equip",
                              onConfirm: { purchaseAndEquip(p); pending = nil },
                              onCancel: { pending = nil; endPreview() })
            }
            if let t = pendingTrail {
                ConfirmDialog(title: "Confirm purchase",
                              message: "\(t.name) trail\n\(t.cost.formatted()) CR",
                              confirmLabel: "Buy and equip",
                              onConfirm: { purchaseAndEquipTrail(t); pendingTrail = nil },
                              onCancel: { pendingTrail = nil })
            }
            if let g = pendingGlyphs {
                ConfirmDialog(title: "Confirm purchase",
                              message: "\(g.name) glyphs\n\(g.cost.formatted()) CR",
                              confirmLabel: "Buy and equip",
                              onConfirm: { purchaseAndEquipGlyphs(g); pendingGlyphs = nil },
                              onCancel: { pendingGlyphs = nil })
            }
            if let bought { PurchaseFlash(name: bought) }
        }
        .onAppear { refreshEquippedIcon() }
        .onDisappear {
            endPreview()                 // leaving the shop always restores the equipped look
            noticeTask?.cancel()
        }
    }

    /// Progress toward a prestige goal, for the lock chip ("18/24★").
    private func progress(_ p: Prestige) -> String {
        p.progressLabel(totalStars: store.totalStars,
                        campaignProgress: store.campaignProgress,
                        dailyStreak: store.lastDailyStreak)
    }

    // MARK: Live palette preview (try-before-you-buy/earn — Cosmetics 2.0)

    /// Why the previewed palette isn't equipped yet — an honest, actionable line.
    private func previewText(for p: Palette) -> String {
        if let pr = p.prestige { return "\(p.name): \(pr.goal), \(progress(pr))" }
        let short = p.cost - store.cyberdeck.credits
        if short > 0 { return "\(p.name): \(short) CR short" }
        return "Trying on \(p.name)"
    }

    /// Re-theme the whole screen in `palette`, without owning/equipping anything.
    private func preview(_ palette: Palette) {
        NeonTheme.current = palette
        withAnimation(.easeOut(duration: 0.25)) { previewPaletteID = palette.id }
    }

    /// Restore the equipped palette (no-op when not previewing).
    private func endPreview() {
        guard previewPaletteID != nil else { return }
        NeonTheme.current = Palettes.byID(store.equippedPaletteID)
        withAnimation(.easeOut(duration: 0.25)) { previewPaletteID = nil }
    }

    /// Show a short trail-feedback notice ("NEED 240 MORE CR…"); auto-clears.
    private func showNotice(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) { notice = nil }
        }
    }

    // MARK: Palettes
    private func tapped(_ palette: Palette) {
        if store.ownsPalette(palette.id) {
            endPreview()
            equip(palette)
        } else if previewPaletteID == palette.id {
            endPreview()                             // tap the previewed one again → off
        } else {
            preview(palette)                         // locked/unaffordable: SEE it anyway
            if palette.prestige == nil && store.cyberdeck.credits >= palette.cost {
                pending = palette                    // affordable: informed confirm on top
            }
        }
    }
    private func equip(_ palette: Palette) {
        NeonTheme.current = palette          // apply before the store mutation re-renders
        store.equipPalette(palette.id)
        if guided { withAnimation(.easeOut(duration: 0.3)) { guidedDone = true } }
    }
    private func purchaseAndEquip(_ palette: Palette) {
        guard store.buyPalette(id: palette.id, cost: palette.cost) else { return }
        endPreview()
        equip(palette)
        celebratePurchase($bought, "\(palette.name) palette")
    }

    // MARK: Tap trails
    private func tappedTrail(_ skin: TrailSkin) {
        if store.ownsTrail(skin.id) { equipTrail(skin) }
        else if let pr = skin.prestige {             // earn-only: show the goal, no buy path
            showNotice("\(skin.name): \(pr.goal), \(progress(pr))")
        } else if store.cyberdeck.credits >= skin.cost { pendingTrail = skin }
        else {                                       // the swatch IS the preview; explain the gap
            showNotice("\(skin.name): \(skin.cost - store.cyberdeck.credits) CR short")
        }
    }

    // MARK: App icons (earn-only; the equip lives in iOS itself)
    private func tappedIcon(_ style: AppIconStyle) {
        if store.ownsIcon(style.id) {
            guard UIApplication.shared.supportsAlternateIcons else {
                showNotice("This device can't change app icons"); return
            }
            let previous = equippedIconID
            equippedIconID = style.id                       // optimistic; revert on failure
            UIApplication.shared.setAlternateIconName(style.iconName) { error in
                if error != nil { Task { @MainActor in equippedIconID = previous } }
            }
        } else if let pr = style.prestige {                 // earn-only: show the goal
            showNotice("\(style.name): \(pr.goal), \(progress(pr))")
        }
    }

    /// Read which icon iOS currently has active (nil = the primary "classic").
    private func refreshEquippedIcon() {
        let active = UIApplication.shared.alternateIconName
        equippedIconID = AppIconStyles.all.first { $0.iconName == active }?.id ?? "classic"
    }

    // MARK: Node glyphs
    private func tappedGlyphs(_ set: GlyphSet) {
        if store.ownsGlyphs(set.id) {
            GlyphSets.equipped = set
            store.equipGlyphs(set.id)
        } else if store.cyberdeck.credits >= set.cost { pendingGlyphs = set }
        else {                                       // the swatch IS the preview; explain the gap
            showNotice("\(set.name): \(set.cost - store.cyberdeck.credits) CR short")
        }
    }
    private func purchaseAndEquipGlyphs(_ set: GlyphSet) {
        guard store.buyGlyphs(id: set.id, cost: set.cost) else { return }
        GlyphSets.equipped = set
        store.equipGlyphs(set.id)
        celebratePurchase($bought, "\(set.name) glyphs")
    }
    private func equipTrail(_ skin: TrailSkin) {
        TrailSkins.equipped = skin
        store.equipTrail(skin.id)
        if guided { withAnimation(.easeOut(duration: 0.3)) { guidedDone = true } }
    }
    private func purchaseAndEquipTrail(_ skin: TrailSkin) {
        guard store.buyTrail(id: skin.id, cost: skin.cost) else { return }
        equipTrail(skin)
        celebratePurchase($bought, "\(skin.name) trail")
    }
}

private struct TrailRow: View {
    let skin: TrailSkin
    let owned: Bool
    let equipped: Bool
    let affordable: Bool
    /// Prestige goal + progress — same contract as `PaletteRow`.
    var lockGoal: String? = nil
    var lockProgress: String? = nil
    let action: () -> Void

    private var locked: Bool { lockGoal != nil && !owned }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                trailPreview
                VStack(alignment: .leading, spacing: 2) {
                    Text(skin.name)
                        .font(.neonBody(15, .bold))
                        .foregroundStyle(NeonTheme.textPrimary)
                    Text(equipped ? "Equipped" : owned ? "Owned" : (lockGoal ?? "\(skin.cost.formatted()) CR"))
                        .font(.neonBody(12))
                        .foregroundStyle(equipped ? skin.color() : NeonTheme.textDim)
                }
                Spacer(minLength: 0)
                if equipped {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(skin.color())
                } else if owned {
                    NeonTag(text: "Equip", tint: NeonTheme.cyan)
                } else if locked {
                    LockChip(progress: lockProgress)
                } else {
                    NeonTag(text: "\(skin.cost.formatted()) CR", tint: affordable ? NeonTheme.gold : NeonTheme.textDim)
                }
            }
            .padding(14)
            .neonPanel(equipped ? skin.color() : NeonTheme.gridLineDim, lit: equipped)
        }
        .buttonStyle(TerminalButtonStyle())
        .disabled(equipped)              // locked/unaffordable rows still tap → goal/CR feedback
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(skin.name) trail")
        .accessibilityValue(equipped ? "Equipped" : owned ? "Owned, tap to equip"
                            : locked ? "Locked. \(lockGoal ?? ""), progress \(lockProgress ?? "")"
                                     : "Costs \(skin.cost) credits")
        .accessibilityAddTraits(equipped ? [.isButton, .isSelected] : .isButton)
    }

    // A clean mini "data stream": a fading beam through three nodes, in the skin's
    // own style — the same renderer the in-game trail uses.
    private var trailPreview: some View {
        Group {
            if skin.isOff {
                Image(systemName: "nosign")
                    .font(.system(size: 18))
                    .foregroundStyle(NeonTheme.textDim)
            } else {
                TrailSwatch(skin: skin)
            }
        }
        .frame(width: 58, height: 34, alignment: .center)
    }
}

/// Category tabs for the cosmetics shop (the catalog outgrew a single scroll).
private struct ShopTabs: View {
    @Binding var selected: CosmeticsView.Tab

    var body: some View {
        HStack(spacing: 8) {
            ForEach(CosmeticsView.Tab.allCases, id: \.self) { t in
                Button {
                    selected = t
                    AudioEngine.shared.play(.uiTap)
                } label: {
                    Text(t.rawValue.capitalized)
                        .font(.neonBody(12, .bold))
                        .foregroundStyle(selected == t ? NeonTheme.background : NeonTheme.textDim)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(CutCorner(8)
                            .fill(selected == t ? NeonTheme.cyan : Color.white.opacity(0.05)))
                        .overlay(CutCorner(8)
                            .stroke(selected == t ? NeonTheme.cyan : Color.white.opacity(0.12), lineWidth: 1))
                }
                .accessibilityAddTraits(selected == t ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

/// Shop row for an app-icon style. Earn-only (no CR price ever) — locked rows show
/// the transparent goal + progress; owned rows equip via `setAlternateIconName`.
private struct IconRow: View {
    let style: AppIconStyle
    let owned: Bool
    let equipped: Bool
    var lockGoal: String? = nil
    var lockProgress: String? = nil
    let action: () -> Void

    private var locked: Bool { lockGoal != nil && !owned }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                MiniIconPreview(gold: style.id == "monolith")
                VStack(alignment: .leading, spacing: 2) {
                    Text(style.name)
                        .font(.neonBody(15, .bold))
                        .foregroundStyle(NeonTheme.textPrimary)
                    Text(equipped ? "Equipped" : owned ? "Owned" : (lockGoal ?? "Owned"))
                        .font(.neonBody(12))
                        .foregroundStyle(equipped ? NeonTheme.cyan : NeonTheme.textDim)
                }
                Spacer(minLength: 0)
                if equipped {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(NeonTheme.cyan)
                } else if owned {
                    NeonTag(text: "Equip", tint: NeonTheme.cyan)
                } else {
                    LockChip(progress: lockProgress)
                }
            }
            .padding(14)
            .neonPanel(equipped ? NeonTheme.cyan : NeonTheme.gridLineDim, lit: equipped)
        }
        .buttonStyle(TerminalButtonStyle())
        .disabled(equipped)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(style.name) app icon")
        .accessibilityValue(equipped ? "Equipped" : owned ? "Owned, tap to equip"
                            : "Locked. \(lockGoal ?? ""), progress \(lockProgress ?? "")")
        .accessibilityAddTraits(equipped ? [.isButton, .isSelected] : .isButton)
    }
}

/// The app icon in the shop. The appiconset images can't be loaded by name, so
/// `scripts/makeicon.py` writes a small copy next to them.
private struct MiniIconPreview: View {
    let gold: Bool

    var body: some View {
        Image(gold ? "AppIconMonolithPreview" : "AppIconPreview")
            .resizable()
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1))
    }
}

/// Shop row for a node glyph set: the swatch shows the ACTUAL daemon / armored /
/// firewall glyphs in their in-game colors — the swatch is the preview.
private struct GlyphRow: View {
    let set: GlyphSet
    let owned: Bool
    let equipped: Bool
    let affordable: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                HStack(spacing: 7) {
                    GlyphMark(mark: set.standard, size: 15, color: NeonTheme.cyan)
                    GlyphMark(mark: set.armored, size: 15, color: NeonTheme.magenta)
                    GlyphMark(mark: set.firewall, size: 15, color: NeonTheme.danger)
                }
                .frame(width: 74, alignment: .center)
                VStack(alignment: .leading, spacing: 2) {
                    Text(set.name)
                        .font(.neonBody(15, .bold))
                        .foregroundStyle(NeonTheme.textPrimary)
                    Text(equipped ? "Equipped" : (owned ? "Owned" : "\(set.cost.formatted()) CR"))
                        .font(.neonBody(12))
                        .foregroundStyle(equipped ? NeonTheme.cyan : NeonTheme.textDim)
                }
                Spacer(minLength: 0)
                if equipped {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(NeonTheme.cyan)
                } else if owned {
                    NeonTag(text: "Equip", tint: NeonTheme.cyan)
                } else {
                    NeonTag(text: "\(set.cost.formatted()) CR", tint: affordable ? NeonTheme.gold : NeonTheme.textDim)
                }
            }
            .padding(14)
            .neonPanel(equipped ? NeonTheme.cyan : NeonTheme.gridLineDim, lit: equipped)
        }
        .buttonStyle(TerminalButtonStyle())
        .disabled(equipped)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(set.name) node glyphs")
        .accessibilityValue(equipped ? "Equipped" : owned ? "Owned, tap to equip"
                                                          : "Costs \(set.cost) credits")
        .accessibilityAddTraits(equipped ? [.isButton, .isSelected] : .isButton)
    }
}

/// Slim status strip above the cosmetics list: the live palette preview ("PREVIEW:
/// SUNSET DRIVE — NEED 240 MORE CR", with an END control) or a transient trail
/// notice. One line, honest and actionable — never a nag.
private struct PreviewStrip: View {
    let text: String
    let accent: Color
    let onEnd: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "eye.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(accent)
            Text(text)
                .font(.neonBody(12, .semibold))
                .foregroundStyle(NeonTheme.textPrimary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onEnd {
                Button(action: onEnd) {
                    Text("End")
                        .font(.neonBody(12, .bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(CutCorner(6).stroke(accent.opacity(0.6), lineWidth: 1))
                }
                .accessibilityLabel("End preview")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .neonPanel(accent, cut: 8)
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }
}

/// Trailing chip for a locked prestige cosmetic: a lock + the progress toward the
/// goal ("18/24★"). A transparent goal, deliberately styled unlike a price button.
private struct LockChip: View {
    let progress: String?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold))
            if let progress {
                Text(progress).font(.neonBody(12, .bold))
            }
        }
        .foregroundStyle(NeonTheme.gold.opacity(0.75))
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(CutCorner(8)
            .stroke(NeonTheme.gold.opacity(0.35), lineWidth: 1.5))
    }
}

/// Static preview of a trail skin: a left-to-right zig-zag beam with three nodes,
/// brightening toward the leading (right) end, drawn exactly like the live trail.
private struct TrailSwatch: View {
    let skin: TrailSkin

    var body: some View {
        Canvas { ctx, size in
            let c = skin.color()
            let pts = [
                CGPoint(x: 5, y: size.height * 0.72),
                CGPoint(x: size.width * 0.5, y: size.height * 0.28),
                CGPoint(x: size.width - 5, y: size.height * 0.6),
            ]
            // fade toward the trailing (left) end
            let fades: [CGFloat] = [0.5, 0.78, 1.0]
            func stroke(_ g: GraphicsContext, scale: CGFloat) {
                for i in 1..<pts.count {
                    var p = Path(); p.move(to: pts[i - 1]); p.addLine(to: pts[i])
                    let w = skin.lineWidth * (0.5 + 0.5 * fades[i]) * scale
                    g.stroke(p, with: .color(c.opacity(0.85 * Double(fades[i]))), style: skin.beamStyle(width: w))
                }
            }
            func nodes(_ g: GraphicsContext, scale: CGFloat) {
                for (i, p) in pts.enumerated() {
                    g.fill(skin.dotPath(at: p, size: skin.size * (0.7 + 0.3 * fades[i]) * scale),
                           with: .color(c.opacity(0.9 * Double(fades[i]))))
                }
            }
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: max(2, skin.lineWidth * 0.8)))
                stroke(l, scale: 1.4); nodes(l, scale: 1.3)
            }
            stroke(ctx, scale: 1.0); nodes(ctx, scale: 1.0)
        }
    }
}

private struct PaletteRow: View {
    let palette: Palette
    let owned: Bool
    let equipped: Bool
    let affordable: Bool
    /// Prestige goal + progress ("EARN 24★ IN CAMPAIGN", "18/24★") — non-nil while
    /// an earn-only item is still locked. A transparent goal, never a price.
    var lockGoal: String? = nil
    var lockProgress: String? = nil
    let action: () -> Void

    private var locked: Bool { lockGoal != nil && !owned }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                // Swatch preview.
                HStack(spacing: 4) {
                    swatch(palette.primary)
                    swatch(palette.secondary)
                    swatch(palette.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(palette.name)
                        .font(.neonBody(15, .bold))
                        .foregroundStyle(NeonTheme.textPrimary)
                    Text(equipped ? "Equipped" : owned ? "Owned" : (lockGoal ?? "\(palette.cost.formatted()) CR"))
                        .font(.neonBody(12))
                        .foregroundStyle(equipped ? palette.primary : NeonTheme.textDim)
                }
                Spacer(minLength: 0)
                trailing
            }
            .padding(14)
            .neonPanel(equipped ? palette.primary : NeonTheme.gridLineDim, lit: equipped)
        }
        .buttonStyle(TerminalButtonStyle())
        .disabled(equipped)              // everything else is tappable: equip, buy, or PREVIEW
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(palette.name) palette")
        .accessibilityValue(equipped ? "Equipped" : owned ? "Owned, tap to equip"
                            : locked ? "Locked. \(lockGoal ?? ""), progress \(lockProgress ?? ""). Tap to preview"
                                     : "Costs \(palette.cost) credits. Tap to preview")
        .accessibilityAddTraits(equipped ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var trailing: some View {
        if equipped {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.primary)
        } else if owned {
            NeonTag(text: "Equip", tint: NeonTheme.cyan)
        } else if locked {
            LockChip(progress: lockProgress)
        } else {
            NeonTag(text: "\(palette.cost.formatted()) CR", tint: affordable ? NeonTheme.gold : NeonTheme.textDim)
        }
    }

    private func swatch(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color)
            .frame(width: 16, height: 28)
            .neonGlow(color, radius: 3)
    }
}

// MARK: - Campaign level select

struct CampaignView: View {
    @Bindable var store: GameStore
    let onPlay: (DataCore) -> Void
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ScreenHeader("Campaign") {
                Text("\(store.campaignProgress)/\(Campaign.count)")
                    .font(.neonBody(16, .bold))
                    .foregroundStyle(NeonTheme.gold)
            }

            ScrollView {
                VStack(spacing: 20) {
                    ForEach(Campaign.chapters) { chapter in
                        let chapterCores = Campaign.cores(inChapter: chapter.id)
                        VStack(spacing: 10) {
                            ChapterHeader(chapter: chapter,
                                          locked: !chapterCores.contains { store.isUnlocked($0) },
                                          cleared: chapterCores.allSatisfy { store.isCleared($0) })
                            ForEach(chapterCores) { core in
                                CoreRow(core: core,
                                        cleared: store.isCleared(core),
                                        unlocked: store.isUnlocked(core),
                                        best: store.bestScore(for: core),
                                        stars: store.stars(for: core),
                                        action: { if store.isUnlocked(core) { onPlay(core) } })
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(24)
    }
}

/// Chapter divider on the level select — title + flavour, dimmed while locked.
private struct ChapterHeader: View {
    let chapter: Chapter
    let locked: Bool
    let cleared: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text("Chapter \(chapter.id)")
                    .font(.neonBody(12, .heavy))
                    .foregroundStyle(locked ? NeonTheme.textDim : NeonTheme.cyan)
                if cleared {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 11)).foregroundStyle(NeonTheme.gold)
                } else if locked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10)).foregroundStyle(NeonTheme.textDim)
                }
                Spacer()
            }
            Text(chapter.title)
                .font(.neonTitle(17))
                .foregroundStyle(locked ? NeonTheme.textDim : NeonTheme.textPrimary)
            Text(chapter.tagline)
                .font(.neonBody(12))
                .foregroundStyle(NeonTheme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Chapter \(chapter.id), \(chapter.title). \(chapter.tagline)"
                            + (cleared ? " Cleared." : locked ? " Locked." : ""))
    }
}

private struct CoreRow: View {
    let core: DataCore
    let cleared: Bool
    let unlocked: Bool
    /// Best score ever decoded on this core (0 = none) — the replay hook.
    var best: Int = 0
    /// Best star rating (0–3) — the mastery/replay layer.
    var stars: Int = 0
    let action: () -> Void

    private var accent: Color {
        core.isBoss && unlocked && !cleared ? NeonTheme.magenta
        : cleared ? NeonTheme.gold : (unlocked ? NeonTheme.cyan : NeonTheme.textDim)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(accent, lineWidth: 1.5).frame(width: 30, height: 30)
                    if cleared {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(accent)
                    } else if unlocked {
                        Text("\(core.id)").font(.neonBody(13, .bold)).foregroundStyle(accent)
                    } else {
                        Image(systemName: "lock.fill").font(.system(size: 12)).foregroundStyle(accent)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if core.isBoss {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(cleared ? NeonTheme.gold : accent)
                        }
                        Text(core.name)
                            .font(.neonBody(15, .bold))
                            .foregroundStyle(unlocked ? NeonTheme.textPrimary : NeonTheme.textDim)
                    }
                    Text("Target \(core.targetScore.formatted()) in \(Int(core.timeBudget))s"
                         + (best > 0 ? ", best \(best.formatted())" : ""))
                        .font(.neonBody(12))
                        .foregroundStyle(NeonTheme.textDim)
                    if cleared {
                        HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { i in
                                Image(systemName: i < stars ? "star.fill" : "star")
                                    .font(.system(size: 10))
                                    .foregroundStyle(i < stars ? NeonTheme.gold : NeonTheme.textDim.opacity(0.5))
                            }
                        }
                        .padding(.top, 1)
                    }
                }
                Spacer()
                if unlocked && !cleared {
                    Image(systemName: "play.fill").foregroundStyle(NeonTheme.cyan)
                } else if cleared {
                    Image(systemName: "arrow.clockwise").font(.system(size: 12)).foregroundStyle(NeonTheme.textDim)
                }
            }
            .padding(14)
            .neonPanel(accent, lit: unlocked && !cleared)
        }
        .buttonStyle(TerminalButtonStyle())
        .disabled(!unlocked)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Core \(core.id), \(core.name)")
        .accessibilityValue(cleared ? "Cleared\(best > 0 ? ", best \(best.formatted())" : ""). Target \(core.targetScore), \(Int(core.timeBudget)) seconds. Tap to replay."
                            : unlocked ? "Target \(core.targetScore), \(Int(core.timeBudget)) seconds. Tap to play."
                                       : "Locked. Clear the previous core to unlock.")
        .accessibilityAddTraits(cleared ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Run modifiers (endless depth)

/// Pick optional Endless challenges. Each makes the run harder and multiplies the Credits
/// earned (never the leaderboard score — that stays fair). The choice persists.
struct EndlessView: View {
    @Bindable var store: GameStore
    let onPlay: () -> Void
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ScreenHeader("Endless") {
                Text(String(format: "×%.2f CR", store.runCreditMultiplier))
                    .font(.neonBody(16, .bold))
                    .foregroundStyle(NeonTheme.gold)
            }
            Text("Tap daemons until your RAM runs out. Modifiers make a run harder and pay more Credits. Your score counts the same.")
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

            NeonCTA(title: "Jack in", detail: store.highScores.first.map { "Best \($0.score.formatted())" }, action: onPlay)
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
                        statBox("Campaign cores", "\(campaignProgress)/\(campaignTotal)", NeonTheme.gold)
                    }

                    Text("Endless").font(.neonTitle(18)).foregroundStyle(NeonTheme.textPrimary).padding(.top, 8)
                    if scores.isEmpty {
                        Text("Your five best Endless runs will show up here.")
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
                                  NeonTheme.current = Palettes.byID(store.equippedPaletteID)
                                  TrailSkins.equipped = TrailSkins.byID(store.equippedTrailID)
                                  GlyphSets.equipped = GlyphSets.byID(store.equippedGlyphID)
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

/// A labelled ON/OFF preference toggle (tap to flip).
/// One track of the soundtrack: listen to it on the left, on or off on the right.
private struct TrackRow: View {
    let track: MusicSector
    let isOn: Bool
    let isPlaying: Bool
    let onListen: () -> Void
    let onToggle: () -> Void

    private var about: String {
        switch track {
        case .skyline:  return "Night drive along the coast"
        case .undertow: return "Electro funk in the side streets"
        case .kernel:   return "The chase"
        case .warden:   return "Slow and huge, plays for every boss"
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

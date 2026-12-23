import SwiftUI

/// The Loadout: everything you can wear, on a board that plays while you choose. A tap on a
/// card tries it on at once, owned or not; the button under it equips, buys or tells the goal.
struct LoadoutView: View {
    let store: GameStore
    /// Part of the first tour: says what this screen is for, and leads back to the menu.
    var guided = false
    var onGuidedDone: () -> Void = {}
    let onBack: () -> Void

    @State private var room = LoadoutRoom()
    @State private var slot = LoadoutSlot.line
    /// What the board wears now. Only what is equipped survives leaving the screen.
    @State private var worn: [LoadoutSlot: LoadoutItem] = [:]
    @State private var pending: LoadoutItem?
    @State private var bought: String?
    @State private var hasTried = false
    /// iOS keeps the app icon, and changes it when it likes. Counts up to read it again.
    @State private var iconChanges = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private static func equipped(_ slot: LoadoutSlot, _ store: GameStore) -> LoadoutItem {
        let items = LoadoutItem.items(slot)
        return items.first { $0.isEquipped(in: store) } ?? items[0]
    }

    private var item: LoadoutItem { worn[slot] ?? Self.equipped(slot, store) }

    var body: some View {
        ZStack {
            LoadoutStage(room: room, calm: reduceMotion, paused: scenePhase == .background)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            controls.playColumn()
            Group {
                if let pending {
                    ConfirmDialog(title: "Confirm purchase",
                                  message: "\(pending.fullName)\n\(pending.cost.formatted()) CR",
                                  confirmLabel: "Buy and equip",
                                  onConfirm: { buy(pending) },
                                  onCancel: { self.pending = nil })
                }
                if let bought { PurchaseFlash(name: bought) }
            }
            .playColumn()
        }
        .onAppear(perform: dress)
        .onDisappear { LoadoutItem.applyEquipped(from: store) }     // leaving takes off what was only tried on
    }

    private var controls: some View {
        let _ = iconChanges
        return VStack(spacing: 10) {
            ScreenHeader("Loadout") { CreditsLabel(credits: store.cyberdeck.credits) }
                .padding(.horizontal, 20)
            if guided {
                GuidedHint(icon: "hand.tap.fill",
                           text: hasTried ? "Looks never change the rules. Buy them with Credits, or earn them by playing."
                                          : "Tap a look to see it on the board.",
                           done: hasTried, actionLabel: hasTried ? "Done" : nil, action: onGuidedDone)
                    .padding(.horizontal, 20)
            }
            stageRoom
            tabs.padding(.horizontal, 20)
            shelf
            facts.padding(.horizontal, 20)
            HStack(spacing: 10) {
                TerminalButton(title: "Back", color: NeonTheme.textDim, action: onBack)
                action
            }
            .frame(minHeight: 50)
            .padding(.horizontal, 20)
        }
        .padding(.vertical, 12)
        .onPreferenceChange(StagePropKey.self) { found in
            MainActor.assumeIsolated { room.scene.props = found }
        }
    }

    /// The part of the screen that is left for the board. Touches fall through to it.
    private var stageRoom: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .global)
            Color.clear
                .onAppear { place(frame) }
                .onChange(of: frame) { _, now in place(now) }
        }
        .frame(minHeight: 120)
        .allowsHitTesting(false)
    }

    private func place(_ frame: CGRect) {
        guard frame.height > 0 else { return }
        room.scene.layout = BreachLayout(room: frame.insetBy(dx: 12, dy: 2), in: UIScreen.main.bounds.size)
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            ForEach(LoadoutSlot.allCases) { item in
                Button {
                    AudioEngine.shared.play(.uiTap)
                    slot = item
                } label: {
                    Text(item.rawValue)
                        .font(.neonBody(13, .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(slot == item ? NeonTheme.background : NeonTheme.textPrimary)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(CutCorner(8).fill(slot == item ? NeonTheme.cyan : NeonTheme.background.opacity(0.7)))
                        .overlay(CutCorner(8).stroke(NeonTheme.cyan.opacity(slot == item ? 1 : 0.35), lineWidth: 1))
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(TerminalButtonStyle())
                .accessibilityAddTraits(slot == item ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    // MARK: Shelf

    private var shelf: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(LoadoutItem.items(slot)) { item in
                        Button { tryOn(item) } label: { card(item) }
                            .buttonStyle(TerminalButtonStyle())
                            .id(item.id)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .background {
                GeometryReader { geo in
                    let sides = geo.frame(in: .global)
                    Color.clear
                        .onAppear { room.scene.propBounds = sides.minX...max(sides.minX, sides.maxX) }
                        .onChange(of: sides) { _, now in room.scene.propBounds = now.minX...max(now.minX, now.maxX) }
                }
            }
            .onAppear { reader.scrollTo(item.id, anchor: .center) }
            .onChange(of: slot) { _, _ in reader.scrollTo(item.id, anchor: .center) }
            .onChange(of: item) { _, now in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { reader.scrollTo(now.id, anchor: .center) }
            }
        }
        .frame(height: 122)
    }

    private func card(_ look: LoadoutItem) -> some View {
        let isOn = look == item, owned = look.isOwned(in: store)
        return VStack(spacing: 2) {
            Group {
                if case let .icon(style) = look {
                    AppIconPicture(style: style).padding(8)
                } else if let sample = look.sample {
                    Spot(id: look.id, kind: sample, alpha: owned ? 1 : 0.8)
                }
            }
            .frame(width: 66, height: 66)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) {
                if !owned {
                    Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(NeonTheme.gold)
                        .padding(7)
                }
            }
            Text(look.name).font(.neonBody(12, .bold)).foregroundStyle(NeonTheme.textPrimary)
            Text(state(look)).font(.neonBody(11, .semibold))
                .foregroundStyle(look.isEquipped(in: store) ? NeonTheme.cyan : owned ? NeonTheme.textDim : NeonTheme.gold)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .frame(width: 108, height: 116)
        .background {
            // Open at the top: the sample floats on the stage behind this card.
            ZStack {
                LinearGradient(stops: [.init(color: NeonTheme.background.opacity(0.10), location: 0.35),
                                       .init(color: NeonTheme.background.opacity(0.85), location: 0.65)],
                               startPoint: .top, endPoint: .bottom)
                if isOn { NeonTheme.cyan.opacity(0.10) }
            }
            .clipShape(CutCorner(12))
        }
        .overlay(CutCorner(12).stroke(NeonTheme.cyan.opacity(isOn ? 1 : 0.28), lineWidth: isOn ? 2 : 1))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(look.fullName)
        .accessibilityValue(spoken(look))
        .accessibilityHint(look.text)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private func state(_ look: LoadoutItem) -> String {
        if look.isEquipped(in: store) { return "Equipped" }
        if look.isOwned(in: store) { return "Yours" }
        return look.prestige.map { $0.progressLabel(store.feats) } ?? "\(look.cost.formatted()) CR"
    }

    private func spoken(_ look: LoadoutItem) -> String {
        guard !look.isOwned(in: store) else { return state(look) }
        return look.prestige.map { "Locked. \($0.goal), \($0.progressLabel(store.feats))" } ?? "Costs \(look.cost) credits"
    }

    // MARK: The chosen one

    private var facts: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.name).font(.neonTitle(20)).foregroundStyle(NeonTheme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(item.text).font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.85)
        }
        .shadow(color: NeonTheme.background, radius: 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var action: some View {
        let short = item.cost - store.cyberdeck.credits
        if item.isEquipped(in: store) {
            note("Equipped", NeonTheme.cyan)
        } else if item.isOwned(in: store) {
            LoadoutButton(title: "Equip", detail: nil, tint: NeonTheme.cyan) {
                AudioEngine.shared.play(.install)
                equip(item)
            }
        } else if let goal = item.prestige {
            let progress = goal.progress(store.feats)
            note(goal.goal, NeonTheme.gold, detail: progress.goal > 1 ? goal.progressLabel(store.feats) : nil,
                 fraction: Double(progress.now) / Double(max(1, progress.goal)))
        } else if short > 0 {
            note("\(short.formatted()) CR short", NeonTheme.gold, fraction: Double(store.cyberdeck.credits) / Double(item.cost))
        } else {
            LoadoutButton(title: "Buy", detail: "\(item.cost.formatted()) CR", tint: NeonTheme.gold) {
                AudioEngine.shared.play(.uiTap)
                pending = item
            }
        }
    }

    /// Says how things stand where the button would be. Not a button.
    private func note(_ text: String, _ tint: Color, detail: String? = nil, fraction: Double? = nil) -> some View {
        HStack(spacing: 8) {
            Text(text).lineLimit(2).minimumScaleFactor(0.8)      // a goal takes two lines on a small phone
            Spacer(minLength: 4)
            if let detail { Text(detail).foregroundStyle(tint).layoutPriority(1) }
        }
        .font(.neonBody(14, .bold))
        .foregroundStyle(fraction == nil ? tint : NeonTheme.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 48)
        .overlay(alignment: .bottomLeading) {
            if let fraction {
                GeometryReader { geo in
                    tint.frame(width: geo.size.width * max(0, min(1, fraction)), height: 4).offset(y: geo.size.height - 4)
                }
            }
        }
        .background(CutCorner(10).fill(NeonTheme.background.opacity(0.8)))
        .clipShape(CutCorner(10))
        .overlay(CutCorner(10).stroke(tint.opacity(0.4), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    // MARK: Doing

    private func tryOn(_ look: LoadoutItem) {
        AudioEngine.shared.play(.uiTap)
        worn[look.slot] = look
        dress()
        room.greet(look.slot)
        if guided { withAnimation(.easeOut(duration: 0.3)) { hasTried = true } }
    }

    /// Puts everything that is being worn on the board, and the palette on the whole screen.
    private func dress() {
        for slot in LoadoutSlot.allCases where worn[slot] == nil { worn[slot] = Self.equipped(slot, store) }
        var look = Wear.equipped(), palette = NeonTheme.current, line = TrailSkins.equipped
        for item in worn.values {
            switch item {
            case let .line(x): look.line = x.style; line = x
            case let .daemons(x): look.set = x.style
            case let .core(x): look.core = x.look
            case let .palette(x): palette = x
            case .icon: break
            }
        }
        NeonTheme.current = palette
        room.wear(look, palette, line)
    }

    private func equip(_ look: LoadoutItem) {
        look.equip(in: store) { iconChanges += 1 }
        dress()                     // other shelves may still be trying something on
        room.celebrate()
    }

    private func buy(_ look: LoadoutItem) {
        pending = nil
        guard look.buy(in: store) else { return }
        equip(look)
        celebratePurchase($bought, look.fullName)
    }
}

/// The bright action, as tall as the Back button beside it.
private struct LoadoutButton: View {
    let title: String
    let detail: String?
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.neonTitle(19))
                Spacer(minLength: 4)
                if let detail { Text(detail).font(.neonBody(15, .bold)) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color(red: 0.01, green: 0.02, blue: 0.05))
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(CutCorner(10).fill(tint))
            .shadow(color: tint.opacity(0.5), radius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The appiconset images can't be loaded by name, so `scripts/makeicon.py` writes a small
/// copy next to them.
struct AppIconPicture: View {
    let style: AppIconStyle

    var body: some View {
        Image("\(style.iconName ?? "AppIcon")Preview")
            .resizable()
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1))
    }
}

// MARK: - The end of a run

/// A look you just earned, alive, with the button to wear it right away.
struct UnlockedLook: View {
    let item: LoadoutItem
    let onEquip: (LoadoutItem) -> Void
    @State private var isOn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LookRow(item: item, overline: "Unlocked", title: item.fullName, text: item.text, tint: NeonTheme.gold, reduceMotion: reduceMotion) {
            Button {
                guard !isOn else { return }
                isOn = true
                AudioEngine.shared.play(.install)
                Haptics().success()
                onEquip(item)
            } label: {
                NeonTag(text: isOn ? "On" : "Put it on", tint: NeonTheme.gold, filled: !isOn)
                    .fixedSize()
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TerminalButtonStyle())
            .accessibilityLabel(isOn ? "\(item.fullName) equipped" : "Put on \(item.fullName)")
        }
    }
}

/// Everything a run or a job earned. Two fit; the rest waits in the Loadout.
struct UnlockedLooks: View {
    let items: [LoadoutItem]
    let onEquip: (LoadoutItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items.prefix(2)) { UnlockedLook(item: $0, onEquip: onEquip) }
            if items.count > 2 {
                Text("And \(items.count - 2) more in Loadout").font(.neonBody(13)).foregroundStyle(NeonTheme.textDim)
            }
        }
    }
}

/// What the next depth brings. A goal, not a nag: one quiet line.
struct NextLookRow: View {
    let next: NextLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LookRow(item: next.item, overline: "Next look", title: next.item.fullName,
                text: "Reach layer \(next.layer). Your best is \(next.best).", tint: NeonTheme.cyan, reduceMotion: reduceMotion) { EmptyView() }
    }
}

private struct LookRow<Trailing: View>: View {
    let item: LoadoutItem
    let overline: String
    let title: String
    let text: String
    let tint: Color
    let reduceMotion: Bool
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if case let .icon(style) = item {
                    AppIconPicture(style: style).padding(6)
                } else {
                    LookSample(item: item, calm: reduceMotion)
                }
            }
            .frame(width: 74, height: 64)        // or a name like "Police tape line" is cut on a small phone
            .clipShape(CutCorner(10))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(overline).font(.neonBody(12, .semibold)).foregroundStyle(tint)
                Text(title).font(.neonBody(15, .bold)).foregroundStyle(NeonTheme.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(text).font(.neonBody(12)).foregroundStyle(NeonTheme.textPrimary.opacity(0.75))
                    .lineLimit(3).minimumScaleFactor(0.8)
            }
            .fixedSize(horizontal: false, vertical: true)       // or the spacer of the page takes its height
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            trailing
        }
        .padding(8)
        .neonPanel(tint, lit: false)
    }
}

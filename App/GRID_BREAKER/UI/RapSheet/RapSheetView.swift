import GameKit
import SwiftUI

/// The achievements: what the corps have on you, what they pay for you, and what is still open.
struct RapSheetView: View {
    let store: GameStore
    let onBack: () -> Void
    /// The sheet as it was when the page opened, so that what is new can be pointed out.
    @State private var unread: Set<String>
    @State private var bounty: Int
    @State private var open: Charge?
    @State private var poster: Image?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(store: GameStore, onBack: @escaping () -> Void) {
        self.store = store
        self.onBack = onBack
        let sheet = store.rapSheet
        _unread = State(initialValue: sheet.unread)
        // The new charges are counted while you watch.
        _bounty = State(initialValue: Charge.all.filter { sheet.isFiled($0) && !sheet.unread.contains($0.id) }.reduce(0) { $0 + $1.bounty })
    }

    private var sheet: RapSheet { store.rapSheet }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 3)

    var body: some View {
        VStack(spacing: 14) {
            ScreenHeader("Rap sheet", tint: NeonTheme.gold) {
                Text("\(sheet.count)/\(Charge.all.count)").font(.neonTitle(20)).foregroundStyle(NeonTheme.gold)
                    .accessibilityLabel("\(sheet.count) of \(Charge.all.count) achievements")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    threat
                    leads
                    ForEach(Charge.Chapter.allCases) { chapter($0) }
                    levels
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 10) {
                TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
                if GameCenterService.shared.isAuthenticated {
                    TerminalButton(title: "Game Center", color: NeonTheme.cyan, wide: true) {
                        GKAccessPoint.shared.trigger(state: .achievements) {}
                    }
                }
                if let poster {
                    ShareLink(item: poster, preview: SharePreview("Wanted: \(sheet.threat.name)", image: poster)) {
                        TerminalButtonLabel(title: "Share", color: NeonTheme.gold, wide: true)
                    }
                    .accessibilityLabel("Share your wanted poster")
                }
            }
        }
        .padding(20)
        .overlay {
            if let open {
                ChargeCard(charge: open, sheet: sheet) { self.open = nil }.transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: open)
        .task {
            RapDesk.shared.markRead()
            poster = WantedPoster.picture(of: sheet)
            guard bounty != sheet.bounty else { return }
            try? await Task.sleep(for: .seconds(0.45))
            AudioEngine.shared.play(.count, step: 2)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { bounty = sheet.bounty }
        }
    }

    // MARK: The top of the file

    private var threat: some View {
        let now = Threat.at(bounty), next = now.next
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Threat level \(now.level)").font(.neonBody(13, .semibold)).foregroundStyle(NeonTheme.textDim)
                    Text(now.name).font(.neonTitle(27)).foregroundStyle(NeonTheme.textPrimary)
                        .shadow(color: NeonTheme.gold, radius: 12)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Bounty").font(.neonBody(13, .semibold)).foregroundStyle(NeonTheme.textDim)
                    Text(bounty, format: .number).font(.neonTitle(27)).monospacedDigit().foregroundStyle(NeonTheme.gold)
                        .contentTransition(.numericText(value: Double(bounty)))
                }
                .fixedSize()
            }
            if let next {
                ZStack {
                    SlantBar().fill(.white.opacity(0.1))
                    SlantBar(fraction: Double(bounty - now.bounty) / Double(next.bounty - now.bounty)).fill(NeonTheme.gold)
                        .shadow(color: NeonTheme.gold.opacity(0.7), radius: 6)
                }
                .frame(height: 9)
                Text("\((next.bounty - bounty).formatted()) more makes you \(next == Threat.all.last ? "" : "a ")\(next.name.lowercased())\(reward(next).map { ". That brings \($0)" } ?? "").")
                    .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            } else if sheet.count < Charge.all.count {
                Text("\(Charge.all.count - sheet.count) charges they still can't prove.")
                    .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
            } else {
                Text("Every charge in the book. There is nothing left to file.")
                    .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
            }
        }
        .padding(16)
        .neonPanel(NeonTheme.gold, lit: true, cut: 16)
        .accessibilityElement(children: .combine)
    }

    private func reward(_ threat: Threat) -> String? {
        LoadoutItem.all.first { $0.prestige == .threat(threat.level) }.map { "the \($0.fullName)" }
    }

    /// What you are closest to, so the page always answers "what now".
    @ViewBuilder private var leads: some View {
        let near = sheet.nearest(3)
        let list = near.isEmpty ? sheet.suggestion.map { [$0] } ?? [] : near
        if !list.isEmpty {
            title(near.isEmpty ? "Start here" : "Almost there")
            ForEach(list) { charge in
                Button { show(charge) } label: { LeadRow(charge: charge, sheet: sheet) }.buttonStyle(TerminalButtonStyle())
            }
        }
    }

    private func title(_ text: String, _ detail: String = "") -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.neonTitle(18)).foregroundStyle(NeonTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text(detail).font(.neonBody(13, .semibold)).foregroundStyle(NeonTheme.textDim)
        }
        .padding(.top, 8)
    }

    // MARK: The charges

    @ViewBuilder private func chapter(_ chapter: Charge.Chapter) -> some View {
        let charges = Charge.all.filter { $0.chapter == chapter }
        title(chapter.rawValue, "\(charges.filter(sheet.isFiled).count)/\(charges.count)")
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(charges) { charge in
                Button { show(charge) } label: { cell(charge) }.buttonStyle(TerminalButtonStyle())
            }
        }
    }

    private func cell(_ charge: Charge) -> some View {
        let isFiled = sheet.isFiled(charge)
        return VStack(spacing: 6) {
            ChargeBadge(charge: charge, isFiled: isFiled, fraction: charge.counts && !charge.isSealed ? sheet.fraction(charge) : 0)
                .frame(maxWidth: 88)
                .shadow(color: isFiled ? NeonTheme.gold.opacity(0.35) : .clear, radius: 10)
                .overlay(alignment: .topTrailing) {
                    if unread.contains(charge.id) {
                        Text("New").font(.neonBody(11, .bold)).foregroundStyle(NeonTheme.background)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(CutCorner(4).fill(NeonTheme.gold))
                    }
                }
            Text(charge.isSealed && !isFiled ? "Sealed" : charge.title)
                .font(.neonBody(12, .semibold))
                .foregroundStyle(isFiled ? NeonTheme.textPrimary : NeonTheme.textDim)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(charge, isFiled))
        .accessibilityAddTraits(.isButton)
    }

    private func spoken(_ charge: Charge, _ isFiled: Bool) -> String {
        if isFiled { return "\(charge.title), earned" }
        if charge.isSealed { return "Sealed achievement" }
        return "\(charge.title). \(charge.text)" + (charge.counts ? " \(sheet.progress(charge)) of \(charge.goal)" : "")
    }

    private func show(_ charge: Charge) {
        AudioEngine.shared.play(.uiTap)
        open = charge
    }

    // MARK: The ladder

    @ViewBuilder private var levels: some View {
        title("Threat levels")
        VStack(spacing: 8) {
            ForEach(Threat.all) { level in
                let isReached = sheet.bounty >= level.bounty
                HStack(spacing: 12) {
                    Text("\(level.level)").font(.neonTitle(20)).foregroundStyle(isReached ? NeonTheme.gold : NeonTheme.textDim)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(level.name).font(.neonBody(15, .bold)).foregroundStyle(NeonTheme.textPrimary)
                        if let look = LoadoutItem.all.first(where: { $0.prestige == .threat(level.level) }) {
                            Text("Brings \(look.fullName)").font(.neonBody(12)).foregroundStyle(NeonTheme.textDim)
                        }
                    }
                    Spacer(minLength: 0)
                    Text(level.bounty.formatted()).font(.neonBody(14, .bold)).foregroundStyle(isReached ? NeonTheme.gold : NeonTheme.textDim)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .neonPanel(isReached ? NeonTheme.gold : NeonTheme.gridLineDim, lit: level == sheet.threat)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct LeadRow: View {
    let charge: Charge
    let sheet: RapSheet

    var body: some View {
        HStack(spacing: 12) {
            ChargeBadge(charge: charge, isFiled: false, fraction: sheet.fraction(charge)).frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(charge.title).font(.neonBody(15, .bold)).foregroundStyle(NeonTheme.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(charge.text).font(.neonBody(12)).foregroundStyle(NeonTheme.textPrimary.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if charge.counts {
                Text("\(sheet.progress(charge).formatted())/\(charge.goal.formatted())")
                    .font(.neonBody(13, .bold)).foregroundStyle(NeonTheme.cyan).fixedSize()
            }
        }
        .padding(10)
        .neonPanel()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// One charge up close. The badge turns a little with your finger.
private struct ChargeCard: View {
    let charge: Charge
    let sheet: RapSheet
    let onClose: () -> Void
    @State private var tilt = CGSize.zero
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFiled: Bool { sheet.isFiled(charge) }
    private var isHidden: Bool { charge.isSealed && !isFiled }

    var body: some View {
        VStack(spacing: 12) {
            ChargeBadge(charge: charge, isFiled: isFiled, fraction: charge.counts && !isHidden ? sheet.fraction(charge) : 0)
                .frame(width: 210, height: 210)
                .shadow(color: isFiled ? NeonTheme.gold.opacity(0.5) : .clear, radius: 26)
                .rotation3DEffect(.degrees(tilt.width / 6), axis: (0, 1, 0))
                .rotation3DEffect(.degrees(-tilt.height / 6), axis: (1, 0, 0))
                .scaleEffect(landed || reduceMotion ? 1 : 0.7)
                .gesture(DragGesture()
                    .onChanged { if !reduceMotion { tilt = CGSize(width: max(-150, min(150, $0.translation.width)), height: max(-150, min(150, $0.translation.height))) } }
                    .onEnded { _ in withAnimation(.spring(response: 0.5, dampingFraction: 0.5)) { tilt = .zero } })
            Text(isHidden ? "Sealed" : charge.title)
                .font(.neonTitle(25)).foregroundStyle(NeonTheme.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.7)
            Text(isHidden ? charge.clue ?? "" : charge.text)
                .font(.neonBody(15)).foregroundStyle(NeonTheme.textPrimary.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if charge.counts, !isFiled, !isHidden {
                VStack(spacing: 6) {
                    ZStack {
                        SlantBar().fill(.white.opacity(0.1))
                        SlantBar(fraction: sheet.fraction(charge)).fill(NeonTheme.cyan)
                    }
                    .frame(height: 9)
                    Text("\(sheet.progress(charge).formatted()) of \(charge.goal.formatted())")
                        .font(.neonBody(13, .bold)).foregroundStyle(NeonTheme.cyan)
                }
                .padding(.horizontal, 20)
            }
            HStack {
                Text(charge.severity.title).foregroundStyle(NeonTheme.textDim)
                Spacer()
                Text("Bounty +\(charge.bounty.formatted())").foregroundStyle(NeonTheme.gold)
            }
            .font(.neonBody(14, .bold))
            .padding(.top, 4)
            if let date = sheet.filed[charge.id] {
                Text("Filed \(date.formatted(.dateTime.day().month(.wide).year()))")
                    .font(.neonBody(13)).foregroundStyle(NeonTheme.textDim)
            }
            TerminalButton(title: "Close", color: NeonTheme.cyan, wide: true, action: onClose)
        }
        .padding(20)
        .neonPanel(isFiled ? NeonTheme.gold : NeonTheme.cyan, lit: true, cut: 18)
        .background(CutCorner(18).fill(NeonTheme.background))
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { NeonTheme.background.opacity(0.82).padding(-80).onTapGesture(perform: onClose).accessibilityHidden(true) }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
        .onAppear { withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { landed = true } }
    }
}

/// The picture you share: your own wanted poster.
private struct WantedPoster: View {
    let sheet: RapSheet

    @MainActor static func picture(of sheet: RapSheet) -> Image? {
        let renderer = ImageRenderer(content: WantedPoster(sheet: sheet).environment(\.colorScheme, .dark))
        renderer.scale = 3
        return renderer.uiImage.map(Image.init(uiImage:))
    }

    /// The heaviest charges first.
    private var worst: [Charge] {
        Charge.all.filter(sheet.isFiled).sorted { $0.severity > $1.severity }.prefix(4).map { $0 }
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("WANTED").font(.neonTitle(72)).foregroundStyle(NeonTheme.gold).neonGlow(NeonTheme.gold, radius: 10)
            Text(sheet.threat.name).font(.neonTitle(28)).foregroundStyle(NeonTheme.textPrimary)
            Image("ShareIcon").resizable().frame(width: 150, height: 150)
                .clipShape(CutCorner(22))
                .overlay(CutCorner(22).stroke(NeonTheme.gold, lineWidth: 2))
            VStack(spacing: 0) {
                Text("Bounty").font(.neonBody(14, .semibold)).foregroundStyle(NeonTheme.textDim)
                Text(sheet.bounty.formatted()).font(.neonTitle(44)).foregroundStyle(NeonTheme.gold)
            }
            if !worst.isEmpty {
                HStack(spacing: 10) {
                    ForEach(worst) { ChargeBadge(charge: $0, isFiled: true).frame(width: 66, height: 66) }
                }
            }
            Text("\(sheet.count) of \(Charge.all.count) charges, deepest layer \(sheet[.layer])")
                .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
            Text("GRID_BREAKER").font(.neonTitle(18)).foregroundStyle(NeonTheme.cyan)
        }
        .padding(.vertical, 26)
        .frame(width: 360, height: 640)
        .background(NeonTheme.background)
        .overlay(Rectangle().stroke(NeonTheme.gold, lineWidth: 3).padding(10))
    }
}

import SwiftUI

/// Where charges come in: from a run, from a shop, from an older save or from Game Center. Puts them in the
/// save, passes a copy on to Game Center, and shows what is new. It decides nothing: that is `RapSheet`.
@MainActor
@Observable
final class RapDesk {
    static let shared = RapDesk()
    private init() {}

    /// What the banner shows right now. More than one when a lot came in at once.
    private(set) var banner: [Charge] = []

    @ObservationIgnored private var store: GameStore?
    @ObservationIgnored private var waiting: [Charge] = []
    @ObservationIgnored private var showing: Task<Void, Never>?
    /// Filed since the run began, for its recap.
    @ObservationIgnored private var caught: [Charge] = []

    var sheet: RapSheet { store?.rapSheet ?? RapSheet() }

    /// What the save already earned is old news: it waits on the sheet, marked as new, without a banner.
    func open(_ store: GameStore) {
        self.store = store
        _ = store.updateSheet()
    }

    // MARK: Runs

    func beginRun() { caught = [] }

    /// Charges filed in the middle of a run on BREACH rules, or its last word.
    func commit(_ copy: RapSheet, _ filed: [Charge]) {
        let more = store?.updateSheet { $0.merge(copy) } ?? []
        take(filed + more)
    }

    /// Classic has no witness: its few charges are noted one by one.
    func note(_ tally: Tally, _ value: Int = 1) {
        guard sheet[tally] < value else { return }
        take(store?.updateSheet { $0.raise(tally, to: value) } ?? [])
    }

    /// The end of a run, after it was banked. Returns everything it brought; the recap shows it, so the banner goes.
    func close() -> [Charge] {
        take(store?.updateSheet() ?? [])
        dismiss()
        GameCenterService.shared.mirror(sheet)      // progress too
        return caught
    }

    // MARK: Menus

    /// Picks up what happened outside a run: a purchase, a look, an update of the game.
    func review() {
        take(store?.updateSheet() ?? [])
        GameCenterService.shared.mirror(sheet)
    }

    /// What Game Center had before this sheet existed. Only the first time. After a reinstall this arrives
    /// right behind the tutorial, so it goes on the sheet without a banner and is not marked as new.
    func adopt(_ ids: Set<String>) {
        guard !sheet.imported else { return }
        take(store?.updateSheet { $0.adopt(ids, on: Date()) } ?? [])
    }

    func markRead() { _ = store?.updateSheet { $0.unread = [] } }

    // MARK: Banner

    private func take(_ filed: [Charge]) {
        guard !filed.isEmpty else { return }
        caught += filed
        waiting += filed
        GameCenterService.shared.mirror(sheet)
        if showing == nil { showing = Task { await show() } }
    }

    private func show() async {
        while !waiting.isEmpty {
            let batch = waiting.count > 2 ? waiting : [waiting[0]]
            waiting.removeFirst(batch.count)
            banner = batch
            AudioEngine.shared.play(.milestone)
            Haptics().success()
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            banner = []
            try? await Task.sleep(for: .seconds(0.35))
            guard !Task.isCancelled else { return }
        }
        showing = nil
    }

    private func dismiss() {
        showing?.cancel()
        showing = nil
        waiting = []
        banner = []
    }
}

/// Slides in at the top left, over the title of the screen or the run. The score and the pause button stay free.
struct RapBanner: View {
    private let desk = RapDesk.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let first = desk.banner.first {
                HStack(spacing: 10) {
                    ChargeBadge(charge: first, isFiled: true).frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(desk.banner.count == 1 ? "New charge" : "\(desk.banner.count) new charges")
                            .font(.neonBody(12, .semibold)).foregroundStyle(NeonTheme.gold)
                        Text(desk.banner.count == 1 ? first.title : "On your rap sheet")
                            .font(.neonBody(14, .bold)).foregroundStyle(NeonTheme.textPrimary)
                            .lineLimit(2).minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
                .frame(width: 232)
                .neonPanel(NeonTheme.gold, lit: true, cut: 10)
                .background(CutCorner(10).fill(NeonTheme.background))
                .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .id(first.id)
            }
        }
        .padding(.leading, 10).padding(.top, 4)
        .allowsHitTesting(false)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: desk.banner)
        .onChange(of: desk.banner) { _, new in
            guard let first = new.first else { return }
            AccessibilityNotification.Announcement(new.count == 1 ? "New charge: \(first.title)" : "\(new.count) new charges").post()
        }
    }
}

/// The end of a run or a job: what it put on your sheet, in one row.
struct ChargesRow: View {
    let charges: [Charge]

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: -16) {
                ForEach(charges.prefix(3)) { ChargeBadge(charge: $0, isFiled: true).frame(width: 48, height: 48) }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(charges.count == 1 ? "New charge" : "\(charges.count) new charges")
                    .font(.neonBody(12, .semibold)).foregroundStyle(NeonTheme.gold)
                Text(charges.map(\.title).joined(separator: ", "))
                    .font(.neonBody(14, .bold)).foregroundStyle(NeonTheme.textPrimary)
                    .lineLimit(3).minimumScaleFactor(0.75)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text("+\(charges.reduce(0) { $0 + $1.bounty }.formatted())")
                .font(.neonTitle(16)).foregroundStyle(NeonTheme.gold).fixedSize()
                .accessibilityLabel("Bounty up")
        }
        .padding(8)
        .neonPanel(NeonTheme.gold)
        .accessibilityElement(children: .combine)
    }
}

/// The picture of a charge. The same art as in Game Center, from scripts/badges. A dark one is still open,
/// and the ring around it shows how far along it is.
struct ChargeBadge: View {
    let charge: Charge
    let isFiled: Bool
    var fraction = 0.0

    var body: some View {
        GeometryReader { geo in
            let line = max(2, geo.size.width * 0.035)
            ZStack {
                Image(charge.isSealed && !isFiled ? "charge-sealed" : "charge-\(charge.id)")
                    .resizable()
                    .saturation(isFiled ? 1 : 0)
                    .opacity(isFiled ? 1 : 0.42)
                    .clipShape(Circle())
                if !isFiled {
                    Circle().stroke(.white.opacity(0.16), lineWidth: line)
                    Circle().trim(from: 0, to: fraction)
                        .stroke(NeonTheme.cyan, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

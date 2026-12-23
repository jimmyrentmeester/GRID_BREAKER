import SwiftUI

/// The page before a daily run: today's rule in a playing example and three steps, what the
/// rest of the week brings, and the score to beat.
struct DailyView: View {
    let day: DailyHack
    /// Today's best so far, 0 before the first try.
    let best: Int
    let streak: Int
    let onPlay: () -> Void
    let onBack: () -> Void

    private var twist: DailyTwist { day.twist }
    private var tomorrow: DailyTwist {
        DailyTwist(rawValue: (twist.rawValue + 1) % DailyTwist.allCases.count) ?? .floor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScreenHeader("Daily hack", tint: NeonTheme.magenta) {
                if streak > 0 {
                    Label("\(streak) day\(streak == 1 ? "" : "s")", systemImage: "calendar")
                        .font(.neonBody(16, .bold)).foregroundStyle(NeonTheme.gold)
                        .accessibilityLabel("Streak: \(streak) day\(streak == 1 ? "" : "s")")
                }
            }
            ViewThatFits(in: .vertical) {
                content(example: 300)
                content(example: 240)
                content(example: 185)
                content(example: 140)
                content(example: 110)
                ScrollView { content(example: 140).padding(.bottom, 30) }
                    .scrollIndicatorsFlash(onAppear: true)
                    .modifier(FadesOut())
            }
            .frame(maxHeight: .infinity, alignment: .top)
            NeonCTA(title: "Jack in", detail: best > 0 ? "Best \(best.formatted())" : "First try today",
                    tint: NeonTheme.magenta, action: onPlay)
            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func content(example: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            picture.frame(height: example)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(twist.weekday)'s rule").font(.neonBody(14, .semibold)).foregroundStyle(NeonTheme.magenta)
                Text(twist.title).font(.neonTitle(30)).foregroundStyle(NeonTheme.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .shadow(color: NeonTheme.magenta, radius: 16)
                    .accessibilityAddTraits(.isHeader)
            }
            JobSteps(steps: twist.steps, tint: NeonTheme.magenta)
            week.padding(.vertical, 4)
            Text("Same run and deck for all. Try as often as you like: your best score counts.")
                .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Days that borrow a rule from the campaign have an example; the others only change what spawns.
    @ViewBuilder private var picture: some View {
        if let job = twist.job {
            JobExample(job: job, isEasier: false, tint: NeonTheme.magenta)
        } else {
            Image(systemName: twist.symbol)
                .font(.system(size: 62, weight: .bold))
                .foregroundStyle(twist == .gold ? NeonTheme.gold : NeonTheme.magenta)
                .shadow(color: twist == .gold ? NeonTheme.gold : NeonTheme.magenta, radius: 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
        }
    }

    private var week: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(DailyTwist.allCases) { item in
                    let isToday = item == twist
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol).font(.system(size: 14, weight: .bold)).frame(height: 18)
                        Text(item.weekday.prefix(1)).font(.neonBody(12, .bold))
                    }
                    .foregroundStyle(isToday ? NeonTheme.background : NeonTheme.textDim)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(CutCorner(6).fill(isToday ? NeonTheme.magenta : .white.opacity(0.06)))
                }
            }
            Text("Tomorrow: \(tomorrow.title)").font(.neonBody(13, .semibold)).foregroundStyle(NeonTheme.textDim)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tomorrow: \(tomorrow.title)")
    }
}

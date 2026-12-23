import SwiftUI

/// The page before a PROTOCOL run: the job it opens with, in a playing example and three
/// steps, how a run goes on from there, and the score to beat. The seed
/// comes along into the run, so what you see here is what you get.
struct ProtocolView: View {
    private let first: TakedownJob
    private let jobsIn: Int
    let best: Int
    let layer: Int
    let onPlay: () -> Void
    let onBack: () -> Void

    init(cleared: Set<Int>, seed: UInt64, best: Int, layer: Int,
         onPlay: @escaping () -> Void, onBack: @escaping () -> Void) {
        let engine = BreachEngine(protocolRun: cleared, deck: .starter, seed: seed)
        // The job as the campaign has it: the recorded example belongs to that one.
        first = engine.job.flatMap { TakedownJob.job($0.id) } ?? TakedownJob.all[0]
        jobsIn = engine.contract?.pool.count ?? 0
        self.best = best
        self.layer = layer
        self.onPlay = onPlay
        self.onBack = onBack
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScreenHeader("Protocol", tint: NeonTheme.magenta) {
                if layer > 0 {
                    Text("Layer \(layer)").font(.neonBody(16, .bold)).foregroundStyle(NeonTheme.gold)
                        .accessibilityLabel("Deepest layer: \(layer)")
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
            NeonCTA(title: "Jack in", detail: best > 0 ? "Best \(best.formatted())" : "First run",
                    tint: NeonTheme.magenta, action: onPlay)
            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func content(example: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            JobExample(job: first, isEasier: false, tint: NeonTheme.magenta).frame(height: example)
            VStack(alignment: .leading, spacing: 2) {
                Text("You start with").font(.neonBody(14, .semibold)).foregroundStyle(NeonTheme.magenta)
                Text(first.name).font(.neonTitle(30)).foregroundStyle(NeonTheme.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .shadow(color: NeonTheme.magenta, radius: 16)
                    .accessibilityAddTraits(.isHeader)
            }
            JobSteps(steps: first.steps(), tint: NeonTheme.magenta)
            VStack(alignment: .leading, spacing: 6) {
                fact("arrow.down.to.line", "Every layer is another job, with an exploit in between. Your RAM carries over.")
                fact("eye.fill", "Every fourth layer is a boss. Beat it and its weapon is yours for the rest of the run.")
                fact("flag.fill", jobsIn < TakedownJob.all.count
                     ? "\(jobsIn) of \(TakedownJob.all.count) jobs are in. Beat more in the Campaign to add them."
                     : "All \(jobsIn) jobs of the Campaign are in.")
            }
            .padding(.top, 4)
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(NeonTheme.gold).frame(width: 20)
                .accessibilityHidden(true)
            Text(text).font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

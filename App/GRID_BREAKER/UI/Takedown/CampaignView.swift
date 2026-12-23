import SwiftUI

/// TAKEDOWN from map to result. It keeps one stage of its own behind every menu page, on
/// which the bosses float; the pages only leave room for them.
struct CampaignView: View {
    let store: GameStore
    let onBack: () -> Void

    private enum Page: Equatable {
        case map
        case corp(Corp)
        case briefing(TakedownJob)
        case fight(TakedownJob)
        case result(JobResult)
    }

    @State private var page = Page.map
    @State private var props: [StageProp] = []
    @State private var fullAlert = false
    /// What the last win brought, for the result page.
    @State private var reward = Reward()
    /// The job whose defence still has to go dark on the corp page.
    @State private var fallen: TakedownJob?
    /// Goes up with every page, so the camera makes a short dive.
    @State private var place = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Reward: Equatable {
        var isFirst = false
        var credits = 0
        var offer: [BreachExploit] = []
        /// What it earned for the Loadout.
        var looks: [LoadoutItem] = []
        /// And what it put on the rap sheet.
        var charges: [Charge] = []
    }

    private var corp: Corp? {
        switch page {
        case .map: return nil
        case let .corp(corp): return corp
        case let .briefing(job), let .fight(job): return job.corp
        case let .result(result): return result.job.corp
        }
    }

    private var isText: Bool {
        switch page {
        case .briefing, .result: return true
        case .map, .corp, .fight: return false
        }
    }

    var body: some View {
        ZStack {
            if case let .fight(job) = page {
                BreachView(job: job, loadout: store.campaign.loadout(for: job, fullAlert: fullAlert),
                           known: store.breachSeenKinds, onMeet: { store.meetBreachKind($0) },
                           taught: store.campaign.taught, onTeach: { store.teach($0) },
                           onExit: { go(.briefing(job)) },
                           onFinish: { finish(job, $0, seconds: $1) })
                    .transition(.opacity)
            } else {
                NeonBackdrop(coreHeight: 0.31, showsCore: false, place: place, palette: NeonTheme.current.id,
                             corp: corp, props: props, calm: reduceMotion)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                // Behind the text pages, and over the full width: the column of text is narrower on an iPad.
                if isText { Scrim().ignoresSafeArea().allowsHitTesting(false).transition(.opacity) }
                pages
                    .playColumn()
                    .onPreferenceChange(StagePropKey.self) { found in
                        MainActor.assumeIsolated { props = found }
                    }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: page)
    }

    @ViewBuilder private var pages: some View {
        switch page {
        case .map:
            CampaignMap(save: store.campaign, onPick: { tap(); go(.corp($0)) }, onBack: onBack)
                .transition(.opacity)
        case let .corp(corp):
            CorpPage(corp: corp, save: store.campaign, fallen: fallen, onFallen: { fallen = nil },
                     onPick: { tap(); brief($0) }, onBack: { tap(); go(.map) })
                .id(corp)
                .transition(.opacity)
        case let .briefing(job):
            BriefingPage(job: job, save: store.campaign, fullAlert: $fullAlert,
                         onCarry: { tap(); store.carry($0) },
                         onStart: { start(job) }, onBack: { tap(); go(.corp(job.corp)) })
                .id(job.id)
                .transition(.opacity)
        case .fight:
            EmptyView()     // body draws the fight itself, on a stage of its own
        case let .result(result):
            ResultPage(result: result, reward: reward, save: store.campaign,
                       onEquip: { $0.equip(in: store) },
                       onKeep: { exploit in
                           AudioEngine.shared.play(.install)
                           store.keepLoot(exploit, in: result.job.corp)
                           go(.corp(result.job.corp))
                       },
                       onNext: {
                           tap()
                           if !result.won { start(result.job) } else { go(result.job.isBoss ? .map : .corp(result.job.corp)) }
                       },
                       onOther: {
                           tap()
                           if result.won { brief(result.job) } else { go(.corp(result.job.corp)) }
                       })
                .transition(.opacity)
        }
    }

    private func tap() { AudioEngine.shared.play(.uiTap) }

    private func go(_ next: Page) {
        page = next
        place += 1
    }

    private func brief(_ job: TakedownJob) {
        fullAlert = false
        go(.briefing(job))
    }

    private func start(_ job: TakedownJob) {
        store.startJob()
        if job.isBoss { AudioEngine.shared.play(.warden) }
        go(.fight(job))
    }

    private func finish(_ job: TakedownJob, _ run: BreachSnapshot, seconds: Double) {
        guard page == .fight(job) else { return }
        let won = run.phase == .won
        let result = JobResult(job: job, fullAlert: fullAlert && job.isBoss, won: won, cuts: run.stats.cuts,
                               seconds: seconds, progress: won ? 1 : 1 - run.coreFraction)
        let paid = store.recordJob(result), charges = RapDesk.shared.close()
        reward = Reward(isFirst: paid.first, credits: paid.credits,
                        offer: paid.first && !job.isBoss ? store.campaign.offer(for: job) : [],
                        looks: PrestigeUnlocks.sync(store: store), charges: charges)
        if paid.first && !job.isBoss { fallen = job }
        if paid.first && job.isBoss { AudioEngine.shared.play(.record) }
        go(.result(result))
    }
}

// MARK: - The stage behind the pages

struct StagePropKey: PreferenceKey {
    static let defaultValue: [StageProp] = []
    static func reduce(value: inout [StageProp], nextValue: () -> [StageProp]) { value += nextValue() }
}

/// An empty square the stage fills with a boss or a piece.
struct Spot: View {
    let id: String
    let kind: StageProp.Kind
    var alpha: Float = 1

    var body: some View {
        GeometryReader { geo in
            Color.clear.preference(key: StagePropKey.self,
                                   value: [StageProp(id: id, kind: kind, frame: geo.frame(in: .global), alpha: alpha)])
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

extension TakedownJob {
    /// The piece that stands for the rule.
    @MainActor fileprivate var icon: StageProp.Kind {
        let colors = BreachScene.Colors.equipped()
        switch rule {
        case .courier:           return .piece(.cache, BreachScene.Colors.packet)
        case .tumbler:           return .piece(.armored, colors.armored)
        case .lights:            return .piece(.daemon, colors.primary)
        case .infection, .tripwire: return .piece(.firewall, BreachScene.Colors.danger)
        case .dark:              return .piece(.daemon, Tint(0.35, 0.45, 0.60))
        case .brood:             return .piece(.worm, colors.worm)
        case .pattern:           return .piece(.key, Corp.aurum.tint)
        case .interest:          return .piece(.bar, Corp.aurum.tint)
        case .thaw:              return .piece(.ice, Corp.kryos.tint)
        case .drift:             return .piece(.daemon, Corp.kryos.tint)
        case .snap:              return .piece(.cache, Corp.kryos.tint)
        case .argus, .hydra, .midas, .zero: return .boss(corp, damage: 0, guards: [])
        }
    }
}

/// A card that is glass on the right and open on the left, where its boss or piece floats.
private extension View {
    func openPanel(_ tint: Color, open width: CGFloat, cut: CGFloat = 14) -> some View {
        background {
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    LinearGradient(colors: [NeonTheme.background.opacity(0), NeonTheme.background.opacity(0.80)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: width)
                    NeonTheme.background.opacity(0.80)
                }
                Rectangle().fill(tint.opacity(0.8)).frame(width: 3)
                CutCorner(cut).stroke(tint.opacity(0.35), lineWidth: 1)
            }
            .clipShape(CutCorner(cut))
        }
        .contentShape(Rectangle())
    }
}

private struct Stars: View {
    let count: Int
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: "star.fill")
                    .foregroundStyle(i < count ? NeonTheme.gold : .white.opacity(0.18))
            }
        }
        .font(.system(size: size, weight: .bold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of 3 stars")
    }
}

// MARK: - Map

private struct CampaignMap: View {
    let save: TakedownSave
    let onPick: (Corp) -> Void
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ScreenHeader("Campaign") {
                Label("\(save.totalStars)/\(TakedownJob.all.count * 3)", systemImage: "star.fill")
                    .font(.neonBody(16, .bold)).foregroundStyle(NeonTheme.gold)
                    .accessibilityLabel("\(save.totalStars) of \(TakedownJob.all.count * 3) stars")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(Corp.allCases.allSatisfy { save.isDone($0.boss) }
                         ? "All four are down. The grid is yours. They will be on full alert if you go back."
                         : "Four megacorps own the grid. Break them in any order and keep what you steal.")
                        .font(.neonBody(14)).foregroundStyle(NeonTheme.textPrimary.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                        .shadow(color: NeonTheme.background, radius: 4)
                        .padding(.bottom, 4)
                    ForEach(Corp.allCases) { corp in
                        Button { onPick(corp) } label: { row(corp) }.buttonStyle(TerminalButtonStyle())
                    }
                    if !save.weapons.isEmpty {
                        Text("Stolen: " + save.weapons.map(\.title).joined(separator: ", "))
                            .font(.neonBody(13, .semibold)).foregroundStyle(NeonTheme.gold)
                            .fixedSize(horizontal: false, vertical: true)
                            .shadow(color: NeonTheme.background, radius: 4)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func row(_ corp: Corp) -> some View {
        let down = save.isDone(corp.boss)
        let stars = TakedownJob.all.filter { $0.corp == corp }.reduce(0) { $0 + save.stars($1) }
        return HStack(spacing: 14) {
            Spot(id: corp.id, kind: .boss(corp, damage: down ? 0.9 : 0, guards: []), alpha: down ? 0.75 : 1)
                .frame(width: 88, height: 88)
            VStack(alignment: .leading, spacing: 3) {
                Text(corp.trade).font(.neonBody(13, .semibold)).foregroundStyle(corp.color)
                Text(corp.name).font(.neonTitle(24)).foregroundStyle(NeonTheme.textPrimary)
                Text(down ? "\(corp.boss.name) is down" : "Guarded by \(corp.boss.name)")
                    .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.75))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Label("\(stars)/12", systemImage: "star.fill")
                .font(.neonBody(13, .bold))
                .foregroundStyle(stars > 0 ? NeonTheme.gold : NeonTheme.textDim)
                .fixedSize()
        }
        .padding(.leading, 10).padding(.trailing, 14).padding(.vertical, 10)
        .openPanel(corp.color, open: 110, cut: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(corp.name), \(corp.trade). \(down ? "\(corp.boss.name) is down" : "Guarded by \(corp.boss.name)"). \(stars) of 12 stars.")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - One corp

private struct CorpPage: View {
    let corp: Corp
    let save: TakedownSave
    /// Just finished: its defence is still up when the page opens, and then goes out.
    let fallen: TakedownJob?
    let onFallen: () -> Void
    let onPick: (TakedownJob) -> Void
    let onBack: () -> Void

    private var up: Int { save.defences(of: corp).count }

    var body: some View {
        let boss = corp.boss, down = save.isDone(boss)
        VStack(spacing: 10) {
            ViewThatFits(in: .vertical) {
                content(boss, down, spot: 190)
                content(boss, down, spot: 130)
                ScrollView { content(boss, down, spot: 110) }.scrollIndicators(.hidden)
            }
            .frame(maxHeight: .infinity)
            NeonCTA(title: "Attack \(boss.name)",
                    detail: up == 0 ? "Defences down" : "\(up) defence\(up == 1 ? "" : "s") up",
                    tint: corp.color) { onPick(boss) }
            TerminalButton(title: "All corps", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .task {
            guard let fallen, fallen.corp == corp else { return }
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            AudioEngine.shared.play(.crack)
            AudioEngine.shared.play(.coreHit)
            Haptics().success()
            onFallen()
        }
    }

    private func content(_ boss: TakedownJob, _ down: Bool, spot: CGFloat) -> some View {
        VStack(spacing: 8) {
            Spot(id: "boss", kind: .boss(corp, damage: down ? 0.8 : 0.28 * Float(3 - up) / 3,
                                         guards: corp.jobs.map { !save.isDone($0) || $0.id == fallen?.id }))
                .frame(width: spot, height: spot)
                .padding(.vertical, spot * 0.12)
            Text(boss.name).font(.neonTitle(38)).foregroundStyle(NeonTheme.textPrimary)
                .shadow(color: corp.color, radius: 16)
                .accessibilityAddTraits(.isHeader)
            Text(down ? "Beaten. Come back for the stars you missed." : corp.line)
                .font(.neonBody(14)).foregroundStyle(NeonTheme.textPrimary.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(color: NeonTheme.background, radius: 4)
                .padding(.bottom, 6)
            ForEach(corp.jobs) { job in
                Button { onPick(job) } label: { row(job) }.buttonStyle(TerminalButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ job: TakedownJob) -> some View {
        let done = save.isDone(job), defence = job.defence?.title ?? ""
        return HStack(spacing: 12) {
            Spot(id: "job\(job.id)", kind: job.icon, alpha: done ? 0.4 : 1).frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(job.name).font(.neonTitle(18)).foregroundStyle(NeonTheme.textPrimary)
                Text(defence).font(.neonBody(13, .semibold))
                    .strikethrough(done)
                    .foregroundStyle(done ? NeonTheme.textDim : NeonTheme.danger)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Stars(count: save.stars(job))
        }
        .padding(.leading, 8).padding(.trailing, 14).padding(.vertical, 7)
        .openPanel(corp.color, open: 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(job.name). \(done ? "Done" : "Takes away: \(defence)"). \(save.stars(job)) of 3 stars.")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Briefing

private struct BriefingPage: View {
    let job: TakedownJob
    let save: TakedownSave
    @Binding var fullAlert: Bool
    let onCarry: (StolenWeapon?) -> Void
    let onStart: () -> Void
    let onBack: () -> Void

    /// A boss has too much to tell for one page, so it is told in parts.
    private enum Part: String { case how = "How to", defences = "Defences", weapon = "Weapon" }
    @State private var part = Part.how

    private var parts: [Part] {
        [.how] + (job.isBoss ? [.defences] : []) + (save.weapons.isEmpty ? [] : [.weapon])
    }
    private var up: Set<BossDefence> { save.loadout(for: job, fullAlert: fullAlert).defences }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .vertical) {
                content(example: 330)
                content(example: 270)
                content(example: 215)
                content(example: 165)
                content(example: 165, alone: true)
                content(example: 130, alone: true)
                ScrollView { content(example: 130, alone: true).padding(.bottom, 30) }
                    .scrollIndicatorsFlash(onAppear: true)
                    .modifier(FadesOut())
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            NeonCTA(title: "Jack in", tint: job.corp.color, action: onStart)
            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    /// Alone makes room for the chosen part only, for when the longest one does not fit.
    private func content(example: CGFloat, alone: Bool = false) -> some View {
        let got = save.stars(job)
        return VStack(alignment: .leading, spacing: 8) {
            JobExample(job: job, isEasier: !up.isEmpty).frame(height: example).padding(.bottom, 4)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(job.corp.name) \(job.isBoss ? "boss" : "job")")
                        .font(.neonBody(14, .semibold)).foregroundStyle(job.corp.color)
                    Text(job.name).font(.neonTitle(32)).foregroundStyle(NeonTheme.textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .shadow(color: job.corp.color, radius: 16)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                if job.isBoss && save.isDone(job) { alertSwitch }
            }
            Text(job.verb).font(.neonTitle(18)).foregroundStyle(NeonTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                goal("Finish", got > 0)
                goal("No cuts", got > 1)
                goal("Under \(job.par)s", got > 2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Stars for: finishing, no cuts, and under \(job.par) seconds. You have \(got).")
            if parts.count > 1 { tabs }
            // Laid out on top of each other where that fits, so the example keeps its size when you look around.
            ZStack(alignment: .topLeading) {
                ForEach(alone ? [part] : parts, id: \.self) { item in
                    Group {
                        switch item {
                        case .how:      JobSteps(steps: job.steps(against: up), tint: job.corp.color)
                        case .defences: defences
                        case .weapon:   weapons
                        }
                    }
                    .opacity(item == part ? 1 : 0)
                    .allowsHitTesting(item == part)
                    .accessibilityHidden(item != part)
                }
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            ForEach(parts, id: \.self) { item in
                Button { AudioEngine.shared.play(.uiTap); part = item } label: {
                    NeonTag(text: item == .defences && !up.isEmpty ? "\(item.rawValue) \(up.count)" : item.rawValue,
                            tint: item == .defences && !up.isEmpty ? NeonTheme.danger : job.corp.color, filled: item == part)
                        .fixedSize()
                        .contentShape(Rectangle().inset(by: -5))
                }
                .buttonStyle(TerminalButtonStyle())
                .accessibilityAddTraits(item == part ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    private func goal(_ text: String, _ got: Bool) -> some View {
        Label(text, systemImage: "star.fill")
            .font(.neonBody(13, .semibold))
            .foregroundStyle(got ? NeonTheme.gold : NeonTheme.textDim)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// For a boss you have beaten: every defence back online.
    private var alertSwitch: some View {
        Button { AudioEngine.shared.play(.uiTap); fullAlert.toggle() } label: {
            NeonTag(text: save.fullAlert.contains(job.id) ? "Full alert, beaten" : "Full alert", tint: NeonTheme.danger, filled: fullAlert)
                .fixedSize()
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityLabel("Full alert: every defence back online")
        .accessibilityAddTraits(fullAlert ? [.isButton, .isSelected] : .isButton)
    }

    private var defences: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(job.corp.jobs.compactMap(\.defence)) { defence in
                let on = up.contains(defence)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: on ? "shield.fill" : "shield.slash").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(on ? NeonTheme.danger : NeonTheme.textDim)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(defence.title).font(.neonBody(13, .bold)).strikethrough(!on)
                            .foregroundStyle(on ? NeonTheme.danger : NeonTheme.textDim)
                        Text(on ? defence.effect : defence.offline(job.name)).font(.neonBody(13))
                            .foregroundStyle(NeonTheme.textPrimary.opacity(on ? 0.85 : 0.6))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var weapons: some View {
        let carried = save.weapon.flatMap { save.weapons.contains($0) ? $0 : nil }
        return VStack(alignment: .leading, spacing: 6) {
            Text(carried.map { "\($0.title): \($0.detail)" } ?? "Pick a stolen weapon to bring along.")
                .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 4) {
                ForEach(save.weapons) { weapon in
                    Button { onCarry(weapon == carried ? nil : weapon) } label: {
                        NeonTag(text: weapon.title, tint: NeonTheme.gold, filled: weapon == carried).fixedSize()
                    }
                    .buttonStyle(TerminalButtonStyle())
                    .frame(minHeight: 44)
                    .accessibilityLabel("\(weapon.title). \(weapon.detail)")
                    .accessibilityAddTraits(weapon == carried ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
    }
}

/// The job as it is played: a recorded finger on the real board, over and over. The stage
/// is laid out as wide as a phone and then shrunk, so everything keeps its proportions.
struct JobExample: View {
    let job: TakedownJob
    /// The example has no defences, the fight does.
    let isEasier: Bool
    /// The colour of its frame, when that is not the corp's.
    var tint: Color?
    @State private var model: BreachModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geo in
            if let model {
                let scale = BreachLayout(example: geo.size).board.width / 350
                let full = CGSize(width: geo.size.width / scale, height: geo.size.height / scale)
                ZStack(alignment: .topLeading) {
                    BreachStage(model: model, layout: BreachLayout(example: full), calm: reduceMotion,
                                paused: scenePhase != .active, maximumFPS: 60, detail: scale)
                    FloatingTexts(texts: model.texts, width: full.width, calm: reduceMotion)
                }
                .frame(width: full.width, height: full.height)
                .scaleEffect(scale, anchor: .topLeading)
            }
        }
        .background(NeonTheme.background)
        .clipShape(CutCorner(16))
        .overlay { CutCorner(16).stroke((tint ?? job.corp.color).opacity(0.6), lineWidth: 1) }
        .overlay(alignment: .bottomLeading) {
            Text(isEasier ? "Example, defences down" : "Example").font(.neonBody(12, .bold)).foregroundStyle(tint ?? job.corp.color)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(NeonTheme.background.opacity(0.8))
                .padding(.leading, 9).padding(.bottom, 6)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)      // the steps below say the same in words
        .onAppear { if model == nil { model = BreachModel(exampleOf: job) } }
    }
}

/// What to do, one two three. Also in the pause menu, for when it went too fast.
struct JobSteps: View {
    let steps: [String]
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1)").font(.neonTitle(15)).foregroundStyle(tint)
                        .frame(width: 20)
                    Text(step).font(.neonBody(14)).foregroundStyle(NeonTheme.textPrimary.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Result

private struct ResultPage: View {
    let result: JobResult
    let reward: CampaignView.Reward
    let save: TakedownSave
    let onEquip: (LoadoutItem) -> Void
    let onKeep: (BreachExploit) -> Void
    let onNext: () -> Void
    let onOther: () -> Void
    @State private var shown = false

    private var job: TakedownJob { result.job }

    private var overline: String {
        guard result.won else { return "Out of RAM" }
        return job.isBoss ? "\(job.corp.name) has fallen" : "Job done"
    }

    /// The one thing worth telling: what you took, what changed, or what might help.
    private var news: String {
        let boss = job.corp.boss.name
        if result.won {
            if job.isBoss {
                return reward.isFirst ? "You took \(job.corp.weapon.title). \(job.corp.weapon.detail)"
                    : result.fullAlert ? "Beaten on full alert. Nothing left to prove here." : ""
            }
            return reward.isFirst ? job.defence?.offline(boss) ?? "" : ""
        }
        if result.progress > 0.75 { return "So close." }
        if job.isBoss && !save.defences(of: job.corp).isEmpty {
            return "Every job you finish switches off one of \(boss)'s defences."
        }
        if job.isBoss, let other = Corp.allCases.first(where: { $0 != job.corp && !save.weapons.contains($0.weapon) }) {
            return "\(other.name) holds a weapon you can bring to this fight."
        }
        return job.detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .vertical) {
                content(spot: 180)
                content(spot: 100)
                ScrollView { content(spot: 80) }.scrollIndicators(.hidden)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            if reward.offer.isEmpty {
                NeonCTA(title: !result.won ? "Try again" : job.isBoss ? "Next target" : "Continue", tint: job.corp.color, action: onNext)
                TerminalButton(title: result.won ? "Play it again" : "Back to \(job.corp.name)", color: NeonTheme.textDim, wide: true, action: onOther)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .onAppear {
            shown = true
            for i in 0..<result.stars {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.25 + Double(i) * 0.22))
                    AudioEngine.shared.play(.count, step: i)
                }
            }
        }
    }

    private var portrait: StageProp.Kind {
        job.isBoss ? .boss(job.corp, damage: result.won ? 1 : Float(result.progress) * 0.8, guards: []) : job.icon
    }

    private func content(spot: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Spot(id: "result", kind: portrait, alpha: result.won ? 1 : 0.6).frame(width: spot, height: spot)
                .frame(maxWidth: .infinity)
                .padding(.vertical, spot * 0.12)
            Text(overline).font(.neonBody(14, .semibold)).foregroundStyle(result.won ? job.corp.color : NeonTheme.danger)
            Text(result.won ? job.name : "\(Int((result.progress * 100).rounded(.down)))% done")
                .font(.neonTitle(42)).foregroundStyle(NeonTheme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
                .shadow(color: job.corp.color, radius: 16)
            if result.won {
                HStack(alignment: .top) {
                    star("Finished", true, 0)
                    star("Never cut", result.cuts == 0, 1)
                    star("\(Int(result.seconds.rounded())) of \(job.par)s", result.seconds <= Double(job.par), 2)
                }
                .padding(.vertical, 6)
            }
            if !news.isEmpty {
                Text(news).font(.neonBody(15)).foregroundStyle(NeonTheme.textPrimary.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Label("+\(reward.credits.formatted()) CR", systemImage: "bitcoinsign.circle.fill")
                .font(.neonBody(16, .bold)).foregroundStyle(NeonTheme.gold)
            if !reward.charges.isEmpty { ChargesRow(charges: reward.charges).padding(.top, 4) }
            if !reward.looks.isEmpty { UnlockedLooks(items: reward.looks, onEquip: onEquip).padding(.top, 4) }
            if !reward.offer.isEmpty {
                Text("Keep one exploit for \(job.corp.name)").font(.neonTitle(18)).foregroundStyle(NeonTheme.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.top, 6)
                ForEach(Array(reward.offer.enumerated()), id: \.element) { index, exploit in
                    Button { onKeep(exploit) } label: {
                        ExploitCard(exploit: exploit, owned: save.exploits(in: job.corp)[exploit] ?? 0, inJob: true)
                    }
                    .buttonStyle(TerminalButtonStyle())
                    .offset(y: shown ? 0 : 40)
                    .opacity(shown ? 1 : 0)
                    .animation(.spring(response: 0.38, dampingFraction: 0.72).delay(0.5 + Double(index) * 0.07), value: shown)
                }
            }
        }
    }

    private func star(_ text: String, _ on: Bool, _ index: Int) -> some View {
        VStack(spacing: 4) {
            Image(systemName: "star.fill")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(on ? NeonTheme.gold : .white.opacity(0.14))
                .shadow(color: NeonTheme.gold.opacity(on ? 0.8 : 0), radius: 14)
                .scaleEffect(shown ? 1 : 2.4)
                .opacity(shown ? 1 : 0)
                .animation(.spring(response: 0.3, dampingFraction: 0.55).delay(0.2 + Double(index) * 0.22), value: shown)
            Text(text).font(.neonBody(13, .semibold)).foregroundStyle(on ? NeonTheme.textPrimary : NeonTheme.textDim)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text): \(on ? "star earned" : "no star")")
    }
}

import SwiftUI

/// The BREACH screen: the Metal stage with a thin SwiftUI layer of words on top.
struct BreachView: View {
    @State private var model: BreachModel
    @State private var showCodex = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    private static let layerNames = ["OUTER MESH", "COLD STORAGE", "ORACLE", "WARDEN"]
    let onExit: () -> Void
    /// Training only: what the closing screen offers.
    var onCyberdeck: () -> Void = {}
    var onCosmetics: () -> Void = {}
    var onPlay: () -> Void = {}
    /// The recap's tip was followed.
    var onGuide: (GuideStep) -> Void = { _ in }
    /// The player puts on a look that the run just earned.
    var onEquip: (LoadoutItem) -> Void = { _ in }

    init(deck: Cyberdeck, daily: DailyHack? = nil, modifiers: [RunModifier] = [], opening: Bool = false, teaching: Bool,
         coaching: Bool = false, known: Set<BreachKind>,
         onMeet: @escaping (BreachKind) -> Void, taught: Set<String> = [], onTeach: @escaping (String) -> Void = { _ in },
         onGuide: @escaping (GuideStep) -> Void = { _ in }, onExit: @escaping () -> Void,
         onEquip: @escaping (LoadoutItem) -> Void, record: @escaping (BreachSnapshot) -> BreachOutcome) {
        _model = State(initialValue: BreachModel(deck: deck, daily: daily, modifiers: modifiers, opening: opening, teaching: teaching,
                                                 coaching: coaching, known: known, onMeet: onMeet,
                                                 taught: taught, onTeach: onTeach, record: record))
        self.onGuide = onGuide
        self.onExit = onExit
        self.onEquip = onEquip
    }

    /// A campaign job. The campaign shows the result, so there is no recap here.
    init(job: TakedownJob, loadout: TakedownLoadout, known: Set<BreachKind>, onMeet: @escaping (BreachKind) -> Void,
         taught: Set<String>, onTeach: @escaping (String) -> Void,
         onExit: @escaping () -> Void, onFinish: @escaping (BreachSnapshot, Double) -> Void) {
        _model = State(initialValue: BreachModel(job: job, loadout: loadout, known: known, onMeet: onMeet,
                                                 taught: taught, onTeach: onTeach, onFinish: onFinish))
        self.onExit = onExit
    }

    /// PROTOCOL: a run of jobs, with the draft and recap of a run.
    init(protocolRun cleared: Set<Int>, deck: Cyberdeck, seed: UInt64, known: Set<BreachKind>, onMeet: @escaping (BreachKind) -> Void,
         taught: Set<String>, onTeach: @escaping (String) -> Void,
         onExit: @escaping () -> Void, onEquip: @escaping (LoadoutItem) -> Void,
         record: @escaping (BreachSnapshot) -> BreachOutcome) {
        _model = State(initialValue: BreachModel(protocolRun: cleared, deck: deck, seed: seed, known: known, onMeet: onMeet,
                                                 taught: taught, onTeach: onTeach, record: record))
        self.onExit = onExit
        self.onEquip = onEquip
    }

    init(training deck: Cyberdeck, onPlay: @escaping () -> Void, onCyberdeck: @escaping () -> Void,
         onCosmetics: @escaping () -> Void, onExit: @escaping () -> Void) {
        _model = State(initialValue: BreachModel(training: deck))
        self.onPlay = onPlay
        self.onCyberdeck = onCyberdeck
        self.onCosmetics = onCosmetics
        self.onExit = onExit
    }

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + safe.leading + safe.trailing,
                              height: geo.size.height + safe.top + safe.bottom)
            // The lesson text needs room above the core.
            let layout = BreachLayout(size: full, safeTop: safe.top + (model.lesson == nil ? 0 : 78 * BreachLayout.textScale(full)),
                                      safeBottom: safe.bottom)
            ZStack(alignment: .topLeading) {
                BreachStage(model: model, layout: layout, calm: reduceMotion,
                            paused: model.paused || scenePhase == .background)
                FloatingTexts(texts: model.texts, width: full.width, calm: reduceMotion)
                if model.stage == .playing {
                    if let lesson = model.lesson {
                        LessonBanner(model: model, lesson: lesson, onSkip: model.isOpening ? model.skipOpening : onExit)
                            .frame(maxWidth: 520)
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity)
                            .padding(.top, max(12, safe.top + 2))
                    } else {
                        RunHeader(overline: overline,
                                  title: model.job?.name ?? model.daily?.twist.title ?? Self.layerNames[(model.layer - 1) % Self.layerNames.count],
                                  tint: model.job?.corp.color ?? (model.isBoss ? NeonTheme.danger : model.daily == nil ? NeonTheme.cyan : NeonTheme.magenta),
                                  score: model.score,
                                  goal: goal, onPause: { model.paused = true }) {
                            ExploitRow(exploits: model.exploits)
                        }
                            .padding(.leading, layout.headerInset + 4)
                            .padding(.trailing, layout.headerInset)
                            .padding(.top, layout.top)
                    }
                    RunMeters(ram: model.ram, seconds: model.ramSeconds, heat: model.heat, hot: model.feverOn, tip: model.tip,
                              spot: model.runTip == .ram || model.runTip == .low, spores: model.spores)
                        .frame(width: layout.board.width - 8, height: 28)
                        .offset(x: layout.board.minX + 4, y: layout.barY - 24)
                }
                overlays
                    .padding(.top, max(20, safe.top))
                    .padding(.bottom, max(20, safe.bottom))
                    .playCanvas(full)
            }
            .environment(\.runTextScale, layout.textScale)
            .frame(width: full.width, height: full.height, alignment: .topLeading)
            .offset(x: -safe.leading, y: -safe.top)
        }
        .background(NeonTheme.background.ignoresSafeArea())
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .bottom)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: model.stage)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.paused)
        // Not in the model's init: SwiftUI may build one and throw it away.
        .onAppear {
            AudioEngine.shared.nextRun()
            AudioEngine.shared.play(.start)
        }
        .onDisappear {
            AudioEngine.shared.enterMenu()
            AudioEngine.shared.slow = 0
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, model.stage == .playing { model.paused = true }
        }
    }

    private var overline: String {
        let layer = "LAYER \(model.layer)"
        if let corp = model.job?.corp.name { return model.isProtocol ? "\(layer), \(corp)" : corp }
        return model.daily == nil ? layer : "DAILY, \(layer)"
    }

    /// What the job at hand asks for. In PROTOCOL the big number is the score of the run.
    private var goal: String? {
        guard let job = model.job else { return nil }
        // Short, or a smaller iPhone has no room left for the name of the job.
        return (model.isProtocol ? "\(model.progress.formatted())/" : "of ") + "\(job.goal.formatted()) \(job.unit)"
    }

    private func restart() {
        model.paused = false
        model.restart()
    }

    @ViewBuilder private var overlays: some View {
        if model.paused {
            if showCodex {
                CodexView(onBack: { showCodex = false }).playColumn()
                    .background(NeonTheme.background.opacity(0.94).padding(-80))
                    .transition(.opacity)
            } else {
                RunPause(onResume: { model.paused = false }, onRestart: model.lesson == nil ? restart : nil,
                         onCodex: { showCodex = true }, onExit: onExit) {
                    if let job = model.job { JobSteps(steps: job.steps(against: model.loadout.defences), tint: job.corp.color) }
                    if let daily = model.daily { JobSteps(steps: daily.twist.steps, tint: NeonTheme.magenta) }
                    if !model.modifiers.isEmpty {
                        Text("Modifiers: " + model.modifiers.map(\.label).joined(separator: ", "))
                            .font(.neonBody(14, .bold)).foregroundStyle(NeonTheme.magenta)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(model.exploits, id: \.exploit) { item in
                        HStack(spacing: 12) {
                            ExploitChip(exploit: item.exploit, level: item.level)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.exploit.title).font(.neonBody(14, .bold)).foregroundStyle(NeonTheme.textPrimary)
                                Text(model.job == nil || model.isProtocol ? item.exploit.detail : item.exploit.jobDetail).font(.neonBody(13))
                                    .foregroundStyle(NeonTheme.textPrimary.opacity(0.75))
                            }
                        }
                    }
                    if let weapon = model.weapon {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(weapon.title).font(.neonBody(14, .bold)).foregroundStyle(NeonTheme.gold)
                            Text(weapon.detail).font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.75))
                        }
                    }
                }
                .transition(.opacity)
            }
        } else {
            switch model.stage {
            case .playing: EmptyView()
            case .draft:   BreachDraft(model: model).transition(.opacity)
            case .over:
                if model.job == nil || model.isProtocol {
                    BreachRecap(model: model, onGuide: onGuide, onEquip: { onEquip($0); model.dress() }, onExit: onExit)
                        .transition(.opacity)
                }
            case .trained:
                TrainingDone(onPlay: onPlay, onCyberdeck: onCyberdeck, onCosmetics: onCosmetics, onExit: onExit)
                    .transition(.opacity)
            }
        }
    }
}

// MARK: - While playing

/// Title, score and pause, the same in every mode. `extra` sits under the title.
struct RunHeader<Extra: View>: View {
    let overline: String
    let title: String
    let tint: Color
    let score: Int
    /// Campaign: what the number counts toward.
    var goal: String?
    let onPause: () -> Void
    @ViewBuilder let extra: Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(overline)
                        .font(.neonBody(13, .semibold))
                        .foregroundStyle(NeonTheme.textDim)
                    Text(title)
                        .font(.neonTitle(18))
                        .foregroundStyle(tint)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(score, format: .number)
                        .font(.neonTitle(31))
                        .monospacedDigit()
                        .foregroundStyle(NeonTheme.textPrimary)
                    if let goal {
                        Text(goal).font(.neonBody(13, .semibold)).foregroundStyle(NeonTheme.textDim)
                    }
                }
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Score \(score) \(goal ?? "")")
                Button(action: onPause) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(NeonTheme.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(CutCorner(8).fill(NeonTheme.background.opacity(0.6)))
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(TerminalButtonStyle())
                .accessibilityLabel("Pause")
            }
            extra
        }
        // Keeps the words readable when a bright rail of the tunnel passes behind them.
        .shadow(color: NeonTheme.background, radius: 2)
        .shadow(color: NeonTheme.background, radius: 5)
        .runText()
    }
}

private struct ExploitRow: View {
    let exploits: [(exploit: BreachExploit, level: Int)]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(27), spacing: 5), count: 3), alignment: .leading, spacing: 5) {
            ForEach(exploits, id: \.exploit) { ExploitChip(exploit: $0.exploit, level: $0.level) }
        }
        .frame(width: 92, alignment: .leading)
        .allowsHitTesting(false)
    }
}

private struct ExploitChip: View {
    let exploit: BreachExploit
    let level: Int

    var body: some View {
        Image(systemName: exploit.symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(NeonTheme.cyan)
            .frame(width: 27, height: 27)
            .background(CutCorner(6).fill(NeonTheme.cyan.opacity(0.14)))
            .overlay(alignment: .bottomTrailing) {
                if level > 1 {
                    Text("\(level)").font(.neonBody(10, .heavy)).foregroundStyle(NeonTheme.gold).padding(.trailing, 2)
                }
            }
            .accessibilityLabel("\(exploit.title), level \(level)")
    }
}

/// RAM and heat, right above the grid where the eye already is.
struct RunMeters: View {
    let ram: Double
    let seconds: Int
    let heat: Double
    /// Fever is running, so the thin bar counts down instead of up.
    let hot: Bool
    let tip: String
    /// The tip is about the RAM bar: draw the eye to it.
    var spot = false
    /// QUARANTINE has no Fever. Its thin bar counts spores, and must not look like the other one.
    var spores: Int?

    /// Once two thirds of the spores are there, their number matters more than any tip.
    private var count: String? {
        guard let spores, tip.isEmpty || spores * 3 >= JobRule.sporeLimit * 2 else { return nil }
        return "Infected: \(spores) of \(JobRule.sporeLimit)"
    }
    private var tint: Color { ram < 0.25 ? NeonTheme.danger : ram < 0.5 ? NeonTheme.gold : NeonTheme.cyan }

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .lastTextBaseline) {
                Text(count ?? tip)
                    .font(.neonBody(13, count == nil ? .semibold : .bold))
                    .foregroundStyle(count == nil ? NeonTheme.textPrimary : Color.blend(NeonTheme.danger, .white, 0.4))
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Text("\(seconds)s")
                    .font(.neonTitle(16))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            .lineLimit(1)
            .frame(height: 18)
            ZStack {
                SlantBar().fill(.white.opacity(0.09))
                SlantBar(fraction: ram).fill(tint).shadow(color: tint.opacity(0.8), radius: 7)
            }
            .frame(height: 10)
            .overlay { if spot { SpotFrame().padding(-5) } }
            Group {
                if let spores {
                    HStack(spacing: 3) {
                        ForEach(0..<JobRule.sporeLimit, id: \.self) { i in
                            SlantBar().fill(i < spores ? NeonTheme.danger : .white.opacity(0.12))
                        }
                    }
                    .shadow(color: NeonTheme.danger.opacity(spores * 4 >= JobRule.sporeLimit * 3 ? 1 : 0), radius: 6)
                } else {
                    ZStack {
                        SlantBar().fill(.white.opacity(0.07))
                        SlantBar(fraction: heat).fill(NeonTheme.gold)
                            .shadow(color: NeonTheme.gold.opacity(hot ? 1 : 0), radius: 6)
                    }
                }
            }
            .frame(height: 4)
        }
        .shadow(color: NeonTheme.background, radius: 3)
        .runText()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RAM \(seconds) seconds" + (spores.map { ", \($0) of \(JobRule.sporeLimit) spores" } ?? ""))
    }
}

/// A frame that breathes around what a tip is about.
private struct SpotFrame: View {
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        CutCorner(6).stroke(NeonTheme.gold, lineWidth: 2)
            .shadow(color: NeonTheme.gold, radius: 6)
            .opacity(dim ? 0.3 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// Words that burst out of the action. Each animates once on its own and is dropped.
struct FloatingTexts: View {
    let texts: [FloatingText]
    let width: CGFloat
    let calm: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(texts) { text in
                // Half its width (the font is monospaced) and a margin, so a long word stays on screen.
                // The extra room is for the moment it lands, when it is drawn larger.
                let half = min(width / 2, max(70, CGFloat(text.text.count) * text.size * 0.31 * text.landing + 8))
                FloatingWord(text: text, calm: calm)
                    .position(x: min(max(half, text.x), width - half), y: text.y)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FloatingWord: View {
    let text: FloatingText
    let calm: Bool
    @State private var landed = false
    @State private var gone = false

    var body: some View {
        Text(text.text)
            .font(.neonTitle(text.size))
            .foregroundStyle(Color.blend(text.color, .white, 0.4))
            .shadow(color: .black.opacity(0.9), radius: 1)
            .shadow(color: .black.opacity(0.8), radius: 5)
            .shadow(color: text.color, radius: 12)
            .fixedSize()
            .scaleEffect(landed || calm ? 1 : text.landing)
            .opacity(gone ? 0 : 1)
            .offset(y: gone && !calm ? -text.rise : 0)
            .onAppear {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) { landed = true }
                withAnimation(.easeIn(duration: text.life * 0.55).delay(text.life * 0.42)) { gone = true }
            }
    }
}

// MARK: - Training

private struct LessonBanner: View {
    let model: BreachModel
    let lesson: Int
    let onSkip: () -> Void

    private var info: BreachLesson { model.lessons[lesson] }
    private var tint: Color { model.lessonDone ? NeonTheme.gold : NeonTheme.cyan }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(model.lessonDone ? "Got it" : info.title)
                    .font(.neonTitle(22))
                    .foregroundStyle(model.lessonDone ? NeonTheme.gold : NeonTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                Button("Skip", action: onSkip)
                    .font(.neonBody(14, .semibold))
                    .foregroundStyle(NeonTheme.textDim)
                    .frame(minWidth: 44, minHeight: 32)
                    .contentShape(Rectangle())
            }
            Text(model.lessonNote.isEmpty ? info.prompt : model.lessonNote)
                .font(.neonBody(14))
                .foregroundStyle(model.lessonNote.isEmpty ? NeonTheme.textPrimary : NeonTheme.gold)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 5) {
                ForEach(model.lessons.indices, id: \.self) { i in
                    SlantBar().fill(i < lesson || (i == lesson && model.lessonDone) ? NeonTheme.gold
                                    : i == lesson ? NeonTheme.cyan : .white.opacity(0.14))
                        .frame(height: 5)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Lesson \(lesson + 1) of \(model.lessons.count)")
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .neonPanel(tint, lit: model.lessonDone)
        .runText()
        .animation(.easeOut(duration: 0.2), value: model.lessonDone)
    }
}

private struct TrainingDone: View {
    let onPlay: () -> Void
    let onCyberdeck: () -> Void
    let onCosmetics: () -> Void
    let onExit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Text("You're in").font(.neonTitle(44)).foregroundStyle(NeonTheme.textPrimary)
                .shadow(color: NeonTheme.cyan, radius: 18)
            Text("Every core you breach gives you a new exploit. Runs pay Credits, which buy permanent upgrades.")
                .font(.neonBody(15)).foregroundStyle(NeonTheme.textPrimary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
            NeonCTA(title: "Jack in", action: onPlay)
            HStack(spacing: 10) {
                TerminalButton(title: "Cyberdeck", color: NeonTheme.gold, wide: true, action: onCyberdeck)
                TerminalButton(title: "Loadout", color: NeonTheme.gold, wide: true, action: onCosmetics)
            }
            TerminalButton(title: "Menu", color: NeonTheme.textDim, wide: true, action: onExit)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Scrim())
    }
}

// MARK: - Draft

private struct BreachDraft: View {
    let model: BreachModel
    @State private var shown = false
    /// The draft that ends the opening.
    private var isFirst: Bool { model.isOpening && model.lesson != nil }

    private var title: String {
        if isFirst { return "Core broken" }
        guard model.isProtocol, let job = model.job else { return "Layer \(model.layer) breached" }
        return job.isBoss ? "\(job.name) is down" : "\(job.name) done"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer()
            Text(title).font(.neonTitle(30)).foregroundStyle(NeonTheme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.7)
            if model.isProtocol, let boss = model.job, boss.isBoss {
                Text("You took \(boss.corp.weapon.title). \(boss.corp.weapon.detail)")
                    .font(.neonBody(14, .bold)).foregroundStyle(NeonTheme.gold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(isFirst ? "Every core gives you an exploit: an upgrade for the rest of the run. Pick one, then the real run starts."
                 : model.draft.isEmpty ? "Every exploit is maxed out" : "Install one exploit")
                .font(.neonBody(15)).foregroundStyle(isFirst ? NeonTheme.textPrimary.opacity(0.85) : NeonTheme.textDim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
            ForEach(Array(model.draft.enumerated()), id: \.element) { index, exploit in
                Button { model.pick(index) } label: { ExploitCard(exploit: exploit, owned: model.level(of: exploit)) }
                    .buttonStyle(TerminalButtonStyle())
                    .offset(y: shown ? 0 : 46)
                    .opacity(shown ? 1 : 0)
                    .animation(.spring(response: 0.38, dampingFraction: 0.72).delay(Double(index) * 0.07), value: shown)
            }
            if model.draft.isEmpty { NeonCTA(title: "Dive deeper") { model.pick(0) } }
            if let next = model.upcoming { NextJob(turn: next) }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Scrim())
        .onAppear { shown = true }
    }
}

/// PROTOCOL: what the exploit you are about to pick has to be good for.
private struct NextJob: View {
    let turn: ProtocolRun.Turn

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(turn.job.isBoss ? "Next: \(turn.job.name), boss of \(turn.job.corp.name)" : "Next: \(turn.job.name)")
                .font(.neonBody(15, .bold)).foregroundStyle(turn.job.corp.color)
            Text("\(turn.job.verb) \(turn.job.detail)")
                .font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.85))
            if !turn.defences.isEmpty {
                Text("Online: " + BossDefence.allCases.filter(turn.defences.contains).map(\.title).joined(separator: ", "))
                    .font(.neonBody(13, .semibold)).foregroundStyle(NeonTheme.danger)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }
}

struct ExploitCard: View {
    let exploit: BreachExploit
    let owned: Int
    var inJob = false
    private var detail: String { inJob ? exploit.jobDetail : exploit.detail }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: exploit.symbol)
                .font(.system(size: 25, weight: .bold))
                .foregroundStyle(NeonTheme.cyan)
                .shadow(color: NeonTheme.cyan, radius: 8)
                .frame(width: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(exploit.title).font(.neonTitle(19)).foregroundStyle(NeonTheme.textPrimary)
                Text(detail).font(.neonBody(14)).foregroundStyle(NeonTheme.textPrimary.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                ForEach(0..<exploit.maxLevel, id: \.self) { i in
                    Rectangle()
                        .fill(i < owned ? NeonTheme.gold : i == owned ? NeonTheme.cyan : .white.opacity(0.16))
                        .frame(width: 9, height: 9)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity)
        .neonPanel(cut: 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(exploit.title). \(detail) Level \(owned + 1) of \(exploit.maxLevel).")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Pause and recap

struct RunPause<Details: View>: View {
    let onResume: () -> Void
    var onRestart: (() -> Void)?
    let onCodex: () -> Void
    let onExit: () -> Void
    @ViewBuilder let details: Details

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Text("Paused").font(.neonTitle(44)).foregroundStyle(NeonTheme.textPrimary)
                .shadow(color: NeonTheme.cyan, radius: 16)
            // A long run collects more exploits than a small screen has room for.
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 14) { details }
                ScrollView { VStack(alignment: .leading, spacing: 14) { details }.padding(.bottom, 30) }
                    .scrollIndicatorsFlash(onAppear: true)
                    .modifier(FadesOut())
            }
            .layoutPriority(1)
            NeonCTA(title: "Resume", action: onResume).padding(.top, 8)
            HStack(spacing: 10) {
                if let onRestart {
                    TerminalButton(title: "Restart", color: NeonTheme.cyan, wide: true, action: onRestart)
                }
                TerminalButton(title: "Codex", color: NeonTheme.cyan, wide: true, action: onCodex)
                TerminalButton(title: "Quit", color: NeonTheme.magenta, wide: true, action: onExit)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(NeonTheme.background.opacity(0.86).padding(-80))
    }
}

private struct BreachRecap: View {
    let model: BreachModel
    let onGuide: (GuideStep) -> Void
    let onEquip: (LoadoutItem) -> Void
    let onExit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer()
            Text("Out of RAM").font(.neonTitle(28)).foregroundStyle(NeonTheme.danger)
            if model.isProtocol, let job = model.job {
                Text("Stopped at \(job.name)").font(.neonBody(15, .semibold)).foregroundStyle(job.corp.color)
            }
            Text(model.score, format: .number)
                .font(.neonTitle(74))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(NeonTheme.textPrimary)
                .shadow(color: NeonTheme.cyan, radius: 20)
            if let outcome = model.outcome {
                HStack {
                    Text(outcome.isBest ? (model.daily == nil ? "New best run" : "New daily best") : "Best \(outcome.best.formatted())")
                        .foregroundStyle(outcome.isBest ? NeonTheme.gold : NeonTheme.textDim)
                    Spacer()
                    Label("+\(outcome.creditsEarned.formatted()) CR", systemImage: "bitcoinsign.circle.fill")
                        .foregroundStyle(NeonTheme.gold)
                }
                .font(.neonBody(16, .bold))
                if outcome.multiplier > 1 {
                    Text("Modifiers pay ×\(outcome.multiplier.formatted(.number.precision(.fractionLength(2))))")
                        .font(.neonBody(13, .bold)).foregroundStyle(NeonTheme.magenta)
                }
            }
            HStack(alignment: .top) {
                RunStat("Layer", model.layer)
                RunStat("Longest", model.stats.bestChain)
                if let days = model.outcome?.days { RunStat("Days", days) } else { RunStat("Circuits", model.stats.circuits) }
                RunStat("Clutches", model.stats.clutches)
            }
            .padding(.top, 16)
            .padding(.bottom, 10)
            looks.padding(.bottom, 10)
            NeonCTA(title: "Jack back in") { model.restart() }
            HStack(spacing: 10) {
                if let share = model.outcome?.share {
                    // Plain text has no picture of its own; the sheet would show a generic one.
                    ShareLink(item: share, preview: SharePreview("GRID_BREAKER Daily hack", image: Image("ShareIcon"))) { TerminalButtonLabel(title: "Share", color: NeonTheme.gold, wide: true) }
                        .accessibilityLabel("Share today's result")
                }
                TerminalButton(title: "Menu", color: NeonTheme.textDim, wide: true, action: onExit)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Scrim())
    }

    /// What the run earned, or else a newcomer's next step, or else what a deeper run brings.
    @ViewBuilder private var looks: some View {
        if let outcome = model.outcome {
            if !outcome.charges.isEmpty { ChargesRow(charges: outcome.charges) }
            if !outcome.unlocked.isEmpty {
                UnlockedLooks(items: outcome.unlocked, onEquip: onEquip)
            } else if let step = outcome.guide {
                GuideRow(step: step) { onGuide(step) }
            } else if let next = outcome.next, outcome.charges.isEmpty {
                NextLookRow(next: next)
            }
        }
    }
}

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - View model (owns the engine, drives the frame loop)

/// Thin @MainActor bridge between the deterministic `GridEngine` (authority) and
/// SwiftUI. It advances the engine once per frame and republishes the snapshot;
/// it contains no game mechanics of its own (ground-truth Part 1.1 / 3.2).
@MainActor
@Observable
final class GameViewModel {
    private(set) var snapshot: SessionSnapshot
    /// Words the stage throws up: points, objectives, landmarks.
    private(set) var texts: [FloatingText] = []
    /// Draws what the engine reports. It never feeds anything back.
    @ObservationIgnored let scene = BreachScene(colors: .equipped())
    /// Set by the view from the environment; gates motion-heavy juice.
    var reduceMotion = false
    /// Paused → the sim (and its RAM clock) is frozen until unpaused.
    private(set) var isPaused = false

    private var engine: GridEngine
    private let config: GameConfig
    private let deck: Cyberdeck
    private let gridSize: GridSize
    private let targetScore: Int?
    private let difficultyBias: Int
    /// Only the soundtrack wants to know these: which core, and whether this is Protocol.
    private let core: DataCore?
    private let objectives: Bool
    private var lastDate: Date?
    private var freezeRemaining: TimeInterval = 0   // hit-stop budget
    /// Decode-chain length for audio: walks the decode arpeggio up; reset when the
    /// chain breaks (miss / expiry / bomb), mirroring the engine's combo.
    private var decodeRun = 0
    private let haptics = Haptics()
    private let audio = AudioEngine.shared

    init(config: GameConfig = .default,
         deck: Cyberdeck = .starter,
         gridSize: GridSize = .threeByThree,
         seed: UInt64,
         targetScore: Int? = nil,
         difficultyBias: Int = 0,
         core: DataCore? = nil,
         objectives: Bool = false) {
        self.core = core
        self.objectives = objectives
        self.config = config
        self.deck = deck
        self.gridSize = gridSize
        self.targetScore = targetScore
        self.difficultyBias = difficultyBias
        let engine = GridEngine(config: config, deck: deck, gridSize: gridSize, seed: seed,
                                targetScore: targetScore, difficultyBias: difficultyBias)
        self.engine = engine
        self.snapshot = engine.snapshot
        haptics.prepare()
        scene.onText = { [weak self] in self?.show($0) }
        scene.beginRun()
    }

    /// What the core shows: the target in Campaign, otherwise the charge toward Fever.
    var coreProgress: Double {
        if targetScore != nil { return snapshot.targetProgress }
        return snapshot.feverActive ? snapshot.feverFraction : snapshot.comboProgress * 0.85
    }

    private func show(_ text: FloatingText) {
        texts.append(text)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(text.life))
            self?.texts.removeAll { $0.id == text.id }
        }
    }

    func pause() { isPaused = true }
    func unpause() { isPaused = false; lastDate = nil }  // re-anchor so no time jumps

    /// Called every frame by the TimelineView with the current date.
    func advance(to date: Date) {
        let score = MusicScore.taps(snapshot, core: core, objectives: objectives)
        audio.score = isPaused ? score.paused() : score
        guard !snapshot.isGameOver, !isPaused else { lastDate = date; return }
        defer { lastDate = date }
        guard let last = lastDate else { return }          // first frame: just anchor
        let dt = min(date.timeIntervalSince(last), 1.0 / 20.0)  // clamp big stalls
        guard dt > 0 else { return }
        if freezeRemaining > 0 { freezeRemaining -= dt; return }  // hit-stop: hold the sim
        process(engine.tick(deltaTime: dt))
        snapshot = engine.snapshot
    }

    func tap(cell: Int) {
        guard !snapshot.isGameOver, !isPaused else { return }
        process(engine.handleTap(cellIndex: cell))
        snapshot = engine.snapshot
    }

    func restart(seed: UInt64) {
        engine = GridEngine(config: config, deck: deck, gridSize: gridSize, seed: seed,
                            targetScore: targetScore, difficultyBias: difficultyBias)
        lastDate = nil
        freezeRemaining = 0
        decodeRun = 0
        texts = []
        snapshot = engine.snapshot
        scene.beginRun()
    }

    /// Translate deterministic engine events into presentation: effects, haptics,
    /// hit-stop and shake. The single place feel is wired to truth (skill §5).
    private func process(_ events: [GameEvent]) {
        for event in events {
            switch event {
            case let .nodeDecoded(type, cell):
                // How deep into a clean chain this hit is, 0…1 against the Fever threshold.
                // It drives the weight of the tap, the blast and the drift toward gold.
                let chain = decodeRun + 1
                let fever = snapshot.feverActive
                let threshold = snapshot.comboThreshold
                let streak = min(1, Double(chain) / Double(threshold > 0 ? threshold : 8))
                // What the tap really paid, multipliers included: the snapshot is still the old one.
                let points = engine.score - snapshot.score
                scene.strike(cell: cell, type: type, streak: streak, points: points)
                switch type {
                case .armoredDaemon:
                    haptics.impact(fever ? .rigid : .medium, intensity: fever ? 1.0 : 0.9)
                    audio.play(.decodeArmored, pan: side(cell))
                    if !reduceMotion { freezeRemaining = 0.08 }   // hit-stop on the heavy kill
                case .dataCache:
                    haptics.impact(fever ? .rigid : .medium, intensity: fever ? 1.0 : 0.9)
                    audio.play(.decodeBig, pan: side(cell))
                case .wormDaemon:
                    haptics.decodeStreak(chain, threshold: threshold, fever: fever)
                    audio.play(.decodeWorm, pan: side(cell))
                default:
                    haptics.decodeStreak(chain, threshold: threshold, fever: fever)
                    audio.play(.decode, step: decodeRun, pan: side(cell))
                }
                decodeRun += 1                                     // chain climbs the arpeggio
            case let .nodeBreached(cell):
                scene.crack(cell: cell)
                haptics.impact(.soft); audio.play(.crack, pan: side(cell))
            case let .emptyMiss(cell), let .nodeExpired(_, cell), let .daemonSetWrongOrder(cell):
                decodeRun = 0                                      // chain broken → arpeggio resets
                scene.miss(cell: cell)
                haptics.impact(.rigid); audio.play(.miss, pan: side(cell))
            case let .missAbsorbed(cell):
                scene.ward(cell: cell)
                haptics.impact(.soft); audio.play(.crack, pan: side(cell))
                GameCenterService.shared.report(.failsafe)
            case let .firewallDefused(cell):
                scene.ward(cell: cell)
                haptics.impact(.medium); audio.play(.decodeBig, pan: side(cell))
                GameCenterService.shared.report(.failsafe)
            case let .firewallExploded(cell):
                decodeRun = 0
                scene.explode(cell: cell)
                if !reduceMotion { freezeRemaining = 0.06 }
                haptics.error(); audio.play(.cut)
            case .feverStarted:
                scene.rally("FEVER", size: 44, strength: 1.6)
                haptics.success(); audio.play(.fever)
                GameCenterService.shared.report(.firstFever)
            case .feverEnded:
                haptics.impact(.soft); audio.play(.feverEnd)
            case .ramCritical:
                haptics.impact(.rigid, intensity: 1.0)
                audio.play(.ramLow)
            case .gridExpanded:
                scene.rally("GRID EXPANDED")
                haptics.success(); audio.play(.milestone)
                GameCenterService.shared.report(.gridExpanded)
            case let .powerUpCollected(kind):
                scene.rally(kind.title, strength: kind == .purge ? 2.4 : 1.2)
                haptics.success(); audio.play(.powerUp)
                GameCenterService.shared.report(.toolbelt)
            case let .milestoneReached(value):
                scene.rally("\(value)", size: 36)
                haptics.success(); audio.play(.milestone)
            case let .daemonSetSpawned(size):
                scene.note("Tap 1 to \(size) in order")
                haptics.impact(.soft); audio.play(.crack)
            case .daemonSetAdvanced:
                break                                    // the decode blast already covers it
            case .daemonSetCompleted:
                scene.rally("SET CRACKED ×\(config.daemonSetReward)")
                if !reduceMotion { freezeRemaining = 0.08 }
                haptics.impact(.rigid, intensity: 1.0); audio.play(.decodeBig)
            case let .dmzSpawned(cells):
                scene.note("Clear the red zone", danger: true)
                for cell in cells { scene.crack(cell: cell, tint: BreachScene.Colors.danger) }
                haptics.impact(.medium); audio.play(.crack)
            case let .intrusionCleared(cell):
                scene.crack(cell: cell, tint: BreachScene.Colors.danger)
                haptics.impact(.light); audio.play(.decode, pan: side(cell))
            case let .dmzOverrunSpawned(cell):
                scene.crack(cell: cell, tint: BreachScene.Colors.danger)
                haptics.impact(.soft); audio.play(.crack, pan: side(cell))
            case .dmzPurged:
                scene.rally("DMZ PURGED")
                if !reduceMotion { freezeRemaining = 0.08 }
                haptics.success(); audio.play(.powerUp)
            case let .gameOver(reason):
                if reason == .coreCracked { scene.win() }
                audio.play(reason == .coreCracked ? .win : .gameOver)
            }
        }
    }

    /// Sounds come from where they happen on the board.
    private func side(_ cell: Int) -> Float { AudioEngine.pan(cell: cell, columns: snapshot.gridSize.columns) }

    /// The run just became the best ever.
    func celebrateBest(daily: Bool) {
        scene.rally(daily ? "DAILY BEST" : "PERSONAL BEST", size: 28)
        haptics.success(); audio.play(.record)
    }
}

extension PowerUpKind {
    var title: String {
        switch self {
        case .timeFreeze: return "FREEZE"
        case .overclock:  return "OVERCLOCK"
        case .purge:      return "PURGE"
        }
    }
}

// MARK: - Game screen

/// What a finished session yielded, for the game-over screen.
struct SessionOutcome: Equatable {
    let creditsEarned: Int
    let isHighScore: Bool
    /// Campaign star rating earned this attempt (0–3); nil outside campaign.
    var stars: Int? = nil
    /// True when this attempt set a new best star rating for the core (for a celebration).
    var newBestStars: Bool = false
    /// Daily-challenge consecutive-day streak after this run (nil outside the daily).
    var dailyStreak: Int? = nil
    /// Pre-built shareable result text for the daily (nil outside the daily).
    var shareText: String? = nil
}

struct GameView: View {
    @State private var model: GameViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var outcome: SessionOutcome?
    @State private var trailPoints: [TrailPoint] = []
    @State private var showCodex = false            // rules reference, opened from pause
    @State private var countdownValue: Int? = nil   // 3·2·1·0(GO); nil = not counting
    @State private var countdownTask: Task<Void, Never>?
    @State private var showBriefing: Bool
    let core: DataCore?                 // nil = endless mode
    let onExit: () -> Void
    /// Advance to the next campaign core (nil in endless / on the last core).
    let onNext: (() -> Void)?
    /// Persist the finished session exactly once; returns what it yielded.
    let recordSession: (_ score: Int, _ won: Bool, _ snapshot: SessionSnapshot) -> SessionOutcome

    /// PROTOCOL mode: objective-driven challenge (replaces Flow). Real fail state.
    let protocolMode: Bool
    /// Daily challenge: endless rules on a fixed, date-derived seed (everyone gets the
    /// same board). Replays reuse the seed so it stays "today's" board.
    let daily: Bool
    /// Fixed RNG seed (daily challenge). nil → a fresh seed each run/replay.
    let fixedSeed: UInt64?
    /// New-mechanic briefing to show before the run (nil = skip, e.g. already cleared).
    let briefing: CoreFeature?
    /// The score to beat (endless: top run; daily: today's best). 0 = no record yet —
    /// crossing it mid-run fires a one-shot "PERSONAL BEST" moment.
    let bestScore: Int
    @State private var pbFired = false
    /// Best across replays this screen-visit, so a replay must beat the *new* record.
    @State private var sessionBest = 0

    /// Endless run modifiers (harder run → more Credits). Empty in other modes.
    let modifiers: [RunModifier]
    /// Credit multiplier from those modifiers (for the game-over badge).
    let creditMultiplier: Double

    init(core: DataCore? = nil,
         deck: Cyberdeck,
         protocolMode: Bool = false,
         seed: UInt64? = nil,
         daily: Bool = false,
         modifiers: [RunModifier] = [],
         briefing: CoreFeature? = nil,
         bestScore: Int = 0,
         onExit: @escaping () -> Void,
         onNext: (() -> Void)? = nil,
         recordSession: @escaping (_ score: Int, _ won: Bool, _ snapshot: SessionSnapshot) -> SessionOutcome) {
        self.core = core
        self.protocolMode = protocolMode
        self.daily = daily
        self.fixedSeed = seed
        self.briefing = briefing
        self.bestScore = bestScore
        self.onNext = onNext
        // Modifiers only apply to plain Endless (not campaign/daily/protocol).
        let mods = (core == nil && !daily && !protocolMode) ? modifiers : []
        self.modifiers = mods
        self.creditMultiplier = RunModifier.creditMultiplier(mods)
        let model: GameViewModel
        if protocolMode {
            model = GameViewModel(config: .protocolMode(), deck: deck, seed: seed ?? GameView.freshSeed(),
                                  objectives: true)
        } else if let core {
            model = GameViewModel(config: .campaign(for: core),
                                  deck: deck, seed: seed ?? GameView.freshSeed(),
                                  targetScore: core.targetScore, difficultyBias: core.difficultyBias, core: core)
        } else {
            // Endless (JACK IN) and the Daily challenge share the tuned endless config;
            // run modifiers (Endless only) tweak it for a harder, more-Credits run.
            var cfg = GameConfig.endless()
            RunModifier.apply(mods, to: &cfg)
            model = GameViewModel(config: cfg, deck: deck, seed: seed ?? GameView.freshSeed())
        }
        _model = State(initialValue: model)
        _showBriefing = State(initialValue: briefing != nil)
        self.onExit = onExit
        self.recordSession = recordSession
    }

    static func freshSeed() -> UInt64 {
        UInt64(bitPattern: Int64(Date().timeIntervalSince1970 * 1000))
    }

    /// Run the pre-game "sync" countdown (every mode): hold the engine paused through
    /// 3·2·1, release it on GO. Each beat ticks an SFX + haptic. The task is stored
    /// and cancelled on disappear so a quit mid-countdown can't unpause a session
    /// that's leaving the screen (audit C4).
    private func startCountdown() {
        guard countdownValue == nil else { return }
        model.pause()
        let h = Haptics()
        countdownTask?.cancel()
        countdownTask = Task { @MainActor in
            for n in [3, 2, 1] {
                countdownValue = n
                AudioEngine.shared.play(.count)
                h.impact(.light)
                do {
                    try await Task.sleep(nanoseconds: 560_000_000)
                    try Task.checkCancellation()
                } catch { return }
            }
            countdownValue = 0                 // GO
            AudioEngine.shared.play(.start)
            h.success()
            model.unpause()                    // the run begins on GO
            do {
                try await Task.sleep(nanoseconds: 450_000_000)
                try Task.checkCancellation()
            } catch { return }
            countdownValue = nil
        }
    }

    /// Pause at any moment. An interrupted countdown stops too, or it would start the run
    /// behind the pause menu or while the app is in the background.
    private func hold() {
        guard !model.snapshot.isGameOver else { return }
        countdownTask?.cancel()
        countdownValue = nil
        model.pause()
    }

    /// A run that never got going counts down again; the rest picks up where it was.
    private func resume() {
        if model.snapshot.elapsed == 0 { startCountdown() } else { model.unpause() }
    }

    private var modeName: String {
        core?.name ?? (daily ? "DAILY HACK" : protocolMode ? "PROTOCOL" : "ENDLESS")
    }

    /// What is going on right now, or else what to aim for.
    private var status: String {
        let s = model.snapshot
        if s.freezeActive { return "FREEZE" }
        if s.scoreMultiplier > max(1, s.streakMultiplier) { return s.feverActive ? "FEVER ×\(s.scoreMultiplier)" : "OVERCLOCK ×\(s.scoreMultiplier)" }
        if s.streakMultiplier > 1 { return "STREAK ×\(s.streakMultiplier)" }
        if let target = s.targetScore { return "TARGET \(target.formatted())" }
        if let next = s.nextMilestone { return "NEXT \(next.formatted())" }
        return protocolMode ? "HOLD THE GRID" : "GO"
    }

    private func replay() {
        outcome = nil
        pbFired = false
        model.restart(seed: fixedSeed ?? GameView.freshSeed())
        startCountdown()
    }

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + safe.leading + safe.trailing,
                              height: geo.size.height + safe.top + safe.bottom)
            let layout = BreachLayout(size: full, safeTop: safe.top, safeBottom: safe.bottom)
            ZStack(alignment: .topLeading) {
                ClassicStage(model: model, layout: layout, calm: reduceMotion, boss: core?.isBoss ?? false)
                field(layout)
                TrailLayer(points: trailPoints, skin: TrailSkins.equipped, lifetime: 0.6)
                    .accessibilityHidden(true)
                FloatingTexts(texts: model.texts, width: full.width, calm: reduceMotion)
                if let countdownValue, !showBriefing, !model.snapshot.isGameOver {
                    CountdownOverlay(value: countdownValue, reduceMotion: reduceMotion).position(layout.core)
                }
                overlays
                    .padding(.top, max(20, safe.top))
                    .padding(.bottom, max(20, safe.bottom))
                    .frame(width: full.width, height: full.height)
            }
            .frame(width: full.width, height: full.height, alignment: .topLeading)
            .contentShape(Rectangle())
            // Trail follows the finger WITHOUT consuming taps (simultaneous, 0 distance).
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in
                        guard !TrailSkins.equipped.isOff, !model.isPaused, !model.snapshot.isGameOver else { return }
                        trailPoints.append(TrailPoint(pos: v.location, born: Date()))
                        if trailPoints.count > 48 { trailPoints.removeFirst(trailPoints.count - 48) }
                    }
            )
            .offset(x: -safe.leading, y: -safe.top)
        }
        .background(NeonTheme.background.ignoresSafeArea())
        // Per-frame driver of the rules; the stage draws at its own, higher rate.
        .background {
            TimelineView(.animation(minimumInterval: 1 / 60)) { context in
                Color.clear
                    .onChange(of: context.date) { _, newDate in
                        model.advance(to: newDate)
                        if !trailPoints.isEmpty {
                            trailPoints.removeAll { newDate.timeIntervalSince($0.born) > 0.6 }
                        }
                    }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            model.reduceMotion = reduceMotion
            model.pause()                       // hold the clock for the briefing / countdown
            if !showBriefing { startCountdown() }
        }
        .onDisappear {
            countdownTask?.cancel()
            AudioEngine.shared.score = .menu
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { hold() }
        }
        .onChange(of: reduceMotion) { _, new in model.reduceMotion = new }
        .onChange(of: model.snapshot.isGameOver) { _, over in
            if over, outcome == nil {
                outcome = recordSession(model.snapshot.score, model.snapshot.didWin, model.snapshot)
                sessionBest = max(sessionBest, model.snapshot.score)
                // Game Center mirror (report-only): same funnel, same final
                // snapshot the recap renders. Flow is skipped inside.
                GameCenterService.shared.reportRunEnd(
                    model.snapshot,
                    mode: core != nil ? .campaign : daily ? .daily : protocolMode ? .protocolMode : .endless)
            }
        }
        .onChange(of: model.snapshot.score) { _, score in
            // Crossing your own record is a *moment* (ground truth 1.4): celebrate it
            // once per run, live, not just on the game-over screen.
            let toBeat = max(bestScore, sessionBest)
            guard !pbFired, toBeat > 0, score > toBeat, core == nil else { return }
            pbFired = true
            model.celebrateBest(daily: daily)
        }
    }

    @ViewBuilder private func field(_ layout: BreachLayout) -> some View {
        let s = model.snapshot
        RunHeader(overline: modeName, title: status, tint: s.feverActive ? NeonTheme.gold : NeonTheme.cyan,
                  score: s.score, onPause: hold) {
            if s.shieldCharges > 0 {
                Label("\(s.shieldCharges)", systemImage: "shield.fill")
                    .font(.neonBody(14, .bold))
                    .foregroundStyle(NeonTheme.gold)
                    .accessibilityLabel("\(s.shieldCharges) shield charges")
            }
        }
        .padding(.leading, layout.board.minX + 4)
        .padding(.trailing, layout.board.minX)
        .padding(.top, layout.top)
        .opacity(s.isGameOver ? 0 : 1)
        RunMeters(ram: s.ramFraction, seconds: Int(ceil(max(0, s.ramRemaining))),
                  heat: s.feverActive ? s.feverFraction : s.comboProgress, hot: s.feverActive, tip: "")
            .frame(width: layout.board.width - 8, height: 28)
            .offset(x: layout.board.minX + 4, y: layout.barY - 24)
            .opacity(s.isGameOver ? 0 : 1)
        GridBoard(snapshot: s, onTap: { model.tap(cell: $0) })
            .overlay { if s.freezeActive { FrostedBoard() } }
            .animation(.easeInOut(duration: 0.3), value: s.freezeActive)
            .frame(width: layout.board.width, height: layout.board.height)
            .offset(x: layout.board.minX, y: layout.board.minY)
            // Behind the pause and game-over screens VoiceOver must reach their buttons, not the cells.
            .accessibilityHidden(s.isGameOver || model.isPaused)
    }

    @ViewBuilder private var overlays: some View {
        if showBriefing, let briefing {
            CoreBriefingOverlay(feature: briefing, coreName: core?.name ?? "Data core",
                                target: core?.targetScore ?? 0, isBoss: core?.isBoss ?? false) {
                showBriefing = false
                startCountdown()
            }
        } else if countdownValue != nil, !model.snapshot.isGameOver {
            EmptyView()          // the countdown sits over the core, see body
        } else if showCodex {
            // Rules over a paused run; back returns to the pause menu.
            CodexView(onBack: { showCodex = false }).playColumn()
                .background(NeonTheme.background.opacity(0.94).padding(-80))
                .transition(.opacity)
        } else if model.snapshot.isGameOver {
            GameOverOverlay(snapshot: model.snapshot,
                            core: core,
                            daily: daily,
                            outcome: outcome,
                            creditMultiplier: creditMultiplier,
                            isFinalCore: core.map { $0.id >= Campaign.count } ?? false,
                            onReplay: replay,
                            onNext: model.snapshot.didWin ? onNext : nil,
                            onExit: onExit)
                .transition(.opacity)
        } else if model.isPaused {
            RunPause(onResume: resume, onRestart: replay, onCodex: { showCodex = true },
                     onExit: onExit) { EmptyView() }
        }
    }
}

// MARK: - Tap trail (finger-follow cosmetic)

struct TrailPoint: Identifiable, Equatable {
    let id = UUID()
    let pos: CGPoint
    let born: Date
}

/// Renders the equipped trail as a fading neon "data stream": each successive
/// tap/drag sample is connected to the previous one by a glowing beam, with a node
/// at each sample. Because consecutive *taps* are connected, a tap-only game still
/// leaves a real trail that jumps between the cells you hit. Non-interactive; fed by
/// a simultaneous drag on the game root so it never steals cell taps. Its own
/// TimelineView ticks the fade so the beam recedes smoothly between samples.
private struct TrailLayer: View {
    let points: [TrailPoint]
    let skin: TrailSkin
    let lifetime: TimeInterval

    var body: some View {
        if !skin.isOff {
            TimelineView(.animation(paused: points.isEmpty)) { tl in
                Canvas { ctx, _ in draw(ctx, now: tl.date) }
                    .allowsHitTesting(false)
            }
        }
    }

    private func draw(_ ctx: GraphicsContext, now: Date) {
        guard !points.isEmpty else { return }
        let color = skin.color()
        // Glow pass (blurred) then a crisp pass on top.
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: max(2, skin.lineWidth * 0.9)))
            strokeBeam(layer, color: color, now: now, widthScale: 1.5)
            fillNodes(layer, color: color, now: now, sizeScale: 1.3)
        }
        strokeBeam(ctx, color: color, now: now, widthScale: 1.0)
        fillNodes(ctx, color: color, now: now, sizeScale: 1.0)
    }

    private func fade(_ p: TrailPoint, _ now: Date) -> CGFloat {
        CGFloat(max(0, 1 - now.timeIntervalSince(p.born) / lifetime))
    }

    /// Connect each sample to the previous one; segment opacity/width follow the
    /// newer endpoint's age, so the freshest part of the stream is brightest.
    private func strokeBeam(_ ctx: GraphicsContext, color: Color, now: Date, widthScale: CGFloat) {
        guard points.count >= 2 else { return }
        for i in 1..<points.count {
            let f = fade(points[i], now)
            guard f > 0.01 else { continue }
            var path = Path()
            path.move(to: points[i - 1].pos)
            path.addLine(to: points[i].pos)
            let w = skin.lineWidth * (0.35 + 0.65 * f) * widthScale
            ctx.stroke(path, with: .color(color.opacity(0.85 * Double(f))), style: skin.beamStyle(width: w))
        }
    }

    private func fillNodes(_ ctx: GraphicsContext, color: Color, now: Date, sizeScale: CGFloat) {
        for p in points {
            let f = fade(p, now)
            guard f > 0.01 else { continue }
            let sz = skin.size * (0.4 + 0.6 * f) * sizeScale
            ctx.fill(skin.dotPath(at: p.pos, size: sz), with: .color(color.opacity(0.9 * Double(f))))
        }
    }
}

// MARK: - Grid board

/// The tappable cells and the signs on top of them. The stage behind draws the rest.
private struct GridBoard: View {
    let snapshot: SessionSnapshot
    let onTap: (Int) -> Void

    var body: some View {
        let columns = snapshot.gridSize.columns
        let nodes = Dictionary(snapshot.nodes.map { ($0.cellIndex, $0) }, uniquingKeysWith: { a, _ in a })
        GeometryReader { geo in
            let side = geo.size.width / CGFloat(columns)
            VStack(spacing: 0) {
                ForEach(0..<snapshot.gridSize.rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<columns, id: \.self) { column in
                            let index = row * columns + column
                            // The whole cell is tappable, far larger than the crystal in it,
                            // and it fires on touch-down: a reflex game must not wait for release.
                            CellView(node: nodes[index], size: side, feverActive: snapshot.feverActive,
                                     isZone: snapshot.dmzZone.contains(index))
                                .actOnPress { onTap(index) }
                        }
                    }
                }
            }
        }
    }
}

/// Fires `action` on touch-DOWN (press) instead of touch-up (release), so a tap feels
/// substantially more responsive — the right default for a reflex game's hot controls
/// (Carmack's "act on press"; do NOT use it for menu/confirm buttons, where sliding the
/// finger off to cancel is the point). `DragGesture(minimumDistance: 0)` is SwiftUI's
/// act-on-press primitive; the flag fires the action once on the down edge and resets on
/// lift, and `.onChanged` is a side-effect-safe callback (runs on the touch event, not in
/// a view update). Apply only outside scroll views, where there's no drag to lose.
private struct ActOnPress: ViewModifier {
    let action: () -> Void
    @State private var fired = false
    /// The system resets this one even when it takes the touch away, which `onEnded` never
    /// hears about: without it the next tap on the cell would be lost.
    @GestureState private var down = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($down) { _, state, _ in state = true }
                    .onChanged { _ in
                        guard !fired else { return }   // once per press, not per move
                        fired = true
                        action()
                    }
                    .onEnded { _ in fired = false }
            )
            .onChange(of: down) { _, now in if !now { fired = false } }
    }
}

private extension View {
    func actOnPress(_ action: @escaping () -> Void) -> some View { modifier(ActOnPress(action: action)) }
}

private struct CellView: View {
    let node: GridNode?
    let size: CGFloat
    let feverActive: Bool
    /// True when this cell is part of an active DMZ PURGE zone — draw a hostile outline
    /// (kept even after the cell is cleared, so the zone shows purge progress).
    var isZone: Bool = false

    var body: some View {
        ZStack {
            if isZone {
                CutCorner(size * 0.14)
                    .stroke(NeonTheme.danger, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(5)
            }
            if let node { NodeSign(node: node, size: size) }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(for: node, feverActive: feverActive))
        .accessibilityAddTraits(node == nil ? [] : .isButton)
    }

    /// A concise spoken description of a cell's contents (for VoiceOver exploration;
    /// the live game is a visual reflex challenge, but the board stays perceivable).
    private static func label(for node: GridNode?, feverActive: Bool) -> String {
        guard let node else { return "Empty cell" }
        if let order = node.setOrder, let n = node.setSize { return "Daemon set, tap position \(order) of \(n)" }
        if feverActive && node.type != .firewallBomb { return "Bonus node" }
        switch node.type {
        case .standardDaemon: return "Daemon"
        case .armoredDaemon:  return node.isBreached ? "Armored daemon, breached" : "Armored daemon"
        case .firewallBomb:   return "Firewall, do not tap"
        case .dataCache:      return "Data cache, bonus"
        case .wormDaemon:     return "Worm daemon"
        case .powerUp:        return "Power-up pickup"
        case .intrusion:      return "Intrusion, tap to clear"
        }
    }
}

/// What a crystal can't say by its shape alone: the order of a set, the kind of a
/// power-up, or the symbols of a glyph set the player bought.
private struct NodeSign: View {
    let node: GridNode
    let size: CGFloat

    var body: some View {
        content
            .shadow(color: .black.opacity(0.9), radius: 2)
            .shadow(color: .black.opacity(0.7), radius: 5)
    }

    @ViewBuilder private var content: some View {
        if let order = node.setOrder, let count = node.setSize {
            VStack(spacing: size * 0.03) {
                Text("\(order)").font(.neonTitle(size * 0.34)).foregroundStyle(.white)
                HStack(spacing: size * 0.03) {
                    ForEach(0..<count, id: \.self) { i in
                        Circle().fill(.white.opacity(i < order ? 1 : 0.3)).frame(width: size * 0.05, height: size * 0.05)
                    }
                }
            }
        } else if let mark {
            GlyphMark(mark: mark, size: size * 0.24, color: .white)
        }
    }

    private var mark: GlyphSet.Glyph? {
        let set = GlyphSets.equipped
        switch node.type {
        case .powerUp:   return .symbol(Self.symbol(node.powerKind))
        case .intrusion: return set.intrusion
        case _ where set.id == GlyphSets.classic.id: return nil     // the crystal is the sign
        case .standardDaemon: return set.standard
        case .armoredDaemon:  return node.isBreached ? set.breached : set.armored
        case .firewallBomb:   return set.firewall
        case .dataCache:      return set.cache
        case .wormDaemon:     return set.worm
        }
    }

    private static func symbol(_ kind: PowerUpKind?) -> String {
        switch kind {
        case .timeFreeze: return "snowflake"
        case .overclock:  return "bolt.fill"
        case .purge:      return "wind"
        case .none:       return "sparkles"
        }
    }
}

/// Freeze: the board under ice while the clock stands still.
private struct FrostedBoard: View {
    private let ice = Color(red: 0.6, green: 0.92, blue: 1.0)

    var body: some View {
        CutCorner(18)
            .fill(LinearGradient(colors: [ice.opacity(0.24), ice.opacity(0.08)], startPoint: .top, endPoint: .bottom))
            .overlay(CutCorner(18).stroke(ice.opacity(0.8), lineWidth: 2))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// One node glyph, rendered from the equipped `GlyphSet`: an SF Symbol, or a text
/// character (runes / kanji / box-drawing) in the mono font at a matched optical size.
struct GlyphMark: View {
    let mark: GlyphSet.Glyph
    let size: CGFloat
    let color: Color

    var body: some View {
        Group {
            switch mark {
            case .symbol(let s):
                Image(systemName: s).font(.system(size: size, weight: .bold))
            case .text(let t):
                Text(t).font(.system(size: size * 1.2, weight: .bold, design: .monospaced))
            }
        }
        .foregroundStyle(color)
        .neonGlow(color, radius: 4)
    }
}

// MARK: - Core briefing (new-mechanic explainer)

/// Shown when a campaign core introduces a new mechanic: names it, explains it in a
/// line, and holds the RAM clock until the player taps JACK IN.
private struct CoreBriefingOverlay: View {
    let feature: CoreFeature
    let coreName: String
    let target: Int
    var isBoss: Bool = false
    let onBegin: () -> Void

    private var tint: Color { isBoss ? NeonTheme.danger : NeonTheme.cyan }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer()
            Image(systemName: feature.symbol)
                .font(.system(size: 50, weight: .bold))
                .foregroundStyle(tint)
                .neonGlow(tint, radius: 14)
            Text(isBoss ? "Boss: \(coreName)" : coreName)
                .font(.neonTitle(34))
                .foregroundStyle(NeonTheme.textPrimary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if feature.title != coreName { Text(feature.title).font(.neonTitle(18)).foregroundStyle(tint) }
            Text(feature.detail)
                .font(.neonBody(15))
                .foregroundStyle(NeonTheme.textPrimary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            NeonCTA(title: "Jack in", detail: "Target \(target.formatted())", tint: tint, action: onBegin)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Scrim())
    }
}

/// 3, 2, 1, go, over the core while the first daemons stay hidden from the clock.
private struct CountdownOverlay: View {
    let value: Int            // 3,2,1 or 0 = GO
    let reduceMotion: Bool
    @State private var landed = false

    var body: some View {
        Text(value <= 0 ? "BREACH" : "\(value)")
            .font(.neonTitle(value <= 0 ? 52 : 104))
            .foregroundStyle(value <= 0 ? NeonTheme.gold : NeonTheme.textPrimary)
            .neonGlow(value <= 0 ? NeonTheme.gold : NeonTheme.cyan, radius: 18)
            .scaleEffect(landed ? 1 : 1.6)
            .opacity(landed ? 1 : 0)
            .fixedSize()
            .onAppear(perform: beat)
            .onChange(of: value) { _, _ in beat() }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func beat() {
        landed = reduceMotion
        withAnimation(.spring(response: 0.28, dampingFraction: 0.6)) { landed = true }
    }
}

// MARK: - Game over

private struct GameOverOverlay: View {
    let snapshot: SessionSnapshot
    let core: DataCore?
    var daily: Bool = false
    let outcome: SessionOutcome?
    var creditMultiplier: Double = 1
    let isFinalCore: Bool
    let onReplay: () -> Void
    let onNext: (() -> Void)?
    let onExit: () -> Void

    private var didWin: Bool { snapshot.didWin }
    private var isFinale: Bool { didWin && isFinalCore }

    private var headline: String {
        if isFinale { return "The grid is yours" }
        if didWin { return "Core cracked" }
        switch snapshot.gameOverReason {
        case .firewallHit: return "Firewall triggered"
        case .ramDepleted: return "Out of RAM"
        case .dmzOverrun:  return "DMZ overrun"
        default:           return "Connection lost"
        }
    }

    private var note: String? {
        if isFinale { return "All \(Campaign.count) cores cracked" }
        if didWin { return "\(Int(ceil(max(0, snapshot.ramRemaining))))s to spare" + (snapshot.mistakes == 0 ? ", flawless" : "") }
        if let core { return "Target \(core.targetScore.formatted())" }
        if outcome?.isHighScore == true { return daily ? "New daily best" : "New high score" }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer()
            Text(headline)
                .font(.neonTitle(28))
                .foregroundStyle(didWin ? NeonTheme.gold : NeonTheme.danger)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(snapshot.score, format: .number)
                .font(.neonTitle(74))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(NeonTheme.textPrimary)
                .shadow(color: NeonTheme.cyan, radius: 20)
            HStack {
                if let note {
                    Text(note).foregroundStyle(didWin || outcome?.isHighScore == true ? NeonTheme.gold : NeonTheme.textDim)
                }
                Spacer()
                if let earned = outcome?.creditsEarned, earned > 0 {
                    Label("+\(earned.formatted()) CR", systemImage: "bitcoinsign.circle.fill").foregroundStyle(NeonTheme.gold)
                }
            }
            .font(.neonBody(16, .bold))
            .padding(.bottom, core != nil && !didWin ? 14 : 0)
            if creditMultiplier > 1.001 {
                Text(String(format: "Modifiers pay ×%.2f", creditMultiplier))
                    .font(.neonBody(13, .bold)).foregroundStyle(NeonTheme.magenta)
            }
            if didWin, core != nil, let stars = outcome?.stars { starRow(stars).padding(.vertical, 14) }
            if core == nil {
                HStack(alignment: .top) {
                    RunStat("Seconds", Int(snapshot.elapsed))
                    RunStat("Streak", snapshot.bestCleanStreak)
                    RunStat("Fevers", snapshot.feversTriggered)
                    if daily, let days = outcome?.dailyStreak, days > 0 { RunStat("Days", days) }
                }
                .padding(.vertical, 16)
            }
            if let onNext {
                NeonCTA(title: "Next core", tint: NeonTheme.gold, action: onNext)
            } else {
                NeonCTA(title: core != nil ? "Try again" : "Jack back in", action: onReplay)
            }
            HStack(spacing: 10) {
                if onNext != nil {
                    TerminalButton(title: "Replay", color: NeonTheme.cyan, wide: true, action: onReplay)
                }
                // Daily: a Wordle-style share of today's result.
                if daily, let share = outcome?.shareText {
                    ShareLink(item: share) { TerminalButtonLabel(title: "Share", color: NeonTheme.gold, wide: true) }
                        .accessibilityLabel("Share today's daily result")
                }
                TerminalButton(title: core != nil ? "Cores" : "Menu", color: NeonTheme.textDim, wide: true, action: onExit)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Scrim())
    }

    private func starRow(_ stars: Int) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < stars ? "star.fill" : "star")
                    .font(.system(size: 30))
                    .foregroundStyle(i < stars ? NeonTheme.gold : NeonTheme.textDim.opacity(0.5))
                    .neonGlow(i < stars ? NeonTheme.gold : .clear, radius: 6)
            }
            if outcome?.newBestStars == true {
                Text("New best").font(.neonBody(15, .bold)).foregroundStyle(NeonTheme.gold)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stars) of 3 stars" + (outcome?.newBestStars == true ? ", new best" : ""))
    }
}

#Preview {
    GameView(deck: .starter,
             onExit: {},
             recordSession: { _, _, _ in SessionOutcome(creditsEarned: 0, isHighScore: false) })
        .preferredColorScheme(.dark)
}

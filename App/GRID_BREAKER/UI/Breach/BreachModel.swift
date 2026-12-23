import SwiftUI

/// What the save layer gives back after a finished run.
struct BreachOutcome: Equatable {
    var creditsEarned: Int
    var isBest: Bool
    var best: Int
    /// Looks this run earned, or else the next one that depth brings.
    var unlocked: [LoadoutItem] = []
    var next: NextLook?
    /// Daily only: days in a row, and a result to send to friends.
    var days: Int?
    var share: String?
    /// What the run put on your rap sheet.
    var charges: [Charge] = []
    /// What the run's modifiers did to the Credits.
    var multiplier = 1.0
    /// What a newcomer could try next.
    var guide: GuideStep?
}

struct NextLook: Equatable {
    var item: LoadoutItem
    var layer: Int
    var best: Int
}

/// How a campaign job ended.
struct JobResult: Equatable {
    let job: TakedownJob
    let fullAlert: Bool
    let won: Bool
    let cuts: Int
    let seconds: Double
    /// 0...1: how much of the job got done.
    let progress: Double
    var stars: Int { job.stars(won: won, cuts: cuts, seconds: seconds) }
}

/// Owns one BREACH session: feeds touches and time to the engine, and passes what
/// happened on to the scene, the speakers and the hand. Only the few values the HUD
/// shows are observable, so SwiftUI never re-renders because of a spark.
@MainActor
@Observable
final class BreachModel {
    enum Stage: Equatable { case playing, draft, over, trained }

    private(set) var stage: Stage = .playing
    private(set) var score = 0
    private(set) var layer = 1
    private(set) var isBoss = false
    private(set) var ram = 1.0
    private(set) var ramSeconds = 0
    private(set) var heat = 0.0
    private(set) var feverOn = false
    /// QUARANTINE only, a job without Fever: how many spores there are, in the place of the heat bar.
    private(set) var spores: Int?
    private(set) var exploits: [(exploit: BreachExploit, level: Int)] = []
    private(set) var draft: [BreachExploit] = []
    private(set) var stats = BreachStats()
    private(set) var outcome: BreachOutcome?
    private(set) var tip = ""
    private(set) var texts: [FloatingText] = []
    /// Training: which lesson is on the board, nil in a real run.
    private(set) var lesson: Int?
    private(set) var lessonNote = ""
    private(set) var lessonDone = false
    /// The boards of the tutorial, or the few that open a first run.
    let lessons: [BreachLesson]
    /// These lessons lead into a real run.
    let isOpening: Bool
    /// The first-run tip that is showing now.
    private(set) var runTip: RunTip?
    /// Campaign and PROTOCOL: the job at hand. In the campaign `score` counts toward its goal.
    private(set) var job: TakedownJob?
    private(set) var weapon: StolenWeapon?
    /// PROTOCOL: how far the job is. `score` is that of the whole run there.
    private(set) var progress = 0
    /// PROTOCOL: the jobs beaten in the campaign, nil in every other mode.
    let cleared: Set<Int>?
    var isProtocol: Bool { cleared != nil }
    /// PROTOCOL: what comes after the draft.
    var upcoming: ProtocolRun.Turn? { snapshot.contract?.next }
    /// The daily: today's rule and seed. A restart plays the very same run again.
    let daily: DailyHack?
    /// Handicaps chosen for this run. The daily has none: it is the same for everyone.
    let modifiers: [RunModifier]
    var paused = false {
        didSet {
            if paused { dropLine() }
            listen()            // no frames arrive while the stage stands still
        }
    }

    @ObservationIgnored let scene: BreachScene
    @ObservationIgnored private var engine: BreachEngine
    @ObservationIgnored private var tempo = BreachTempo()
    /// The state the HUD, the scene and the finger labels all read this frame.
    @ObservationIgnored private(set) var snapshot: BreachSnapshot
    @ObservationIgnored private let deck: BreachDeck
    @ObservationIgnored private let record: (BreachSnapshot) -> BreachOutcome
    @ObservationIgnored private(set) var loadout: TakedownLoadout
    @ObservationIgnored private var onFinish: (BreachSnapshot, Double) -> Void = { _, _ in }
    /// Campaign and daily: lessons given before, and who to tell about a new one.
    @ObservationIgnored private var taught: Set<String> = []
    @ObservationIgnored private var onTeach: (String) -> Void = { _ in }
    /// An example in a briefing: a recorded finger plays, without a sound or a word of help.
    @ObservationIgnored private var pilot: DemoPilot?
    @ObservationIgnored private var demoTime = 0.0
    private var isDemo: Bool { pilot != nil }
    @ObservationIgnored private var isTraining = false
    @ObservationIgnored private var tauntIn = 3.0
    /// Kinds that have been explained, in this run or an earlier one.
    @ObservationIgnored private var known: Set<BreachKind>
    @ObservationIgnored private let onMeet: (BreachKind) -> Void
    @ObservationIgnored private let haptics = Haptics()
    @ObservationIgnored private var shownScore = 0.0
    @ObservationIgnored private var tipTime = 0.0
    @ObservationIgnored private var overIn: Double?
    @ObservationIgnored private var warnedLow = false
    @ObservationIgnored private var wasSlow = false
    @ObservationIgnored private var teaching: Bool
    /// First runs: say something about RAM, Fever and the like when they come up.
    @ObservationIgnored private let coaching: Bool
    /// Seconds until the next lesson (or the same one again) is laid out.
    @ObservationIgnored private var lessonIn: Double?
    /// Takes notes for the rap sheet; nobody watches a lesson or an example.
    @ObservationIgnored private var witness: Witness?

    init(deck: Cyberdeck, daily: DailyHack? = nil, modifiers: [RunModifier] = [], opening: Bool = false, teaching: Bool,
         coaching: Bool = false, known: Set<BreachKind>, onMeet: @escaping (BreachKind) -> Void,
         taught: Set<String> = [], onTeach: @escaping (String) -> Void = { _ in },
         record: @escaping (BreachSnapshot) -> BreachOutcome) {
        self.deck = BreachDeck(deck)
        self.daily = daily
        self.modifiers = daily == nil ? modifiers : []
        self.known = known
        self.onMeet = onMeet
        self.record = record
        self.teaching = teaching && !opening
        self.coaching = coaching
        self.taught = taught
        self.onTeach = onTeach
        isOpening = opening
        lessons = opening ? BreachLesson.opening : []
        job = nil
        weapon = nil
        cleared = nil
        loadout = TakedownLoadout()
        let engine = opening ? BreachEngine(seed: Self.openingSeed, config: .training)
            : daily.map { BreachEngine(day: $0) }
            ?? BreachEngine(seed: .random(in: .min ... .max), deck: self.deck, config: RunModifier.config(self.modifiers))
        self.engine = engine
        snapshot = engine.snapshot
        scene = BreachScene(colors: .equipped())
        scene.onCue = { [weak self] in self?.feel($0) }
        scene.onText = { [weak self] in self?.show($0) }
        haptics.prepare()
        isTraining = opening
        begin()
        if opening { startLesson(0) }
    }

    /// Offers the three exploits that explain themselves: amplifier, leech and deep buffer.
    private static let openingSeed: UInt64 = 2241

    /// The tutorial: same stage, same engine, seven fixed boards.
    init(training deck: Cyberdeck) {
        self.deck = .starter
        daily = nil
        modifiers = []
        known = []
        onMeet = { _ in }
        record = { _ in BreachOutcome(creditsEarned: 0, isBest: false, best: 0) }
        teaching = false
        coaching = false
        isOpening = false
        lessons = BreachLesson.all
        job = nil
        weapon = nil
        cleared = nil
        loadout = TakedownLoadout()
        let engine = BreachEngine(seed: 7, config: .training)
        self.engine = engine
        snapshot = engine.snapshot
        scene = BreachScene(colors: .equipped())
        scene.onCue = { [weak self] in self?.feel($0) }
        scene.onText = { [weak self] in self?.show($0) }
        haptics.prepare()
        isTraining = true
        begin()
        startLesson(0)
    }

    /// A campaign job. `onFinish` gets the last state, and how many seconds it took.
    init(job: TakedownJob, loadout: TakedownLoadout, known: Set<BreachKind>, onMeet: @escaping (BreachKind) -> Void,
         taught: Set<String> = [], onTeach: @escaping (String) -> Void = { _ in }, demo: TakedownDemo? = nil,
         onFinish: @escaping (BreachSnapshot, Double) -> Void) {
        deck = .starter
        daily = nil
        modifiers = []
        self.known = known
        self.onMeet = onMeet
        record = { _ in BreachOutcome(creditsEarned: 0, isBest: false, best: 0) }
        teaching = false
        coaching = false
        isOpening = false
        lessons = []
        self.job = job
        weapon = loadout.weapon
        cleared = nil
        self.loadout = loadout
        self.onFinish = onFinish
        self.taught = taught
        self.onTeach = onTeach
        pilot = demo.map(DemoPilot.init)
        let engine = BreachEngine(job: job, loadout: loadout, seed: demo?.seed ?? .random(in: .min ... .max))
        self.engine = engine
        snapshot = engine.snapshot
        scene = BreachScene(colors: .equipped())
        scene.corp = job.corp
        scene.showsFinger = demo != nil
        scene.onCue = { [weak self] in self?.feel($0) }
        scene.onText = { [weak self] in self?.show($0) }
        haptics.prepare()
        begin()
    }

    /// PROTOCOL: one job after another. The page before it already showed the first one, so it brings the seed.
    init(protocolRun cleared: Set<Int>, deck: Cyberdeck, seed: UInt64, known: Set<BreachKind>, onMeet: @escaping (BreachKind) -> Void,
         taught: Set<String>, onTeach: @escaping (String) -> Void, record: @escaping (BreachSnapshot) -> BreachOutcome) {
        self.deck = BreachDeck(deck)
        self.cleared = cleared
        daily = nil
        modifiers = []
        self.known = known
        self.onMeet = onMeet
        self.record = record
        teaching = false
        coaching = false
        isOpening = false
        lessons = []
        self.taught = taught
        self.onTeach = onTeach
        loadout = TakedownLoadout()
        let engine = BreachEngine(protocolRun: cleared, deck: self.deck, seed: seed)
        self.engine = engine
        snapshot = engine.snapshot
        scene = BreachScene(colors: .equipped())
        scene.onCue = { [weak self] in self?.feel($0) }
        scene.onText = { [weak self] in self?.show($0) }
        haptics.prepare()
        begin()
    }

    /// PROTOCOL: the engine decides which job is on the board.
    private func followJob() {
        guard isProtocol, let rule = snapshot.rule else { return }
        job = rule.job
        weapon = rule.weapon
        loadout = TakedownLoadout(exploits: snapshot.exploits, weapon: rule.weapon, defences: rule.up)
        scene.beginJob(for: rule.job.corp)
    }

    /// The example of a job; nil when there is none.
    convenience init?(exampleOf job: TakedownJob) {
        guard let demo = TakedownDemo.all[job.id] else { return nil }
        self.init(job: job, loadout: TakedownLoadout(), known: [], onMeet: { _ in },
                  demo: demo, onFinish: { _, _ in })
    }

    func restart() {
        let seed = UInt64.random(in: .min ... .max)
        engine = cleared.map { BreachEngine(protocolRun: $0, deck: deck, seed: seed) }
            ?? job.map { BreachEngine(job: $0, loadout: loadout, seed: seed) }
            ?? daily.map { BreachEngine(day: $0) }
            ?? BreachEngine(seed: seed, deck: deck, config: RunModifier.config(modifiers))
        AudioEngine.shared.nextRun()
        begin()
        AudioEngine.shared.play(.start)
    }

    /// Takes over what is equipped now.
    func dress() {
        scene.colors = .equipped()
        scene.wear = .equipped()
    }

    private func begin() {
        snapshot = engine.snapshot
        watch()
        dress()
        tempo = BreachTempo()
        stage = .playing
        outcome = nil
        overIn = nil
        shownScore = 0
        texts = []
        warnedLow = false
        wasSlow = false
        tip = teaching ? "Drag through the crystals, let go" : ""
        tipTime = teaching ? .infinity : 0
        runTip = nil
        tauntIn = 3
        followJob()
        if let job {
            tip = job.hint
            tipTime = 9
        } else if let daily, !teaching {
            hint(daily.twist.hint, seconds: 9)
        }
        scene.showsHint = teaching
        scene.beginRun()
        refresh(0)
    }

    private func watch() {
        guard !isDemo, !isTraining else { return }
        RapDesk.shared.beginRun()
        let kind: Witness.Kind = isProtocol ? .protocolRun : job != nil ? .job : daily != nil ? .daily
            : .breach(modifiers: modifiers.count)
        witness = Witness(kind, sheet: RapDesk.shared.sheet)
    }

    /// Before the run is banked, so that the recap knows about it.
    private func testify(_ events: [BreachEvent], _ before: BreachSnapshot) {
        guard let filed = witness?.see(events, before: before, after: snapshot, on: Date()), let sheet = witness?.sheet else { return }
        let isOver = snapshot.phase == .over || snapshot.phase == .won
        if !filed.isEmpty || isOver { RapDesk.shared.commit(sheet, filed) }
    }

    // MARK: Frame

    /// One display frame. Returns what the renderer should draw.
    func frame(_ elapsed: Double) -> (NeonUniforms, [NeonInstance]) {
        if isDemo { return demoFrame(elapsed) }
        var dt = 0.0
        if !paused {
            if let moment = tempo.follow(snapshot) { feel(moment) }
            dt = Double(scene.warpTime(Float(tempo.advance(elapsed))))
        }
        scene.slow = Float(tempo.depth)
        listen()
        if dt > 0 {
            apply(engine.tick(dt))
            refresh(dt)
            meet()
        }
        return scene.frame(Float(dt), snapshot)
    }

    /// The example runs a little slower than the game, waits a moment at the end and starts again.
    private func demoFrame(_ elapsed: Double) -> (NeonUniforms, [NeonInstance]) {
        let dt = Double(scene.warpTime(Float(elapsed * 0.85)))
        demoTime += dt
        while demoTime >= TakedownDemo.step, var hand = pilot {
            demoTime -= TakedownDemo.step
            if hand.isDone {
                demoTime = -1.2
                pilot = DemoPilot(hand.demo)
                engine = BreachEngine(job: job!, loadout: loadout, seed: hand.demo.seed)
                begin()
                break
            }
            let events = hand.advance(&engine)
            pilot = hand
            let side = scene.layout.cellSize(snapshot.columns), board = scene.layout.board
            scene.finger = hand.finger.map { Vec(CGPoint(x: board.minX + $0.x * side, y: board.minY + $0.y * side)) }
            apply(events)
        }
        return scene.frame(Float(dt), snapshot)
    }

    /// The soundtrack follows the run, and brakes when time does.
    private func listen() {
        let audio = AudioEngine.shared
        let depth = paused ? 0 : tempo.depth
        let score = MusicScore.breach(snapshot, audio.playlist)
        audio.score = paused ? score.paused() : score
        audio.slow = depth
        if depth > 0.6 { wasSlow = true }
        if wasSlow && depth < 0.45 {
            wasSlow = false
            if !paused && snapshot.phase == .play { audio.play(.speedUp) }
        }
    }

    /// The first time a new kind is on the board, time slows down to show what it does.
    private func meet() {
        guard lesson == nil, !teaching, runTip == nil, snapshot.phase == .play, !tempo.isActive(.meeting),
              let node = snapshot.nodes.first(where: {
                  !known.contains($0.kind) && $0.kind.introduction != nil && $0.lifeFraction > 0.6
              }), let line = node.kind.introduction else { return }
        known.insert(node.kind)
        onMeet(node.kind)
        slowDown(.meeting)
        scene.introduce(node)
        hint(line)
    }

    private func slowDown(_ moment: BreachTempo.Moment) {
        let deep = tempo.depth > 0.4
        guard tempo.start(moment), !deep else { return }
        AudioEngine.shared.play(.slowDown)
    }

    private func apply(_ events: [BreachEvent]) {
        let before = snapshot
        snapshot = engine.snapshot
        guard !events.isEmpty else { return }
        scene.handle(events, snapshot)
        guard !isDemo else { return }
        testify(events, before)
        events.forEach(feel)
        judge(events)
    }

    private func refresh(_ dt: Double) {
        let s = snapshot
        // A boss can heal, so in the campaign the count may also go down.
        let score = Double(job == nil || isProtocol ? s.score : s.coreMax - s.core)
        shownScore = abs(score - shownScore) < 1 ? score : shownScore + (score - shownScore) * min(1, dt * 13)
        // Write only what changed: every write is a SwiftUI update.
        set(\.score, Int(shownScore.rounded()))
        set(\.progress, s.coreMax - s.core)
        set(\.layer, s.layer)
        set(\.isBoss, s.isBoss)
        set(\.ram, (s.ramFraction * 300).rounded() / 300)
        set(\.ramSeconds, Int(max(0, s.ram).rounded(.up)))
        set(\.spores, job?.rule == .infection ? s.sporeCount : nil)
        let heat = s.fever > 0 ? min(1, s.fever / s.feverMax) : s.heat
        set(\.heat, (heat * 200).rounded() / 200)
        set(\.feverOn, s.fever > 0)
        let owned = BreachExploit.allCases.compactMap { e in s.exploits[e].map { (exploit: e, level: $0) } }
        if owned.map(\.level) != exploits.map(\.level) || owned.map(\.exploit) != exploits.map(\.exploit) {
            exploits = owned
        }

        if s.phase == .play {
            let low = s.ramFraction < 0.25
            if low && !warnedLow { AudioEngine.shared.play(.ramLow) }
            if low != warnedLow && (low || s.ramFraction > 0.35) { warnedLow = low }
        }
        if teaching && s.stats.bestChain >= 3 {
            teaching = false
            scene.showsHint = false
            tipTime = 0
            if let daily { hint(daily.twist.hint, seconds: 9) }
        }
        if tipTime > 0 {
            tipTime -= dt
        } else {
            if !tip.isEmpty { tip = "" }
            if runTip != nil { runTip = nil }
            coach(s, dt)
        }
        advanceLesson(dt)
        if let job, job.isBoss, s.phase == .play, dt > 0 {
            tauntIn -= dt
            if tauntIn <= 0 {
                tauntIn = .random(in: 11...18)
                scene.taunt(job.corp.taunts.randomElement() ?? "", job.corp.tint)
            }
        }
        if let left = overIn {
            overIn = left - dt
            if left - dt <= 0 {
                overIn = nil
                stage = .over
                if job != nil { onFinish(s, engine.clock) }
            }
        }
    }

    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<BreachModel, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    // MARK: Touch

    func touchBegan(_ point: CGPoint) {
        guard !paused, stage == .playing else { return }
        let g = scene.layout.grid(point, columns: snapshot.columns)
        guard g.y > -0.4 else { return }
        scene.finger = Vec(point)
        apply(engine.press(x: g.x, y: g.y))
    }

    func touchMoved(_ point: CGPoint) {
        guard !paused, stage == .playing, scene.finger != nil else { return }
        let g = scene.layout.grid(point, columns: snapshot.columns)
        scene.finger = Vec(point)
        apply(engine.move(x: g.x, y: g.y))
    }

    func touchEnded() {
        guard scene.finger != nil else { return }
        if !paused, stage == .playing { apply(engine.release()) }
        scene.finger = nil
    }

    /// A system gesture, a call or the pause button took the finger away: no penalty.
    func dropLine() {
        engine.cancelTouch()
        snapshot = engine.snapshot
        scene.finger = nil
    }

    // MARK: The opening

    /// Straight to the run, without the lessons. The ghost finger still shows the verb.
    func skipOpening() {
        guard isOpening, lesson != nil else { return }
        dropLine()
        startFirstRun(with: nil)
    }

    /// The clocks start. What the player picked in the last lesson comes along.
    private func startFirstRun(with exploit: BreachExploit?) {
        lesson = nil
        lessonIn = nil
        lessonDone = false
        lessonNote = ""
        isTraining = false
        teaching = exploit == nil
        onTeach(BreachLesson.openingID)
        engine = BreachEngine(seed: .random(in: .min ... .max), deck: deck, config: RunModifier.config(modifiers))
        if let exploit {
            engine.install(exploit)
            // The lessons went around these, so there is no need to stop for one again.
            if known.insert(.firewall).inserted { onMeet(.firewall) }
        }
        begin()
        scene.announce("LAYER 1", danger: false)
    }

    // MARK: Training

    private func startLesson(_ index: Int) {
        lesson = index
        lessonNote = ""
        lessonDone = false
        scene.showsHint = index == 0
        layOut()
    }

    private func layOut() {
        guard let lesson else { return }
        let l = lessons[lesson]
        engine.setUp(l.nodes, sweepRow: l.sweepRow, ram: l.ram, coreLeft: l.coreLeft)
        snapshot = engine.snapshot
    }

    private func judge(_ events: [BreachEvent]) {
        guard let lesson, !lessonDone, stage == .playing,
              let passed = lessons[lesson].verdict(events) else { return }
        lessonDone = passed
        lessonNote = passed ? "" : lessons[lesson].retry
        // The last lesson ends in the draft, which the engine opens by itself.
        if passed && lesson == lessons.count - 1 { return }
        lessonIn = passed ? 1.5 : 1.0
    }

    private func advanceLesson(_ dt: Double) {
        guard let lesson, stage == .playing else { return }
        if let left = lessonIn {
            lessonIn = left - dt
            guard left - dt <= 0 else { return }
            lessonIn = nil
            if lessonDone { startLesson(lesson + 1) } else { layOut() }
        } else if !lessonDone, lessons[lesson].sweepRow != nil, snapshot.sweeps.isEmpty {
            lessonIn = 0.7     // the trace passed without a line in its way: send another
        }
    }

    // MARK: Draft

    func level(of exploit: BreachExploit) -> Int { snapshot.exploits[exploit] ?? 0 }

    func pick(_ index: Int) {
        guard stage == .draft else { return }
        let chosen = draft.indices.contains(index) ? draft[index] : nil
        let events = engine.pick(index)
        guard !events.isEmpty else { return }
        AudioEngine.shared.play(.install)
        AudioEngine.shared.play(.dive)
        haptics.success()
        stage = .playing
        draft = []
        if isOpening && lesson != nil {
            startFirstRun(with: chosen)
            return
        }
        scene.beginLayer()
        apply(events)
        followJob()
        refresh(0)
        guard lesson == nil else {
            stage = .trained
            return
        }
        if snapshot.isBoss { AudioEngine.shared.play(.warden) }
        if isProtocol, let job {
            tauntIn = 3
            scene.announce(job.name, danger: job.isBoss)
            hint(job.hint, seconds: 9)
            return
        }
        scene.announce(snapshot.isBoss ? "WARDEN" : "LAYER \(snapshot.layer)", danger: snapshot.isBoss)
        if snapshot.core < snapshot.coreMax { scene.announceOverkill(1 - snapshot.coreFraction) }
        switch snapshot.layer {
        case 3 where daily?.twist != .wires: hint("Red lane: let go at the last moment")
        default: break
        }
    }

    /// The rules of the campaign, and of the day, explain themselves when they show up. The first time you get
    /// a slow moment to look, after that only the words.
    private func teach(_ lesson: JobLesson) {
        let isNew = taught.insert(lesson.id).inserted
        guard isNew || lesson.repeats else { return }
        hint(lesson.text, seconds: lesson.lasts)
        guard isNew else { return }
        onTeach(lesson.id)
        if lesson.slows { slowDown(.meeting) }
        if lesson.atBoss { scene.pointAtCore() }
    }

    /// The next tip of a first run, as soon as it is about something on screen.
    private func coach(_ run: BreachSnapshot, _ dt: Double) {
        guard coaching, !teaching, lesson == nil, dt > 0, overIn == nil,
              let next = RunTip.next(for: run, given: taught) else { return }
        taught.insert(next.id)
        onTeach(next.id)
        hint(next.text)
        runTip = next
        if next == .ram { slowDown(.meeting) }
    }

    private func hint(_ text: String, seconds: Double = 5) {
        runTip = nil
        tip = text
        tipTime = seconds
    }

    // MARK: Sound and touch feedback, all from events

    /// Sounds come from where they happen on the board.
    private func side(_ cell: Int) -> Float { AudioEngine.pan(cell: cell, columns: snapshot.columns) }

    private func feel(_ event: BreachEvent) {
        let audio = AudioEngine.shared
        switch event {
        case let .linked(cell, kind, count):
            audio.play(.link, step: count - 1, pan: side(cell))
            switch kind {
            case .armored: audio.play(.linkArmored, pan: side(cell))
            case .cache:   audio.play(.linkCache, pan: side(cell))
            case .worm:    audio.play(.linkWorm, pan: side(cell))
            default: break
            }
            haptics.decodeStreak(count, threshold: 7, fever: snapshot.fever > 0)
        case let .cracked(cell), let .ghosted(cell):
            audio.play(.crack, pan: side(cell))
            haptics.impact(.rigid, intensity: 0.7)
        case let .corrupted(cell):
            audio.play(.corrupt, pan: side(cell))
        case .sweepWarning:
            audio.play(.sweepWarn)
            haptics.impact(.soft, intensity: 0.6)
        case .sweepFired:
            audio.play(.sweepFire)
        case let .cut(reason, _, _):
            audio.play(.cut)
            haptics.error()
            if let line = reason.lesson { hint(line) }
        case let .detonated(blast):
            if blast.clutch {
                audio.play(.clutch)
                haptics.success()
                slowDown(.clutch)
            }
        case .feverStarted:
            audio.play(.fever)
            haptics.success()
        case .feverEnded:
            audio.play(.feverEnd)
        case .rebooted:
            audio.play(.powerUp)
            haptics.success()
        case .draftReady:
            audio.play(.draft)
            draft = snapshot.draft
            stage = .draft
        case .gameOver:
            audio.play(.gameOver)
            haptics.error()
            // Banked right away: quitting during the last slow second must not cost the run.
            stats = snapshot.stats
            outcome = record(snapshot)
            overIn = 0.55
            tempo.start(.gameOver)
        case let .job(event):
            feel(event)
        case .spawned, .faded, .hopped, .breached, .layerStarted:
            break
        }
    }

    /// What a campaign rule reports, on the sounds and taps the game already has.
    private func feel(_ event: JobEvent) {
        let audio = AudioEngine.shared
        if let rule = snapshot.rule?.job.rule, let lesson = event.lesson(in: rule) { teach(lesson) }
        switch event {
        case .stasis:
            audio.play(.powerUp)
            haptics.success()
        case let .packetDropped(cell):
            audio.play(.miss, pan: side(cell))
        case .delivered:
            audio.play(.install)
            haptics.success()
        case .click:
            audio.play(.count)
            haptics.impact(.rigid, intensity: 1)
        case .jammed, .wrongKey:
            audio.play(.miss)
            haptics.impact(.soft, intensity: 0.9)
        case .blinked, .shieldDown:
            audio.play(.powerUp)
            haptics.success()
        case .shieldUp, .vaultShut, .fed:
            audio.play(.corrupt)
        case .ping:
            audio.play(.uiTap)
            haptics.impact(.soft, intensity: 0.5)
        case .overrun:
            audio.play(.cut)
            haptics.error()
        case let .hatched(cell):
            audio.play(.linkWorm, pan: side(cell))
        case let .clanked(cell), let .chipped(cell):
            audio.play(.crack, pan: side(cell))
            haptics.impact(.rigid, intensity: 0.6)
        case .exposed, .vaultOpened:
            audio.play(.milestone)
            haptics.success()
        case .regrown, .stage:
            audio.play(.warden)
            haptics.impact(.rigid, intensity: 1)
        case let .keyShown(cell, step):
            audio.play(.link, step: step * 2 - 1, pan: side(cell))
            haptics.impact(.light, intensity: 0.6)
        case let .froze(cell):
            audio.play(.linkArmored, gain: 0.5, pan: side(cell))
        case let .melted(cell):
            audio.play(.decodeArmored, pan: side(cell))
            haptics.impact(.medium, intensity: 0.8)
        case .chill:
            audio.play(.sweepWarn)
            haptics.impact(.soft, intensity: 0.8)
        case .snapped:
            audio.play(.slowDown)
            haptics.impact(.rigid, intensity: 1)
        case let .thawed(held):
            audio.play(held ? .clutch : .speedUp)
            if held { haptics.success() }
        case .won:
            audio.play(.win)
            onFinish(snapshot, engine.clock)
        case .eyeOpened, .slithered, .drifted, .burned, .cooled:
            break
        }
    }

    private func feel(_ moment: BreachTempo.Moment) {
        switch moment {
        case .lastChance:
            scene.announce("LAST CHANCE", danger: true)
            haptics.impact(.rigid, intensity: 1)
        default:
            haptics.impact(.soft, intensity: 0.8)
        }
        AudioEngine.shared.play(.slowDown)
    }

    private func feel(_ cue: BreachScene.Cue) {
        guard !isDemo else { return }
        switch cue {
        case let .pop(index, count, cell):
            AudioEngine.shared.play(tempo.depth > 0.4 ? .popSlow : .pop, step: index, pan: side(cell))
            haptics.impact(index >= 4 ? .rigid : .medium, intensity: 0.55 + 0.45 * Double(index + 1) / Double(max(1, count)))
        case let .finale(breached):
            slowDown(breached ? .closeIn : .blast)
        case .coreHit:
            AudioEngine.shared.play(.coreHit)
        case .overkill:
            AudioEngine.shared.play(.coreHit)
            haptics.impact(.rigid, intensity: 1)
        case .coreBreached:
            tempo.start(.breach)
            AudioEngine.shared.play(.coreBreach)
            haptics.success()
        }
    }

    private func show(_ text: FloatingText) {
        texts.append(text)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(text.life))
            self?.texts.removeAll { $0.id == text.id }
        }
    }
}

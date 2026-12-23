import SwiftUI
import simd

/// Screen points and colours in the only number type the GPU cares about.
typealias Vec = SIMD2<Float>
typealias Tint = SIMD3<Float>

/// Turns engine events into light and motion. It decides nothing: every spark, ring,
/// shake and slow-down below starts from a `BreachEvent`, and nothing here is ever
/// read back by the engine.
/// Members are open to the other half of this class, TakedownScene.swift.
@MainActor
final class BreachScene {
    /// The equipped Cyberdeck palette as linear shader input. Firewalls stay red in all of them.
    struct Colors {
        var background, primary, secondary, accent, dim, wire: Tint
        /// One colour per kind, always far apart whatever palette is equipped.
        var armored, cache, worm: Tint
        static let danger = Tint(1.0, 0.12, 0.20)
        static let white = Tint(repeating: 1)
        static let packet = Tint(0.90, 0.96, 1)

        @MainActor static func equipped() -> Colors { of(NeonTheme.current, TrailSkins.equipped) }

        @MainActor static func of(_ palette: Palette, _ line: TrailSkin) -> Colors {
            let primary = palette.primary.tint, secondary = palette.secondary.tint, accent = palette.accent.tint
            var used = [danger, primary]
            // The palette's own colour first; a stand-in when it sits too close to one in use.
            func pick(_ wishes: [Tint]) -> Tint {
                func room(_ c: Tint) -> Float {
                    used.map { simd_distance($0 / $0.max(), c / c.max()) }.min() ?? 9
                }
                let choice = wishes.first { room($0) > 0.5 } ?? wishes.max { room($0) < room($1) } ?? white
                used.append(choice)
                return choice
            }
            return Colors(background: palette.background.tint, primary: primary,
                          secondary: secondary, accent: accent,
                          dim: palette.gridDim.tint,
                          wire: line.color(in: palette).tint,
                          armored: pick([secondary, Tint(1, 0.25, 0.80), Tint(0.62, 0.38, 1), Tint(0.72, 0.84, 1)]),
                          cache: pick([accent, Tint(1, 0.82, 0.25), white, Tint(0.20, 0.95, 1)]),
                          worm: pick([Tint(0.45, 1, 0.30), Tint(0.20, 0.95, 1), Tint(0.62, 0.38, 1)]))
        }

        func of(_ kind: BreachKind) -> Tint {
            switch kind {
            case .daemon:   return primary
            case .armored:  return armored
            case .cache:    return cache
            case .worm:     return worm
            case .firewall: return Self.danger
            case .packet:   return Self.packet
            case .port:     return accent
            case .segment:  return worm
            case .key, .bar: return Corp.aurum.tint
            case .ice:      return Corp.kryos.tint
            }
        }
    }

    /// Moments inside an animation that need a sound or a tap on the hand.
    enum Cue { case pop(index: Int, count: Int, cell: Int), finale(breached: Bool), coreHit, coreBreached, overkill }
    var onCue: (Cue) -> Void = { _ in }
    var onText: (FloatingText) -> Void = { _ in }

    var layout = BreachLayout()
    var colors: Colors
    /// The equipped line, daemons and core. They change the picture and nothing else.
    var wear = Wear.equipped()
    var coreLook = CoreLook()
    /// The Loadout screen: softer bangs, because this one never stops.
    var isGentle = false
    var calm = false
    /// The core of this layer is a Warden.
    var isWarden = false
    /// How deep in slow motion this frame is, 0...1. Only colours the picture.
    var slow: Float = 0
    /// Menus only: where the core should drift to, and whether it is on show.
    var idle: (core: CGPoint, showsCore: Bool)?
    var idleScale: Float = 0
    /// Where the finger is, in points; nil when nothing touches the board.
    var finger: Vec?
    var showsHint = false
    /// Examples only: draw the fingertip, as nobody's finger is on the glass.
    var showsFinger = false
    /// Frozen time in seconds: the hit-pause that gives a cut or a breach its weight.
    var hitPause: Float = 0
    /// Campaign only: whose building this is, and what its rule shows of itself.
    var corp: Corp?
    var job = JobLook()
    /// Campaign menus: bosses and pieces that sit on top of parts of the screen.
    var props: [StageProp] = []
    /// Props fade out at the sides of this part of the screen; nil for the whole screen.
    var propBounds: ClosedRange<CGFloat>?
    /// Numbers and words that lie on the board this frame.
    var marks: [StageMark] = []
    /// True while damage is still flying toward the core.
    var isSettled: Bool { bolts.isEmpty && later.isEmpty }

    struct Spark { var p, v: Vec; var age: Float = 0; var life: Float; var tint: Tint; var size: Float; var gravity: Float = 90 }
    struct Bolt { var from: Vec; var t: Float = 0; var tint: Tint; var share: Float; var bend: Float; var size: Float }
    struct Pop { var cell: Int; var p: Vec; var kind: BreachKind; var age: Float = 0; var delay: Float; var tint: Tint }
    struct Ring { var p: Vec; var tint: Tint; var radius: Float; var life: Float; var t: Float = 0 }
    struct Wave { var p: Vec; var strength, speed, life: Float; var age: Float = 0 }
    /// A splinter of crystal or plating, tumbling. `grow` lets it come at the camera.
    struct Shard {
        var p, v: Vec
        var angle, spin: SIMD3<Float>
        var size: Float
        var tint: Tint
        var life: Float
        var gravity: Float
        var grow: Float = 0
        var age: Float = 0
    }
    struct Fuse { var points: [Vec]; var step: Float; var loop: Bool; var age: Float = 0 }
    struct Body { var p: Vec; var appear: Float = 0; var kind: BreachKind; var seen = 0 }
    struct Later { var delay: Float; var run: () -> Void }

    var instances: [NeonInstance] = []
    var sparks: [Spark] = []
    var bolts: [Bolt] = []
    var shards: [Shard] = []
    var pops: [Pop] = []
    var rings: [Ring] = []
    var waves: [Wave] = []
    var fuse: Fuse?
    var bodies: [Int: Body] = [:]
    var later: [Later] = []
    var pulse = [Float](repeating: 0, count: 25)

    var time: Float = 0
    private var headlineTime: Float = -1
    private var headlineRow = 0
    var frameIndex = 0
    var cameraZ: Float = 0
    var warp: Float = 0
    var warpDrive: Float = 0
    var flash: Float = 0
    var flashTint = Colors.white
    /// The white light where the core just was.
    var glare: Float = 0
    var aberration: Float = 0
    var shake: Float = 0
    var recoil: Float = 0
    var recoilSpeed: Float = 0
    var fever: Float = 0
    var danger: Float = 0
    var coreShown: Float = 1
    var coreHit: Float = 0
    /// How hard the music hits right now, 0...1. The core breathes with it; nothing else depends on it.
    var beat: Float = 0
    /// How much larger the core is on the beat. Far less than a hit, so the two never look alike.
    var swell: Float { calm ? 1 : 1 + 0.05 * beat }
    var coreAppear: Float = 0
    var shatterAge: Float = 9
    /// The camera leans into the core for the killing blow.
    var zoom: Float = 0
    var zoomGoal: Float = 0
    /// Fraction of the core one point of damage takes off, for the flying bolts.
    var perDamage: Float = 0
    var columns = 4

    /// The breath before the bang: the line tightens, then it goes.
    static let breath: Float = 0.075

    init(colors: Colors) { self.colors = colors }

    // MARK: Lifecycle

    func beginRun() {
        sparks = []; bolts = []; shards = []; pops = []; rings = []; waves = []; later = []
        fuse = nil
        shatterAge = 9
        zoom = 0; zoomGoal = 0
        job = JobLook()
        marks = []
        flash = 0; glare = 0; shake = 0; recoil = 0; recoilSpeed = 0; hitPause = 0
        beginLayer(coreDelay: 0.12, warp: 0.8)
    }

    /// PROTOCOL goes from one job to the next without a new run.
    func beginJob(for corp: Corp) {
        self.corp = corp
        job = JobLook()
        marks = []
    }

    func beginLayer(coreDelay: Float = 0.22, warp: Float = 0.95) {
        bodies = [:]
        finger = nil
        coreShown = 1
        coreAppear = -coreDelay * 1.6
        warpDrive = warp
    }

    /// Leftover damage lands on the fresh core the moment it has materialised.
    func announceOverkill(_ fraction: Double) {
        schedule(0.75) { [weak self] in
            guard let self else { return }
            coreHit = 1
            aberration = 1
            onCue(.overkill)
            say("OVERKILL −\(Int((fraction * 100).rounded()))%", at: core + Vec(0, 34 * Float(layout.textScale)), colors.accent, 20, 1.1, rise: -14)
        }
    }

    func announce(_ text: String, danger: Bool) {
        say(text, at: core, danger ? Colors.danger : Colors.white, 38, 1.2, rise: 8)
    }

    // MARK: Events

    func handle(_ events: [BreachEvent], _ state: BreachSnapshot) {
        columns = state.columns
        perDamage = state.coreMax > 0 ? 1 / Float(state.coreMax) : 0
        for event in events { handle(event, state) }
    }

    func handle(_ event: BreachEvent, _ state: BreachSnapshot) {
        switch event {
        case .spawned, .sweepWarning, .feverEnded, .breached, .draftReady, .layerStarted:
            break
        case let .faded(cell):
            if state.rule?.job.rule == .interest { barGone(cell) }
        case let .job(event):
            handle(event, state)
        case let .linked(cell, kind, count):
            let p = center(cell)
            pulse[cell] = 1
            burst(p, tint(kind), 7, 170, 0.7)
            ring(p, tint(kind), radius: cellSize * 0.62 + Float(count) * 3)
            if count >= 3 { aberration = max(aberration, 0.12 * Float(min(6, count))) }
            if let want = state.rule?.want, want == count {
                ring(p, colors.accent, radius: cellSize * 1.1, life: 0.45)
            }
        case let .cracked(cell):
            burst(center(cell), colors.armored, 16, 260)
            splinter(.armored, at: center(cell), colors.armored)
            pulse[cell] = 1.4
            shake = max(shake, 3)
        case let .ghosted(cell):
            let p = center(cell)
            burst(p, Tint(0.8, 0.9, 1), 26, 320)
            wave(p, 0.7)
            say("GHOSTED", at: p - Vec(0, 20), Tint(0.85, 0.95, 1), 17)
        case let .corrupted(cell):
            burst(center(cell), Colors.danger, 9, 150, 0.8)
        case let .hopped(_, from, to):
            let a = center(from), b = center(to)
            for i in 0..<5 {
                sparks.append(Spark(p: a + (b - a) * Float(i) / 5, v: .zero, life: 0.25, tint: colors.worm, size: 0.9))
            }
        case .sweepFired:
            shake = max(shake, 5)
        case let .cut(reason, cell, cells):
            shatter(cells)
            for c in cells { burst(center(c), Colors.danger, 10, 260) }
            let at = cell.map(center) ?? boardCenter
            if cell != nil {
                burst(at, Colors.danger, 34, 480, 1.3)
                wave(at, 1.3)
            }
            flash = 0.32
            flashTint = Colors.danger
            aberration = 1.5
            shake = 14
            hitPause = 0.09
            say(reason.word, at: at - Vec(0, 24), Colors.danger, 30)
        case let .detonated(blast):
            detonate(blast, state)
        case .feverStarted:
            flash = 0.5
            flashTint = colors.accent
            wave(boardCenter, 1.6, speed: 900, life: 0.9)
            say("FEVER", at: nextHeadline(), colors.accent, 46, 1.3, rise: 14)
        case .rebooted:
            flash = 0.7
            flashTint = Colors.white
            wave(boardCenter, 2, speed: 900, life: 1)
            say("REBOOTED", at: nextHeadline(), Colors.white, 34, 1.3, rise: 14)
        case .gameOver:
            flash = 0.6
            flashTint = Colors.danger
            shake = 20
            aberration = 2.5
        }
    }

    func detonate(_ blast: BreachDetonation, _ state: BreachSnapshot) {
        let breached = state.phase == .breach
        // In the campaign a line may miss the point: then it goes off dull, and nothing flies.
        let hits = blast.good && blast.gain > 0, inPoints = state.rule?.job.countsDamage ?? true
        let step: Float = blast.count > 7 ? 0.042 : 0.055
        let cells = blast.cells + blast.arcs
        let share = Float(blast.gain) / Float(max(1, cells.count))
        let count = blast.count
        for (i, cell) in cells.enumerated() {
            let p = center(cell)
            let kind = i < blast.kinds.count ? blast.kinds[i] : .daemon
            let c = blast.good ? heated(tint(kind)) : simd_mix(tint(kind), Tint(0.35, 0.40, 0.50), Tint(repeating: 0.6))
            let delay = Self.breath + Float(i) * step
            pops.append(Pop(cell: cell, p: p, kind: kind, delay: delay, tint: c))
            schedule(delay) { [weak self] in
                guard let self else { return }
                pulse[cell] = 1.6
                recoilSpeed += 60 + Float(count) * 12
                ring(p, c, radius: cellSize * (0.8 + min(0.8, Float(i) * 0.1)), life: 0.36)
                burst(p, c, 10 + min(14, count * 2), 260 + Float(count) * 26)
                splinter(kind, at: p, c)
                wave(p, 0.25 + 0.07 * Float(min(8, i)), speed: 430, life: 0.35)
                shake = max(shake, 1.5 + Float(i) * 0.8)
                if hits {
                    bolts.append(Bolt(from: p, tint: c, share: share,
                                      bend: (p.x - core.x) * 0.9 + .random(in: -45...45),
                                      size: 1 + min(1.2, Float(count) * 0.12)))
                }
                onCue(.pop(index: i, count: count, cell: cell))
                guard i == cells.count - 1 else { return }
                if breached {
                    zoomGoal = 0.16
                    onCue(.finale(breached: true))
                } else if count >= 7 || blast.circuit {
                    onCue(.finale(breached: false))
                }
            }
        }
        for cell in blast.burned {
            let p = center(cell)
            pops.append(Pop(cell: cell, p: p, kind: .firewall, delay: Self.breath, tint: Colors.danger))
            schedule(Self.breath) { [weak self] in self?.burst(p, Colors.danger, 22, 360) }
        }
        fuse = Fuse(points: blast.cells.map(center), step: step, loop: blast.circuit)

        let end = Self.breath + Float(cells.count) * step
        let last = center(blast.cells.last ?? 0)
        let big = blast.good && (count >= 5 || blast.circuit)
        if blast.clutch && blast.note.isEmpty {
            say("CLUTCH ×1.5", at: nextHeadline(), colors.accent, 30, 1.1, rise: 14)
        }
        schedule(end * 0.6) { [weak self] in
            guard let self else { return }
            if inPoints && blast.gain > 0 { say("+\(blast.gain)", at: last - Vec(0, 26), big ? colors.accent : Tint(0.9, 1, 1),
                18 + CGFloat(min(26, Double(count) * 3.2))) }
            if !blast.note.isEmpty {
                let over = inPoints && blast.gain > 0
                say(blast.note, at: over ? nextHeadline() : last - Vec(0, 26), blast.good ? colors.accent : Tint(1, 0.62, 0.68),
                    blast.good ? 25 : 19, 1, rise: over ? 12 : 50)
            }
            if big {
                flash = 0.05 + 0.015 * Float(count)
                flashTint = blast.circuit ? colors.accent : colors.primary
                aberration = max(aberration, 0.8)
                wave(last, 0.6 + 0.08 * Float(count), speed: 760, life: 0.7)
            }
            guard !blast.clutch, state.job == nil else { return }
            if blast.circuit {
                say("CLOSED CIRCUIT", at: nextHeadline(), colors.accent, 26, 1.1, rise: 12)
            } else if count >= 7 {
                say(count >= 10 ? "GOD CHAIN" : "MEGA CHAIN", at: nextHeadline(), colors.primary, 26, 1, rise: 12)
            }
        }
        if breached { schedule(end + 0.32) { [weak self] in
            if let job = state.job { self?.finish(job) } else { self?.breachCore() }
        } }
    }

    func breachCore(_ words: String = "CORE BREACHED") {
        coreShown = 0
        coreAppear = -99
        shatterAge = 0
        glare = 1
        flash = 0.5
        flashTint = Colors.white
        aberration = 3
        shake = 24
        warpDrive = 1
        zoomGoal = 0.26
        schedule(0.22) { [weak self] in self?.zoomGoal = 0 }
        shatterCore()
        wave(core, 2.6, speed: 1000, life: 1.1)
        // Few enough that they do not melt into one white ball while time stands nearly still.
        for c in [colors.primary, colors.secondary, colors.accent] { burst(core, c, 20, 820, 1.2) }
        say(words, at: core, Colors.white, 30, 1.4, rise: 10)
        onCue(.coreBreached)
    }

    static func tumble(_ reach: Float) -> SIMD3<Float> {
        SIMD3(Float.random(in: -reach...reach), Float.random(in: -reach...reach), Float.random(in: -reach...reach))
    }

    /// The core comes apart in real pieces, and a few of them fly right past you.
    func shatterCore() {
        let radius = Float(layout.coreRadius)
        for i in 0..<(calm ? 10 : 30) {
            let a = Float(i) * 2.4, out = Vec(cos(a), sin(a)), close = i % 5 == 0
            let speed = Float.random(in: 220...640)
            shards.append(Shard(p: core + out * (radius * Float.random(in: 0.1...0.8)), v: out * speed,
                                angle: Self.tumble(3), spin: Self.tumble(7),
                                size: radius * .random(in: 0.10...0.34),
                                tint: [colors.primary, colors.secondary, Colors.white, colors.accent][i % 4],
                                life: .random(in: 0.8...1.5), gravity: 260, grow: close && !calm ? 3.2 : 0.4))
        }
    }

    /// Every kind breaks in its own way.
    func splinter(_ kind: BreachKind, at p: Vec, _ tint: Tint) {
        func chip(_ tint: Tint, _ size: Float, up: Float, gravity: Float, life: Float) {
            guard shards.count < 60 else { return }
            shards.append(Shard(p: p, v: Vec(.random(in: -190...190), .random(in: -1...0.35) * up),
                                angle: Self.tumble(3), spin: Self.tumble(9),
                                size: cellSize * size * .random(in: 0.7...1.3), tint: tint, life: life, gravity: gravity))
        }
        let few = calm ? 1 : 3
        switch kind {
        case .daemon:                       // splits into slivers of itself
            for _ in 0..<few { chip(tint, 0.15, up: 240, gravity: 320, life: 0.6) }
        case .armored:                      // heavy plates that drop
            let steel = simd_mix(tint, Tint(0.75, 0.82, 0.95), Tint(repeating: 0.7))
            for _ in 0..<(few + 2) { chip(steel, 0.24, up: 330, gravity: 1100, life: 0.85) }
        case .cache:                        // a fountain of coins
            for _ in 0..<(calm ? 5 : 18) {
                sparks.append(Spark(p: p, v: Vec(.random(in: -150...150), .random(in: -620 ... -260)),
                                    life: .random(in: 0.6...1.1), tint: tint, size: 1.7, gravity: 1300))
            }
        case .worm:                         // its beads roll apart
            for i in 0..<(calm ? 3 : 7) {
                let a = Float(i) / 7 * 2 * .pi
                sparks.append(Spark(p: p + Vec(cos(a), sin(a)) * cellSize * 0.25, v: Vec(cos(a), sin(a)) * 110,
                                    life: 0.7, tint: tint, size: 2.6, gravity: 420))
            }
        case .firewall:
            for _ in 0..<few { chip(Colors.danger, 0.2, up: 300, gravity: 500, life: 0.6) }
        case .packet, .segment, .key, .bar, .ice:
            for _ in 0..<(few + 1) { chip(tint, 0.18, up: 280, gravity: 700, life: 0.7) }
        case .port:
            break
        }
    }

    /// Time has slowed down for a kind you never met: point at it and name it.
    func introduce(_ node: BreachNode) {
        let p = center(node.cell), c = tint(node.kind)
        for i in 0..<3 {
            schedule(Float(i) * 0.10) { [weak self] in
                guard let self else { return }
                ring(p, c, radius: cellSize * (0.9 + 0.25 * Float(i)), life: 0.45)
            }
        }
        pulse[node.cell] = 1.6
        say(node.kind.title, at: p - Vec(0, cellSize * 0.72), c, 24, 2.0, rise: 6)
    }

    /// Rings around the boss: this is about you-know-who.
    func pointAtCore() {
        for i in 0..<3 {
            schedule(Float(i) * 0.12) { [weak self] in
                guard let self else { return }
                ring(core, corp?.tint ?? Colors.white, radius: Float(layout.coreRadius) * (1.5 + 0.35 * Float(i)), life: 0.5)
            }
        }
    }

    /// A cut line falls apart where it hung.
    func shatter(_ cells: [Int]) {
        var points = cells.map(center)
        if let finger, !points.isEmpty { points.append(finger) }
        for (a, b) in zip(points, points.dropFirst()) {
            for _ in 0..<9 {
                let k = Float.random(in: 0...1)
                sparks.append(Spark(p: a + (b - a) * k,
                                    v: Vec(.random(in: -95...95), .random(in: -210 ... -60)),
                                    life: .random(in: 0.5...0.9),
                                    tint: Bool.random() ? Colors.white : Colors.danger,
                                    size: 1.5, gravity: 900))
            }
        }
    }

    // MARK: Building blocks

    var cellSize: Float { Float(layout.cellSize(columns)) }
    var core: Vec { Vec(layout.core) }
    var boardCenter: Vec { Vec(CGPoint(x: layout.board.midX, y: layout.board.midY)) }
    /// The place for a big word. One that follows quickly goes above the last, so both can be read.
    func nextHeadline() -> Vec {
        headlineRow = time - headlineTime < 0.9 ? (headlineRow + 1) % 3 : 0
        headlineTime = time
        return Vec(CGPoint(x: layout.board.midX, y: layout.headlineY - 38 * layout.textScale * CGFloat(headlineRow)))
    }
    func center(_ cell: Int) -> Vec { Vec(layout.center(of: cell, columns: columns)) }

    func tint(_ kind: BreachKind) -> Tint {
        colors.of(kind)
    }

    func schedule(_ delay: Float, _ run: @escaping () -> Void) {
        later.append(Later(delay: delay, run: run))
    }

    func say(_ text: String, at p: Vec, _ tint: Tint, _ size: CGFloat, _ life: Double = 0.9,
                     rise: CGFloat = 60) {
        onText(FloatingText(text: text, x: CGFloat(p.x), y: CGFloat(p.y), color: Color(tint),
                            size: size * layout.textScale, life: life, rise: rise))
    }

    func burst(_ p: Vec, _ tint: Tint, _ count: Int, _ speed: Float, _ size: Float = 1) {
        for _ in 0..<(calm ? (count + 2) / 3 : count) {
            let a = Float.random(in: 0...(2 * .pi)), s = speed * .random(in: 0.25...1.15)
            sparks.append(Spark(p: p, v: Vec(cos(a), sin(a)) * s, life: .random(in: 0.28...0.78),
                                tint: Int.random(in: 0..<4) == 0 ? Colors.white : tint,
                                size: size * .random(in: 0.6...1.4)))
        }
        if sparks.count > 520 { sparks.removeFirst(sparks.count - 520) }
    }

    func ring(_ p: Vec, _ tint: Tint, radius: Float, life: Float = 0.32) {
        rings.append(Ring(p: p, tint: tint, radius: radius, life: life))
        if rings.count > 24 { rings.removeFirst() }
    }

    func wave(_ p: Vec, _ strength: Float, speed: Float = 620, life: Float = 0.6) {
        waves.append(Wave(p: p, strength: strength, speed: speed, life: life))
        if waves.count > 4 { waves.removeFirst() }
    }

    enum Shape: Int { case socket, node, glow, spark, ring, wire, core, sweep, dial, shard,
                          eye, light, port, heart, door, star, frost, hole }

    func put(_ shape: Shape, _ p: Vec, _ half: Vec, _ tint: Tint, alpha: Float = 1,
                     rotation: Float = 0, seed: Float = 0, extra: Float = 0,
                     _ p0: Float = 0, _ p1: Float = 0, _ p2: Float = 0, _ p3: Float = 0) {
        guard instances.count < NeonRenderer.maxInstances else { return }
        instances.append(NeonInstance(frame: SIMD4(p.x, p.y, half.x, half.y),
                                      info: SIMD4(rotation, Float(shape.rawValue), seed, extra),
                                      color: SIMD4(tint, alpha), params: SIMD4(p0, p1, p2, p3)))
    }

    func putSegment(_ shape: Shape, _ a: Vec, _ b: Vec, width: Float, pad: Float, _ tint: Tint,
                            alpha: Float = 1, seed: Float = 0, _ p0: Float = 0, _ p1: Float = 0, _ p2: Float = 0) {
        let d = b - a, length = simd_length(d)
        guard length > 2 || shape == .spark else { return }
        put(shape, (a + b) / 2, Vec(length / 2 + pad, width), tint, alpha: alpha,
            rotation: atan2(d.y, d.x), seed: seed, p0, p1, p2)
    }

    /// A piece of your line, in the equipped style.
    func putLine(_ a: Vec, _ b: Vec, _ tint: Tint, alpha: Float = 1, seed: Float, width: Float, arcs: Float) {
        putSegment(.wire, a, b, width: 22, pad: 3, tint, alpha: alpha, seed: seed, width, arcs, Float(wear.line))
    }

    // MARK: Frame

    /// Consume hit-pause: returns the slice of `dt` that game time may advance.
    func warpTime(_ dt: Float) -> Float {
        guard hitPause > 0 else { return dt }
        hitPause -= dt
        return dt * 0.12
    }

    /// What the tunnel, the core and the light need to know, whatever the mode.
    struct Mood {
        var layer = 0
        var boss = false
        var over = false
        var fever = false
        var ram: Double = 1
        var pull: Float = 0
        var hasBoard = true
        /// Campaign: the colour of the corp, and 0...1 how far its lights are off.
        var house: Tint?
        var gloom: Float = 0
    }

    /// A BREACH run, or with nil the idling world behind the menus.
    func frame(_ dt: Float, _ state: BreachSnapshot?) -> (NeonUniforms, [NeonInstance]) {
        guard let state else {
            moveIdle(dt)
            return frame(dt, Mood(layer: 1, hasBoard: false, house: corp?.tint)) {
                drawIdleCore($0)
                drawProps(dt)
            }
        }
        let mood = Mood(layer: state.layer, boss: state.isBoss, over: state.phase == .over, fever: state.fever > 0,
                        ram: state.phase == .play ? state.ramFraction : 1,
                        pull: state.holding ? 0.06 * Float(state.chain.count) : 0,
                        house: corp?.tint, gloom: job.gloom)
        marks.removeAll(keepingCapacity: true)
        isWarden = state.isBoss
        if let rule = state.rule { job.follow(rule, state, self, dt) }
        return frame(dt, mood) { tint in
            drawCore(state, tint, dt)
            drawBoard(state, dt)
            if let rule = state.rule { drawMarks(state, rule) }
            if !props.isEmpty { drawProps(dt) }
        }
    }

    /// Classic: the same stage, fed by the tap engine.
    func frame(_ dt: Float, classic state: SessionSnapshot, progress: Double) -> (NeonUniforms, [NeonInstance]) {
        columns = state.gridSize.columns
        let mood = Mood(layer: 1, boss: false, over: state.isGameOver, fever: state.feverActive,
                        ram: state.isGameOver ? 1 : state.ramFraction)
        return frame(dt, mood) { tint in
            drawClassic(state, progress, tint, dt)
        }
    }

    func frame(_ dt: Float, _ mood: Mood, draw: (Tint) -> Void) -> (NeonUniforms, [NeonInstance]) {
        time += dt
        beat = Float(AudioEngine.shared.beat)
        frameIndex += 1
        instances.removeAll(keepingCapacity: true)
        advance(dt, mood)
        // Work on a copy: running a step may schedule another one.
        for i in later.indices { later[i].delay -= dt }
        let due = later.filter { $0.delay <= 0 }
        later.removeAll { $0.delay <= 0 }
        due.forEach { $0.run() }

        let accent = simd_mix(colors.primary, colors.accent, Tint(repeating: fever))
        let hue = Float((mood.layer - 1) % 3) * 0.28
        let coreTint = mood.house.map { simd_mix($0, colors.accent, Tint(repeating: fever)) }
            ?? (mood.boss ? Colors.danger : simd_mix(accent, colors.secondary, Tint(repeating: hue)))

        draw(coreTint)
        drawEffects(dt)
        return (uniforms(mood, accent: accent, coreTint: coreTint), instances)
    }

    func advance(_ dt: Float, _ mood: Mood) {
        func decay(_ v: inout Float, _ rate: Float) { v *= exp(-dt * rate) }
        fever += (mood.fever ? 1 - fever : -fever) * min(1, dt * 7)
        let low = max(0, 1 - Float(mood.ram) / 0.3)
        danger += (low - danger) * min(1, dt * 4)
        warpDrive = max(0, warpDrive - dt * 0.62)
        warp += (warpDrive * (calm ? 0.3 : 1) - warp) * min(1, dt * 7)
        cameraZ += dt * (0.35 + fever * 1.6 + warp * 26 + mood.pull)
        // Light fades in real seconds: in slow motion it would sit in front of the very thing to look at.
        let real = dt / (1 - 0.75 * slow)
        flash *= exp(-real * 7)
        glare *= exp(-real * 5)
        decay(&aberration, 5)
        decay(&shake, 9)
        decay(&coreHit, 9)
        for i in pulse.indices { decay(&pulse[i], 6) }
        recoilSpeed += (-recoil * 900 - recoilSpeed * 26) * dt
        recoil = max(-14, min(14, recoil + recoilSpeed * dt))
        coreAppear = min(1, coreAppear + dt * 1.6)
        shatterAge += dt
        zoom += ((calm || isGentle ? 0 : zoomGoal) - zoom) * min(1, dt * 11)
        coreLook.follow(finger.map { ($0 - core) / max(200, Float(layout.board.width)) }, hit: coreHit, time: time, dt)
    }

    func drawCore(_ state: BreachSnapshot, _ tint: Tint, _ dt: Float) {
        guard coreAppear > 0 else { return }
        let radius = Float(layout.coreRadius)
        let ease = 1 - pow(1 - coreAppear, 3)
        let real = state.phase == .breach ? 0 : Float(state.coreFraction)
        if isSettled && state.phase == .play { coreShown += (real - coreShown) * min(1, dt * 10) }
        coreShown = max(real, coreShown)
        let jitter = Vec(.random(in: -3.5...3.5), .random(in: -3.5...3.5)) * coreHit
        let size = radius * ease * (1 + coreHit * 0.07) * swell
        if state.job != nil, let rule = state.rule {
            drawTarget(rule, core + jitter, size, ease)
        } else {
            drawSkin(core + jitter, size, tint, alpha: ease, shape: Float((state.layer - 1) % 4), isWarden: state.isBoss,
                     damage: 1 - coreShown, hit: coreHit)
        }
        let pending = min(coreShown, Float(state.pendingDamage) * perDamage)
        put(.dial, core, Vec(repeating: radius * 1.5 + 8), tint, coreShown, pending)
    }

    /// Menu screens move the camera: the core glides to its new place, or out of the way.
    func moveIdle(_ dt: Float) {
        guard let idle else { return }
        let k = 1 - exp(-dt * 6)
        layout.core.x += (idle.core.x - layout.core.x) * CGFloat(k)
        layout.core.y += (idle.core.y - layout.core.y) * CGFloat(k)
        idleScale += ((idle.showsCore ? 1 : 0) - idleScale) * k
    }

    /// A short burst of speed between menu screens.
    func surge(_ strength: Float) { warpDrive = max(warpDrive, strength) }

    /// The menu: a core that slowly changes shape, with nothing at stake.
    func drawIdleCore(_ tint: Tint) {
        guard idleScale > 0.02 else { return }
        let radius = min(Float(layout.coreRadius), 170) * idleScale
        let cycle = time.truncatingRemainder(dividingBy: 6)
        drawSkin(core, radius * swell, tint, alpha: idleScale, shape: floor(time / 6).truncatingRemainder(dividingBy: 4),
                 damage: 0.35 + 0.2 * sin(time * 0.7), hit: wear.core == .data ? exp(-cycle * 4) * 0.7 : 0)
    }

    /// The equipped core. `r` already swells on the beat. A Warden never dresses up: you should know it at a glance.
    func drawSkin(_ p: Vec, _ r: Float, _ tint: Tint, alpha: Float, shape: Float, isWarden: Bool = false,
                  damage: Float, hit: Float, wearing skin: CoreSkin.Look? = nil) {
        switch isWarden ? .data : skin ?? wear.core {
        case .data:
            put(.core, p, Vec(repeating: r * 1.4), tint, alpha: alpha, seed: 1, isWarden ? 0 : shape, damage, hit, isWarden ? 1 : 0)
        case let .boss(corp):
            var look = JobLook()
            look.gaze = coreLook.gaze
            look.lid = coreLook.lid
            look.bare = 0.45 + damage * 0.55
            look.door = max(0, damage - 0.25) * 1.1
            look.wheel = time * 0.25 + damage * 5
            look.heat = 0.1 + damage * 0.85
            // Mostly your own colour, so the board stays one picture.
            drawBoss(corp, p, r, alpha: alpha, damage: damage, hit: hit, look: look,
                     tint: simd_mix(tint, corp.tint, Tint(repeating: 0.35)))
        case .singularity:
            put(.hole, p, Vec(repeating: r * 2), tint, alpha: alpha, damage, hit)
        }
    }

    func drawBoard(_ state: BreachSnapshot, _ dt: Float) {
        let side = cellSize
        for cell in 0..<(state.columns * state.columns) {
            let node = state.node(at: cell)
            let base = node.map { $0.kind == .firewall ? Colors.danger : heated(tint($0.kind)) }
                ?? simd_mix(colors.dim, colors.accent, Tint(repeating: fever * 0.6))
            put(.socket, center(cell), Vec(repeating: side / 2 - 2), base, alpha: job.visible(cell, floor: 0.10),
                node == nil ? 0 : 1, node?.linked == true ? 1 : 0, pulse[cell], node?.kind == .firewall ? 1 : 0)
        }
        for sweep in state.sweeps {
            let lane = (Float(sweep.index) + 0.5) * side
            let origin = Vec(layout.board.origin), mid = Float(layout.board.width) / 2
            let p = sweep.axis == .row ? origin + Vec(mid, lane) : origin + Vec(lane, mid)
            let progress = min(1, Float(sweep.time / state.sweepWarn))
            let after = max(0, 1 - Float((sweep.time - state.sweepWarn) / state.sweepLive))
            put(.sweep, p, Vec(mid, side / 2), Colors.danger,
                rotation: sweep.axis == .row ? 0 : .pi / 2, progress, sweep.fired ? 1 : 0, after)
        }
        if let rule = state.rule { drawFloor(state, rule, dt) }
        if !state.chain.isEmpty { drawLine(state, side) }
        for node in state.nodes {
            if let rule = state.rule, drawPiece(node, state, rule, dt) { continue }
            drawNode(id: node.id, cell: node.cell, shape: node.kind, tint: tint(node.kind),
                     life: Float(node.lifeFraction), linked: node.linked, pulls: state.holding,
                     extra: tell(node, state), dt)
        }
        bodies = bodies.filter { $0.value.seen == frameIndex }
        if showsHint && state.phase == .play && !state.holding { drawHint(state) }
    }

    /// Fever gilds everything, but never so far that the kinds look alike.
    func heated(_ tint: Tint) -> Tint { simd_mix(tint, colors.accent, Tint(repeating: fever * 0.6)) }

    /// What a node gives away about its next move: an armored one opens a clamp for
    /// every link you hold, a worm coils up right before it hops.
    func tell(_ node: BreachNode, _ state: BreachSnapshot) -> Float {
        switch node.kind {
        case .armored: return node.shell ? min(1, Float(state.chain.count) / 2) : 1
        case .worm:    return node.linked ? 0 : max(0, 1 - Float(node.hop) / 0.25)
        default:       return 0
        }
    }

    func drawLine(_ state: BreachSnapshot, _ side: Float) {
        var points = state.chain.map(center)
        let heat = min(1, Float(points.count) / 8)
        // Gold strobe: this very instant is the clutch.
        let want = state.rule?.want ?? 0
        let wire = want > 0 ? countTint(points.count, want) : state.isSlowed ? Corp.halcyon.tint : state.clutchOpen
            ? simd_mix(colors.accent, Colors.white, Tint(repeating: 0.5 + 0.5 * sin(time * 60)))
            : simd_mix(simd_mix(colors.wire, Colors.white, Tint(repeating: 0.15)), colors.accent,
                       Tint(repeating: max(heat * 0.8, fever)))
        if let finger, state.holding { points.append(finger) }
        for i in points.indices.dropFirst() {
            let loose = finger != nil && state.holding && i == points.count - 1
            putLine(points[i - 1], points[i], wire, alpha: loose ? 0.6 : 1, seed: Float(i),
                    width: 1.6 + heat * 1.6, arcs: 0.6 + heat)
        }
        if let finger {
            put(.glow, finger, Vec(repeating: 70 + heat * 50), wire, alpha: 0.45 + heat * 0.35)
            if showsFinger {
                put(.glow, finger, Vec(repeating: 26), Colors.white, alpha: 0.9)
                put(.ring, finger, Vec(repeating: 17), Colors.white, alpha: 1, 0.80, 0.12)
            }
        }
        if state.chain.count >= state.circuitMin, state.rule?.job.rule != .courier {
            put(.ring, points[0], Vec(repeating: side * 0.62), colors.accent,
                alpha: 0.6 + 0.4 * sin(time * 12), 0.80 + 0.08 * sin(time * 8), 0.05)
        }
    }

    /// `size` is half a node in cells, `pace` how fast it moves to another one.
    func drawNode(id: Int, cell: Int, shape: BreachKind, tint: Tint, life: Float, linked: Bool,
                  pulls: Bool, extra: Float, size: Float = 0.56, pace: Float = 22, alpha: Float = 1, gilds: Bool = true,
                  set: Int? = nil,
                  _ dt: Float) {
        let home = center(cell), side = cellSize
        var body = bodies[id] ?? Body(p: home, kind: shape)
        if body.kind != shape {
            body.kind = shape
            body.appear = 0.4
        }
        // Daemons lean toward the finger, so the line feels magnetic.
        var target = home, near: Float = 0
        if let finger, pulls, shape != .firewall {
            let d = finger - home, reach = side * 1.75, distance = simd_length(d)
            if distance < reach {
                near = pow(1 - distance / reach, 2)
                if !calm { target += d * near * (linked ? 0.10 : 0.24) }
            }
        }
        body.appear = min(1, body.appear + dt * 5.5)
        body.p += (target - body.p) * (1 - exp(-dt * pace))
        body.seen = frameIndex
        bodies[id] = body

        let t = body.appear - 1
        let scale = body.appear < 1 ? 1 + 2.2 * t * t * t + 1.2 * t * t : 1
        let base = shape == .firewall ? Colors.danger : gilds ? heated(tint) : tint
        put(.node, body.p, Vec(repeating: side * (size + 0.07 * near)),
            simd_mix(base, Colors.white, Tint(repeating: near * 0.25)), alpha: alpha, seed: Float(abs(id % 512)) * 1.7, extra: extra,
            shape.look(in: set ?? wear.set), life, linked ? 1 : 0, max(0.01, scale))
    }

    // MARK: Classic modes

    func drawClassic(_ state: SessionSnapshot, _ progress: Double, _ tint: Tint, _ dt: Float) {
        if coreAppear > 0 {
            let radius = Float(layout.coreRadius), ease = 1 - pow(1 - coreAppear, 3)
            coreShown += (1 - Float(progress) - coreShown) * min(1, dt * 8)
            let jitter = Vec(.random(in: -3.5...3.5), .random(in: -3.5...3.5)) * coreHit
            drawSkin(core + jitter, radius * ease * (1 + coreHit * 0.07) * swell, tint, alpha: ease, shape: 1,
                     damage: 1 - coreShown, hit: coreHit)
            put(.dial, core, Vec(repeating: radius * 1.5 + 8), tint, 1 - coreShown, 0)
        }
        let half = cellSize / 2 - 2
        for cell in 0..<state.gridSize.cellCount {
            let node = state.nodes.first { $0.cellIndex == cell }
            let base = node.map { $0.type == .firewallBomb ? Colors.danger : heated(look($0).tint) }
                ?? (state.dmzZone.contains(cell) ? Colors.danger : simd_mix(colors.dim, colors.accent, Tint(repeating: fever * 0.6)))
            put(.socket, center(cell), Vec(repeating: half), base, node == nil ? 0 : 1,
                state.dmzZone.contains(cell) ? 0.7 : 0, pulse[cell], node?.type == .firewallBomb ? 1 : 0)
        }
        for node in state.nodes {
            let (shape, tint, extra) = look(node)
            let life = node.isPersistent ? 1 : Float(max(0, min(1, (node.expiresAt - state.elapsed) / node.lifespan)))
            drawNode(id: node.id.hashValue, cell: node.cellIndex, shape: shape, tint: tint, life: life,
                     linked: false, pulls: false, extra: extra, set: node.hasOwnSign ? 0 : nil, dt)
        }
        bodies = bodies.filter { $0.value.seen == frameIndex }
    }

    func look(_ node: GridNode) -> (shape: BreachKind, tint: Tint, extra: Float) {
        switch node.type {
        case .standardDaemon: return (.daemon, colors.primary, 0)
        case .armoredDaemon:  return (.armored, colors.armored, node.isBreached ? 0.5 : 0)   // one clamp per tap
        case .dataCache:      return (.cache, colors.cache, 0)
        case .wormDaemon:     return (.worm, colors.worm, 0)
        case .firewallBomb:   return (.firewall, Colors.danger, 0)
        case .powerUp:        return (.cache, Colors.white, 0)
        case .intrusion:      return (.armored, Colors.danger, 1)
        }
    }

    /// A tapped daemon goes up in one blast; the longer the clean streak, the harder.
    func strike(cell: Int, type: NodeType, streak: Double, points: Int) {
        let p = center(cell), heat = Float(streak)
        let kind: BreachKind = type == .dataCache ? .cache : type == .wormDaemon ? .worm : type == .armoredDaemon ? .armored : .daemon
        let c = simd_mix(tint(kind), colors.accent, Tint(repeating: max(heat, fever)))
        pops.append(Pop(cell: cell, p: p, kind: kind, delay: 0.02, tint: c))
        splinter(kind, at: p, c)
        pulse[cell] = 1.6
        ring(p, c, radius: cellSize * (0.75 + 0.35 * heat), life: 0.36)
        burst(p, c, 14 + Int(heat * 16), 300 + 180 * heat)
        wave(p, 0.25 + 0.3 * heat, speed: 430, life: 0.35)
        shake = max(shake, 1.5 + 3 * heat)
        recoilSpeed += 60 + 90 * heat
        bolts.append(Bolt(from: p, tint: c, share: 0, bend: (p.x - core.x) * 0.9 + .random(in: -45...45), size: 1.1 + heat * 0.8))
        say("+\(points)", at: p - Vec(0, cellSize * 0.3), c, 22 + CGFloat(streak) * 12, 0.7, rise: 40)
    }

    func crack(cell: Int, tint: Tint? = nil) {
        burst(center(cell), tint ?? colors.armored, 16, 260)
        pulse[cell] = 1
        shake = max(shake, 3)
    }

    /// A mistap or a daemon that got away.
    func miss(cell: Int) {
        burst(center(cell), Colors.danger, 10, 200)
        ring(center(cell), Colors.danger, radius: cellSize * 0.6)
        aberration = max(aberration, 0.5)
        shake = max(shake, 4)
    }

    /// The shield took the hit.
    func ward(cell: Int) {
        let p = center(cell)
        burst(p, colors.accent, 22, 300)
        ring(p, colors.accent, radius: cellSize * 1.1, life: 0.45)
        say("SHIELDED", at: p - Vec(0, 20), colors.accent, 17)
    }

    func explode(cell: Int) {
        let p = center(cell)
        burst(p, Colors.danger, 60, 620, 1.5)
        wave(p, 2, speed: 900, life: 0.9)
        flash = 0.5
        flashTint = Colors.danger
        aberration = 2
        shake = 20
    }

    /// A good thing for the whole board: fever, a power-up, a cleared objective.
    func rally(_ text: String, size: CGFloat = 24, strength: Float = 1.2, life: Double = 1.3) {
        flash = max(flash, 0.12 * strength)
        flashTint = colors.accent
        wave(boardCenter, strength, speed: 900, life: 0.9)
        say(text, at: core, colors.accent, size, life, rise: 12)
    }

    func note(_ text: String, danger: Bool = false) {
        say(text, at: core, danger ? Colors.danger : Colors.white, 17, 1.5, rise: 8)
    }

    func win() { breachCore() }

    // MARK: First run

    /// A ghost finger draws the verb on real daemons, on a path that misses every firewall.
    func drawHint(_ state: BreachSnapshot) {
        guard let path = hintPath(state) else { return }
        let cycle = (time * 0.55).truncatingRemainder(dividingBy: 1.35)
        let along = min(1.999, cycle * 2), leg = Int(along), f = along - Float(leg)
        let fade: Float = cycle > 1 ? max(0, 1 - (cycle - 1) * 4) : 0.85
        let tip = path[leg] + (path[leg + 1] - path[leg]) * f
        for i in 0...leg {
            let a = path[i], b = i == leg ? tip : path[i + 1]
            let dots = Int(simd_length(b - a) / 11)
            for k in 0..<max(1, dots) {
                put(.glow, a + (b - a) * Float(k) / Float(max(1, dots)), Vec(repeating: 4), Colors.white, alpha: fade * 1.6)
            }
        }
        put(.glow, tip, Vec(repeating: 30), Colors.white, alpha: fade * 0.5)
        put(.ring, tip, Vec(repeating: 20), Colors.white, alpha: fade, 0.80, 0.09)
    }

    func hintPath(_ state: BreachSnapshot) -> [Vec]? {
        let walls = state.nodes.filter { $0.kind == .firewall }.map { center($0.cell) }
        let goals = state.nodes.filter { $0.kind != .firewall && !$0.shell }.map { center($0.cell) }
        let radius = cellSize * 0.45
        func clear(_ a: Vec, _ b: Vec) -> Bool {
            let d = b - a
            return walls.allSatisfy { w in
                let t = max(0, min(1, simd_dot(w - a, d) / max(1, simd_length_squared(d))))
                return simd_length(a + d * t - w) > radius
            }
        }
        for i in goals.indices {
            for j in goals.indices where j != i && clear(goals[i], goals[j]) {
                for k in goals.indices where k != i && k != j && clear(goals[j], goals[k]) {
                    return [goals[i], goals[j], goals[k]]
                }
            }
        }
        return nil
    }

    // MARK: Effects

    func drawEffects(_ dt: Float) {
        if shatterAge < 1.2 {
            let k = shatterAge / 1.2, r = Float(layout.coreRadius)
            put(.ring, core, Vec(repeating: r * 5), colors.primary, alpha: (1 - k) * 1.6, k, 0.05)
            put(.glow, core, Vec(repeating: r * 6 * (0.4 + k)), Colors.white, alpha: glare * 1.3)
        }
        drawFuse(dt)

        for i in rings.indices { rings[i].t += dt / rings[i].life }
        rings.removeAll { $0.t >= 1 }
        for r in rings {
            let k = 1 - pow(1 - r.t, 3), left = 1 - r.t
            put(.ring, r.p, Vec(repeating: r.radius * (0.35 + 0.65 * k) * 1.1), r.tint,
                alpha: left * left * 1.3, 0.9, 0.03 + 0.05 * left)
        }

        let side = cellSize
        for i in pops.indices { pops[i].age += dt }
        pops.removeAll { $0.age > $0.delay + 0.10 }
        for pop in pops {
            let k = max(0, (pop.age - pop.delay) / 0.10), tension = min(1, pop.age / Self.breath)
            if k > 0 {
                put(.glow, pop.p, Vec(repeating: side * (0.5 + k * 0.5)), Colors.white, alpha: 1.8 * (1 - k))
            }
            if k < 0.6 {
                put(.node, pop.p, Vec(repeating: side * 0.56),
                    simd_mix(pop.tint, Colors.white, Tint(repeating: 0.35 * tension)), seed: Float(pop.cell) * 2.3,
                    extra: pop.kind == .worm ? 0 : 1, pop.kind.look(in: wear.set), 1, 1, 1 - 0.22 * tension + k)
            }
        }

        drawBolts(dt)

        for i in sparks.indices {
            let drag = exp(-dt * 3.4)
            sparks[i].age += dt
            sparks[i].v *= drag
            sparks[i].v.y += dt * sparks[i].gravity
            sparks[i].p += sparks[i].v * dt
        }
        sparks.removeAll { $0.age >= $0.life }
        for s in sparks {
            put(.spark, s.p, Vec((5 + simd_length(s.v) * 0.045) * s.size, 3.4 * s.size), s.tint,
                alpha: (1 - s.age / s.life) * 1.8, rotation: atan2(s.v.y, s.v.x))
        }

        for i in shards.indices {
            shards[i].age += dt
            shards[i].v *= exp(-dt * 0.9)
            shards[i].v.y += dt * shards[i].gravity
            shards[i].p += shards[i].v * dt
            shards[i].angle += shards[i].spin * dt
        }
        shards.removeAll { $0.age >= $0.life }
        for s in shards {
            let k = s.age / s.life, size = s.size * (1 + s.grow * k * k)
            put(.shard, s.p, Vec(size * 0.62, size), s.tint, alpha: min(1, (1 - k) * 2.5),
                rotation: s.angle.z, s.angle.x, s.angle.y, 0)
        }

        for i in waves.indices { waves[i].age += dt }
        waves.removeAll { $0.age > $0.life }
        for w in waves {
            let k = 1 - w.age / w.life, r = w.age * w.speed
            guard r > 4 else { continue }
            put(.ring, w.p, Vec(repeating: r * 1.05), w.strength > 1 ? Colors.white : colors.primary,
                alpha: k * k * 0.5 * min(1, w.strength), 0.95, min(0.4, 7 / r))
        }
    }

    /// The line burns up link by link, in the order it was drawn.
    func drawFuse(_ dt: Float) {
        guard var fuse else { return }
        fuse.age += dt
        let points = fuse.points, k = min(1, fuse.age / Self.breath)
        var alive = false
        for i in 1..<max(1, points.count + (fuse.loop ? 1 : 0)) where fuse.age <= Self.breath + Float(i) * fuse.step {
            alive = true
            putLine(points[i - 1], points[i % points.count], simd_mix(colors.accent, Colors.white, Tint(repeating: k)),
                    alpha: 1 + k * 0.6, seed: Float(i), width: 2 + k * 3, arcs: 1.8 * (1 - k))
        }
        self.fuse = alive ? fuse : nil
    }

    func drawBolts(_ dt: Float) {
        for i in bolts.indices { bolts[i].t += dt / 0.30 }
        let radius = Float(layout.coreRadius)
        // Nothing hits a black hole: it swallows, in a spiral.
        let falls = wear.core == .singularity && corp == nil && !isWarden
        for bolt in bolts where bolt.t >= 1 && coreAppear > 0 {
            coreHit = min(1, coreHit + 0.3)
            coreShown = max(0, coreShown - bolt.share * perDamage)
            if !falls { burst(core + Vec(.random(in: -0.5...0.5), .random(in: -0.5...0.5)) * radius, bolt.tint, 5, 300, 0.9) }
            onCue(.coreHit)
        }
        bolts.removeAll { $0.t >= 1 }
        for bolt in bolts {
            func position(_ t: Float) -> Vec {
                let u = t * t * (1.6 - 0.6 * t)
                if falls {
                    let d = bolt.from - core, a = atan2(d.y, d.x) + u * u * 4
                    return core + Vec(cos(a), sin(a)) * simd_length(d) * (1 - u)
                }
                let p = bolt.from + (core - bolt.from) * u
                return Vec(p.x + bolt.bend * sin(u * .pi) * 0.6, p.y)
            }
            for j in 0..<5 {
                let t0 = max(0, bolt.t - Float(j) * 0.055)
                putSegment(.spark, position(max(0, t0 - 0.06)), position(t0),
                           width: 5 * bolt.size * (1 - Float(j) * 0.15), pad: 8, bolt.tint,
                           alpha: 2.4 - Float(j) * 0.4)
            }
            put(.glow, position(bolt.t), Vec(repeating: 30 * bolt.size), bolt.tint, alpha: 1.2)
        }
    }

    func uniforms(_ mood: Mood, accent: Tint, coreTint: Tint) -> NeonUniforms {
        let still: Float = calm ? 0 : isGentle ? 0.25 : 1
        let shakeX = Float.random(in: -0.5...0.5) * shake * still
        let shakeY = (Float.random(in: -0.5...0.5) * shake + recoil) * still
        var u = NeonUniforms()
        u.res = SIMD4(Float(layout.size.width), Float(layout.size.height), time, slow)
        u.primary = SIMD4(accent, 1)
        u.secondary = SIMD4(colors.secondary, 1)
        u.accent = SIMD4(colors.accent, 1)
        u.background = SIMD4(colors.background, 1)
        let lights = 1 - 0.72 * mood.gloom
        u.coreTint = SIMD4(coreTint * lights, 1)
        let wall = 0.25 + 0.25 * Float(mood.layer % 3)
        u.wallTint = mood.house.map { SIMD4(simd_mix($0, colors.secondary, Tint(repeating: 0.45)) * lights, 1) }
            ?? SIMD4(simd_mix(mood.boss ? Colors.danger : colors.dim, colors.secondary, Tint(repeating: wall)), 1)
        u.core = SIMD4(core.x + shakeX * 0.4, core.y + shakeY * 0.4, Float(layout.coreRadius) * 1.5, zoom)
        // The light behind the core swells with it.
        u.coreTint.w = 1 + (calm ? 0.3 : 0.8) * beat
        let half = Float(layout.board.width) / 2
        u.board = SIMD4(boardCenter.x, mood.hasBoard ? boardCenter.y : Float(layout.size.height) * 3, half, half)
        u.motion = SIMD4(time, cameraZ, warp, fever)
        u.state = SIMD4(danger * (0.75 + 0.25 * sin(time * 7)), Float(mood.layer), shakeX, shakeY)
        func packed(_ i: Int) -> SIMD4<Float> {
            guard waves.indices.contains(i) else { return .zero }
            let w = waves[i]
            return SIMD4(w.p.x, w.p.y, w.age * w.speed, w.strength * (1 - w.age / w.life) * (calm ? 0.2 : 1))
        }
        u.waves = (packed(0), packed(1), packed(2), packed(3))
        u.fx = SIMD4(aberration * (calm ? 0.2 : 1), flash * (calm ? 0.3 : isGentle ? 0.4 : 1), time,
                     mood.over ? 0.55 : 0)
        u.flash = SIMD4(flashTint, 1)
        return u
    }
}

/// A word that pops up over the stage. SwiftUI animates it once and drops it.
struct FloatingText: Identifiable {
    let id = UUID()
    let text: String
    let x, y: CGFloat
    let color: Color
    let size: CGFloat
    let life: Double
    let rise: CGFloat
    /// How large it is when it lands. A sentence does not need the punch of a number.
    var landing: CGFloat { text.count > 6 ? 1.2 : 1.55 }
}

extension SIMD2 where Scalar == Float {
    init(_ point: CGPoint) { self.init(Float(point.x), Float(point.y)) }
}

extension Color {
    /// RGB as shader input.
    var tint: Tint {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return Tint(Float(r), Float(g), Float(b))
    }

    init(_ tint: Tint) { self.init(red: Double(tint.x), green: Double(tint.y), blue: Double(tint.z)) }
}

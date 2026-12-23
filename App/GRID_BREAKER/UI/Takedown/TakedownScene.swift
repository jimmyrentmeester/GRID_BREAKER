import SwiftUI
import simd

// What the campaign adds to the BREACH scene: the bosses, the pieces of each rule on the
// floor, and an effect for everything a rule reports. Like the rest of the scene it only
// follows the engine; nothing here decides anything.

extension Corp {
    var tint: Tint {
        switch self {
        case .halcyon: return Tint(0.36, 0.72, 1)
        case .helix:   return Tint(0.45, 1, 0.30)
        case .aurum:   return Tint(1, 0.70, 0.18)
        case .kryos:   return Tint(0.62, 0.86, 1)
        }
    }

    var color: Color { Color(tint) }
}

extension BreachKind {
    /// The shape in the shader. A packet looks like the cache it is, a segment like a daemon.
    var look: Float {
        switch self {
        case .packet:  return Float(BreachKind.cache.rawValue)
        case .segment: return Float(BreachKind.daemon.rawValue)
        default:       return Float(rawValue)
        }
    }

    /// The same shape, dressed in a set of daemons. The campaign's own pieces have only one look.
    func look(in set: Int) -> Float { look < 5 ? look + 100 * Float(set) : look }
}

extension BreachEvent.CutReason {
    var word: String {
        switch self {
        case .wall:    return "CUT"
        case .sweep:   return "TRACED"
        case .light:   return "SPOTTED"
        case .bite:    return "BITTEN"
        case .overrun: return "OVERRUN"
        case .cold:    return "YOU MOVED"
        }
    }
}

/// A number or word that lies on the board or on a boss, drawn by the stage view.
struct StageMark {
    var text: String
    var at: Vec
    var size: CGFloat
    var tint = BreachScene.Colors.white
    var glow: Tint
}

/// A boss or a piece that belongs to a part of a menu screen.
struct StageProp: Equatable, Identifiable {
    enum Kind: Equatable {
        /// `guards`: which of the three defences still circle it.
        case boss(Corp, damage: Float, guards: [Bool])
        case piece(BreachKind, Tint)
        // The Loadout: a sample of a line, of a set of daemons, of a core and of a palette.
        case line(TrailSkin)
        case daemons(Int)
        case core(CoreSkin.Look)
        case palette(Palette)
    }
    var id: String
    var kind: Kind
    var frame: CGRect
    var alpha: Float = 1
}

/// Smoothed values behind the campaign's moving parts.
struct JobLook {
    private var shownAt: [Float] = []
    private(set) var gloom: Float = 0
    var sincePing: Float = 9
    /// ARGUS: eyelids and gaze. HYDRA: how bare the heart is. MIDAS: door and wheel. ZERO: heat.
    var lid: Float = 1, bare: Float = 0, door: Float = 0, wheel: Float = 0, heat: Float = 0
    var gaze = Vec.zero
    var wheelGoal: Float = 0
    var frost: Float = 0, frozen: Float = 0
    /// How long each menu prop has been there, and where its guards were last frame.
    var appear: [String: Float] = [:]
    var guards: [String: [(at: Vec, up: Bool)]] = [:]

    @MainActor
    mutating func follow(_ rule: JobRule, _ state: BreachSnapshot, _ scene: BreachScene, _ dt: Float) {
        func ease(_ v: inout Float, _ goal: Float, _ rate: Float) { v += (goal - v) * min(1, dt * rate) }
        let corp = rule.job.corp, open = rule.open > 0
        sincePing += dt
        ease(&gloom, rule.isDark ? 1 : 0, 3)
        ease(&lid, corp == .halcyon && open ? 0 : 1, 14)
        ease(&bare, corp == .helix && open ? 1 : 0, 6)
        ease(&door, corp == .aurum && open ? 1 : 0, 7)
        ease(&heat, Float(rule.heat) / 4, 5)
        if let lock = rule.lock, !lock.ids.isEmpty {
            let drawn = lock.ids.filter { id in state.nodes.contains { $0.id == id && $0.linked } }.count
            wheelGoal = Float(drawn) * 1.05 + Float(lock.lit) * 0.25
        }
        ease(&wheel, wheelGoal, 10)

        var goal = Vec(sin(scene.time * 0.7) * 0.4, 0.3)
        if let finger = scene.finger, state.holding {
            goal = Vec((finger.x - scene.core.x) / Float(scene.layout.size.width) * 1.7,
                       min(1, (finger.y - scene.core.y) / Float(scene.layout.size.height) * 1.6))
        } else if let light = rule.lights?.list.first {
            goal = Vec((scene.point(light.x, light.y).x - scene.core.x) / Float(scene.layout.size.width) * 1.5, 0.45)
        }
        gaze += (goal - gaze) * min(1, dt * 9)

        // Cold creeps in from the edges before it snaps.
        var creep: Float = 0
        if let cold = rule.cold {
            if cold.state == .frozen { frozen = 1 } else { frozen *= exp(-dt * 7) }
            creep = cold.state == .warning ? Float(cold.timer) : cold.state == .frozen ? 1.15 : 0
        }
        ease(&frost, creep, creep > frost ? 9 : 5)

        guard rule.isDark else { shownAt = []; return }
        let pulse = exp(-sincePing * 1.5), reach = scene.cellSize
        let line = state.nodes.filter(\.linked).map { scene.center($0.cell) }
        shownAt = (0..<state.columns * state.columns).map { cell in
            let at = scene.center(cell)
            var v = pulse
            if let finger = scene.finger, state.holding { v = max(v, 1.25 - simd_distance(finger, at) / (reach * 1.55)) }
            for p in line { v = max(v, 1.05 - simd_distance(p, at) / (reach * 1.3)) }
            return min(1, v)
        }
    }

    /// How much of a cell you can see. All of it, unless the lights are off.
    func visible(_ cell: Int, floor: Float) -> Float {
        shownAt.indices.contains(cell) ? max(floor, shownAt[cell]) : 1
    }
}

extension BreachScene {
    private static let gold = Corp.aurum.tint, frost = Corp.kryos.tint
    private static let ember = Tint(1, 0.52, 0.16), bareHeart = Tint(1, 0.16, 0.34)
    private static let pale = Tint(0.80, 0.92, 1)
    /// Behind numbers that lie on something bright.
    private static let shade = Tint(0.06, 0.02, 0.04)

    /// Engine coordinates (cells) to the screen.
    func point(_ x: Double, _ y: Double) -> Vec {
        Vec(CGPoint(x: layout.board.minX + x * layout.cellSize(columns), y: layout.board.minY + y * layout.cellSize(columns)))
    }

    private var bossTop: Vec { core - Vec(0, Float(layout.coreRadius) * 1.05) }

    private func mix(_ a: Tint, _ b: Tint, _ t: Float) -> Tint { simd_mix(a, b, Tint(repeating: t)) }

    private func shine(_ light: Float, _ tint: Tint) {
        flash = light
        flashTint = tint
    }

    private func headlineSay(_ text: String, _ tint: Tint, _ size: CGFloat = 28) {
        say(text, at: nextHeadline(), tint, size, 1.15, rise: 14)
    }

    // MARK: What a rule reports

    func handle(_ event: JobEvent, _ state: BreachSnapshot) {
        let side = cellSize, radius = Float(layout.coreRadius)
        switch event {
        case .stasis:
            hitPause = calm ? 0.05 : 0.35
            shine(0.3, Self.frost)
            wave(boardCenter, 1.8)
            headlineSay("STASIS", Self.frost, 40)

        case let .packetDropped(cell):
            ring(center(cell), Colors.white, radius: side)
            say("PACKET LOST", at: center(cell) - Vec(0, 20), Tint(1, 0.6, 0.65), 17)
        case .delivered:
            schedule(0.3) { [weak self] in self?.nudge(0.6) }
        case .click:
            schedule(0.35) { [weak self] in
                guard let self else { return }
                nudge(1)
                aberration = 0.7
                ring(core, colors.accent, radius: radius * 1.5, life: 0.5)
                burst(core, colors.accent, 22, 360)
            }
        case .jammed:
            schedule(0.2) { [weak self] in self.map { $0.shake = max($0.shake, 5) } }
        case .blinked:
            headlineSay("IT BLINKED", Corp.halcyon.tint)
        case .shieldDown:
            schedule(0.35) { [weak self] in
                guard let self else { return }
                headlineSay("SHIELD DOWN", colors.accent)
                burst(core, Self.pale, 50, 560, 1.4)
                wave(core, 1.2)
            }
        case .shieldUp:
            ring(core, Self.pale, radius: radius * 1.9, life: 0.6)

        case .ping:
            job.sincePing = 0
            wave(boardCenter, 0.5, speed: 520, life: 0.9)
        case let .overrun(cells):
            for cell in cells { burst(center(cell), Colors.danger, 16, 420, 1.2) }
            shine(0.4, Colors.danger)
            shake = 18
            aberration = 2
            hitPause = 0.1
            say("OVERRUN", at: boardCenter, Colors.danger, 40, 1.1)
            say("−6s RAM", at: boardCenter + Vec(0, 38 * Float(layout.textScale)), Tint(1, 0.7, 0.7), 20, 1.1)
        case let .hatched(cell):
            burst(center(cell), colors.worm, 16, 240)
            ring(center(cell), colors.worm, radius: side)
        case let .clanked(cell):
            ring(center(cell), Tint(0.7, 0.8, 0.8), radius: side * 0.6)
            burst(center(cell), Tint(0.7, 0.9, 0.8), 6, 160, 0.7)
        case .exposed:
            schedule(0.45) { [weak self] in
                guard let self else { return }
                shine(0.3, Self.bareHeart)
                wave(core, 2, speed: 900, life: 0.9)
                shake = 14
                headlineSay("HEART EXPOSED", Self.bareHeart)
            }
        case .regrown:
            headlineSay("IT GROWS BACK", colors.worm, 24)
        case .fed:
            ring(core, colors.worm, radius: radius * 1.8, life: 0.6)
            headlineSay("FED BY ITS BROOD", colors.worm, 20)

        case let .keyShown(cell, _):
            pulse[cell] = 1.4
            ring(center(cell), Self.gold, radius: side * 0.8, life: 0.4)
        case let .wrongKey(cell):
            guard let cell else { break }
            burst(center(cell), Colors.danger, 16, 280)
            say("WRONG KEY", at: center(cell) - Vec(0, 24), Colors.danger, 20)
            shake = max(shake, 6)
        case .vaultOpened:
            schedule(0.4) { [weak self] in
                guard let self else { return }
                shine(0.35, Self.gold)
                wave(core, 1.9, speed: 900, life: 0.9)
                burst(core, Self.gold, 70, 640, 1.5)
                shake = 12
                headlineSay("VAULT OPEN", Self.gold, 30)
            }
        case .vaultShut:
            shake = max(shake, 8)
            ring(core, Self.gold, radius: radius * 1.6, life: 0.5)
            headlineSay("LOCKED AGAIN", Tint(1, 0.8, 0.6), 20)

        case let .froze(cell):
            ring(center(cell), Self.frost, radius: side * 0.7)
        case let .chipped(cell):
            burst(center(cell), Self.frost, 12, 240)
        case let .melted(cell):
            burst(center(cell), Self.frost, 26, 380, 1.2)
            burst(center(cell), Self.ember, 8, 200)
            wave(center(cell), 0.5, speed: 460, life: 0.4)
        case .chill:
            if !state.isBoss || state.holding { headlineSay("FREEZING", Self.frost, 22) }
        case .snapped:
            shine(0.22, Self.frost)
            wave(boardCenter, 1.1, speed: 900, life: 0.7)
            headlineSay("HOLD STILL", Colors.white, 30)
        case let .thawed(held):
            burst(boardCenter, Self.frost, 30, 520, 1.1)
            guard held, let m = state.rule?.cold?.multiplier else { break }
            headlineSay("NOW LET GO ×\(m)", colors.accent)
            wave(boardCenter, 0.9)
        case let .burned(heat):
            schedule(0.45) { [weak self] in
                guard let self else { return }
                burst(core, Self.ember, 10 + heat * 8, 300 + Float(heat) * 70, 1.2)
                ring(core, Self.ember, radius: radius * (1 + 0.15 * Float(heat)), life: 0.5)
            }
        case .cooled:
            ring(core, Self.frost, radius: radius * 1.3, life: 0.6)

        case let .stage(stage):
            schedule(0.5) { [weak self] in
                guard let self, let corp else { return }
                shine(0.35, Colors.danger)
                shake = 16
                aberration = 1.6
                wave(core, 1.8, speed: 900, life: 0.9)
                headlineSay(corp.rage(stage), Colors.danger, 24)
            }
        case .eyeOpened, .slithered, .drifted, .won:
            break
        }
    }

    /// The target takes a hit that is not a flying bolt.
    private func nudge(_ force: Float) { coreHit = max(coreHit, force) }

    func barGone(_ cell: Int) {
        burst(center(cell), Tint(0.6, 0.5, 0.3), 8, 120, 0.8)
        say("GONE", at: center(cell), Tint(1, 0.62, 0.5), 15, 0.7, rise: 24)
    }

    /// The last hit of a job. A boss gets a longer goodbye.
    func finish(_ target: TakedownJob) {
        breachCore(target.isBoss ? "\(target.name) IS DOWN" : "JOB DONE")
        guard target.isBoss else { return }
        flash = 0.8
        shake = 32
        hitPause = calm ? 0 : 0.6
        for tint in [target.corp.tint, colors.secondary, colors.accent] { burst(core, tint, 60, 820, 1.9) }
    }

    func taunt(_ words: String, _ tint: Tint) { say(words, at: bossTop, tint, 19, 1.9, rise: 10) }

    // MARK: The target

    /// ARGUS, HYDRA, MIDAS and ZERO, as they float above the board and in the menus.
    func drawBoss(_ who: Corp, _ p: Vec, _ r: Float, alpha: Float, damage: Float, hit: Float, look: JobLook,
                  tint: Tint? = nil) {
        let tint = tint ?? who.tint
        switch who {
        case .halcyon:
            put(.eye, p, Vec(repeating: r * 1.52), mix(tint, Colors.danger, damage * 0.45), alpha: alpha, seed: damage,
                look.gaze.x, look.gaze.y, look.lid, hit)
        case .helix:
            put(.heart, p, Vec(repeating: r * 1.72), tint, alpha: alpha, look.bare, hit, damage, 2.2 + look.bare * 3)
        case .aurum:
            put(.door, p, Vec(repeating: r * 1.42), tint, alpha: alpha, look.door, hit, damage, look.wheel)
        case .kryos:
            put(.star, p, Vec(repeating: r * 1.62), tint, alpha: alpha, look.heat, hit, damage)
        }
    }

    func drawTarget(_ rule: JobRule, _ p: Vec, _ r: Float, _ alpha: Float) {
        let corp = rule.job.corp
        if rule.job.isBoss {
            drawBoss(corp, p, r * 1.02, alpha: alpha, damage: 1 - coreShown, hit: coreHit, look: job)
        } else {
            put(.core, p, Vec(repeating: r * 1.4), mix(corp.tint, colors.primary, 0.25), alpha: alpha, seed: 1,
                Float((rule.job.id - 1) % 4), 1 - coreShown, coreHit)
        }
        guard rule.shieldOn else { return }
        for i in 0..<3 {
            let f = Float(i)
            put(.ring, core, Vec(repeating: r * (1.24 + 0.09 * f)), Tint(0.75, 0.90, 1),
                alpha: 0.24 + 0.12 * sin(time * 3 + f * 2), 0.93, 0.022)
        }
    }

    // MARK: The floor

    /// Everything that lies under the line: lights, moving rows, the order of the keys, frost, cords.
    func drawFloor(_ state: BreachSnapshot, _ rule: JobRule, _ dt: Float) {
        let side = cellSize, width = Float(layout.board.width), ice = Corp.halcyon.tint
        for light in rule.lights?.list ?? [] where light.on {
            let p = point(light.x, light.y), seen = Float(rule.lights?.seen ?? 0)
            put(.light, p, Vec(repeating: Float(light.radius) * side * 1.12),
                light.chases ? mix(ice, Colors.white, 0.35) : Tint(1, 0.95, 0.78), seen)
            guard light.chases else { continue }
            let d = p - core
            put(.glow, (p + core) / 2, Vec(simd_length(d) / 2, side * 0.55), ice, alpha: 0.22 + 0.3 * seen, rotation: atan2(d.y, d.x))
        }
        if let seen = rule.lights?.seen { danger = max(danger, Float(seen)) }

        if let floor = rule.floor {
            let held = Set(state.nodes.filter(\.linked).map { $0.cell / state.columns })
            let near = Float(floor.timer / floor.every), left = Float(layout.board.minX)
            for row in 0..<state.columns {
                let y = Float(layout.board.minY) + (Float(row) + 0.5) * side, way = Float(floor.way(row))
                if held.contains(row) {
                    put(.glow, Vec(core.x, y), Vec(width / 2, side / 2), colors.primary, alpha: 0.35)
                    continue
                }
                for i in 0..<3 {
                    let f = (Float(i) / 3 + time * 0.16).truncatingRemainder(dividingBy: 1)
                    let x = left + (way > 0 ? f : 1 - f) * width, alpha = sin(f * .pi) * (0.35 + 0.9 * near * near)
                    for q: Float in [-1, 1] {
                        put(.spark, Vec(x - way * side * 0.07, y + q * side * 0.07), Vec(side * 0.12, 2.6), Self.frost,
                            alpha: alpha, rotation: q * way * -0.8)
                    }
                }
            }
        }

        if let lock = rule.lock, lock.isShown, lock.lit > 1 {
            let keys = lock.ids.prefix(lock.lit).compactMap { id in state.nodes.first { $0.id == id } }.map { center($0.cell) }
            for (i, pair) in zip(keys, keys.dropFirst()).enumerated() { cord(pair.0, pair.1, Self.gold, 0.55, 1.8, 0.2, i) }
        }

        if job.frost > 0.02 {
            put(.frost, boardCenter, Vec(repeating: width / 2), Self.frost, job.frost, job.frozen)
        }

        for snake in rule.snakes {
            let ids = snake.ids + (snake.head.map { [$0] } ?? [])
            let parts = ids.compactMap { id in state.nodes.first { $0.id == id } }
            for i in parts.indices.dropFirst() {
                cord(spot(parts[i - 1]), spot(parts[i]), i == parts.count - 1 && snake.head != nil ? Colors.danger : colors.worm,
                     0.75 * job.visible(parts[i].cell, floor: 0.12), 3.2, 0.25, i)
            }
        }

        if rule.job.rule == .infection {        // spores hang together
            let spores = state.nodes.filter { $0.kind == .firewall }
            for (i, a) in spores.enumerated() {
                for b in spores[(i + 1)...] where abs(a.cell / state.columns - b.cell / state.columns)
                    + abs(a.cell % state.columns - b.cell % state.columns) == 1 {
                    cord(center(a.cell), center(b.cell), Colors.danger, 0.4, 1.6, 0.5, a.cell)
                }
            }
        }
    }

    private func spot(_ node: BreachNode) -> Vec { bodies[node.id]?.p ?? center(node.cell) }

    private func cord(_ a: Vec, _ b: Vec, _ tint: Tint, _ alpha: Float, _ width: Float, _ arc: Float, _ seed: Int) {
        putSegment(.wire, a, b, width: 22, pad: 3, tint, alpha: alpha, seed: Float(seed), width, arc)
    }

    /// A line that must have an exact length: gold when it fits, red when it is too long.
    func countTint(_ count: Int, _ want: Int) -> Tint {
        if count == want { return mix(colors.accent, Colors.white, 0.5 + 0.5 * sin(time * 22)) }
        return count > want ? mix(Colors.danger, Colors.white, 0.2) : mix(colors.wire, Colors.white, 0.15)
    }

    // MARK: Pieces

    /// Draws a node the way its rule wants it. False: nothing special, draw it as in a run.
    func drawPiece(_ node: BreachNode, _ state: BreachSnapshot, _ rule: JobRule, _ dt: Float) -> Bool {
        let side = cellSize, home = center(node.cell), carrying = state.carriesPacket
        let life: Float = node.isEndless ? -1 : Float(node.lifeFraction)
        // A row that slides off one side comes back in on the other.
        if rule.floor != nil, let body = bodies[node.id], abs(home.x - body.p.x) > Float(layout.board.width) / 2 {
            bodies[node.id]?.p.x = home.x < body.p.x ? Float(layout.board.minX) - side / 2 : Float(layout.board.maxX) + side / 2
        }
        func draw(_ tint: Tint, _ life: Float, size: Float, alpha: Float = 1, pulls: Bool = false, extra: Float = 0, gilds: Bool = false) {
            drawNode(id: node.id, cell: node.cell, shape: node.kind, tint: tint, life: life, linked: node.linked, pulls: pulls,
                     extra: extra, size: size, pace: node.isFixed ? 13 : 22, alpha: alpha, gilds: gilds, dt)
        }
        switch node.kind {
        case .port:
            put(.port, home, Vec(repeating: side * 0.5), colors.accent, 1, carrying ? 1 : 0.25)
        case .packet:
            put(.port, home, Vec(repeating: side * 0.54), Self.pale, -1, carrying ? 0.3 : 0.9)
            draw(Colors.packet, -1, size: 0.42)
        case .key:
            let at = rule.lock?.ids.firstIndex(of: node.id)
            let lit = node.linked || at.map { $0 < rule.lock!.lit && rule.lock!.isShown } == true
            draw(Self.gold, lit ? 1 : 0, size: lit ? 0.65 : 0.60)
        case .bar:
            let worth = Float(node.value) / Float(JobRule.barTop)
            let leaving = node.age > JobRule.barStep * Double(JobRule.barTop) ? 0.55 + 0.45 * sin(time * 24) : 1
            draw(mix(mix(Self.gold, Tint(0.75, 0.5, 0.3), 0.6 * (1 - worth)), Tint(1, 1, 0.85), worth * 0.25), 1,
                 size: 0.36 + 0.30 * worth, alpha: leaving)
        case .ice:
            draw(Self.frost, node.value > 1 ? 1 : 0, size: 0.70)
        case .segment:
            let snake = rule.snakes.first { $0.ids.contains(node.id) }
            let tail = snake?.ids.first { id in state.nodes.first { $0.id == id }?.linked == false } == node.id
            let seen = job.visible(node.cell, floor: node.linked ? 1 : 0.05)
            draw(node.linked ? mix(colors.worm, Colors.white, 0.4) : tail ? mix(colors.worm, Tint(1, 1, 0.7), 0.45)
                             : mix(colors.worm, Tint(0.1, 0.5, 0.3), 0.35),
                 -1, size: tail ? 0.56 : snake?.head != nil ? 0.52 : 0.46, alpha: seen)
            if tail {
                put(.ring, spot(node), Vec(repeating: side * 0.6), mix(colors.worm, Tint(1, 1, 0.6), 0.5),
                    alpha: seen * (0.75 + 0.35 * sin(time * 7)), 0.78 + 0.06 * sin(time * 7), 0.045)
            }
        default:
            let lit = node.kind != .firewall && rule.lights?.covers(Double(node.cell % state.columns) + 0.5,
                                                                    Double(node.cell / state.columns) + 0.5) == true
            draw(lit ? mix(tint(node.kind), colors.accent, 0.75) : tint(node.kind), life, size: node.isFixed ? 0.70 : 0.56,
                 alpha: job.visible(node.cell, floor: node.linked ? 1 : 0.05), pulls: state.holding && job.frozen < 0.5,
                 extra: tell(node, state), gilds: true)
        }
        return true
    }

    // MARK: Numbers on the board

    func drawMarks(_ state: BreachSnapshot, _ rule: JobRule) {
        guard state.phase == .play else { return }
        let side = cellSize, radius = CGFloat(layout.coreRadius), corp = rule.job.corp
        func mark(_ text: String, _ p: Vec, _ size: CGFloat, _ glow: Tint, _ tint: Tint = Colors.white) {
            marks.append(StageMark(text: text, at: p, size: size, tint: tint, glow: glow))
        }
        if coreAppear > 0.6 {
            if rule.want > 0 {
                let fits = state.chain.count == rule.want
                mark("\(rule.want)", core, radius * (1.05 + 0.3 * CGFloat(coreHit) + (fits ? 0.10 * CGFloat(sin(time * 22)) : 0)),
                     fits ? colors.accent : corp.tint, fits ? Tint(1, 0.9, 0.55) : Colors.white)
            } else if rule.open > 0 {
                mark((corp == .aurum ? "" : "×2 ") + String(format: "%.1f", rule.open), core, 32, Self.shade)
            } else if rule.power > 1 {
                mark("×" + String(format: "%.1f", rule.power), core, 24 + 4 * CGFloat(rule.heat), Self.shade, Tint(1, 0.95, 0.85))
            }
        }
        for node in state.nodes {
            let p = center(node.cell)
            switch node.kind {
            case .packet where !node.linked: mark("IN", p + Vec(0, side * 0.36), 13, colors.primary)
            case .port:                      mark("OUT", p, 17, colors.accent)
            case .bar:
                let rich = node.value >= 6
                mark("\(node.value)", p, 15 + CGFloat(node.value) * 1.6, rich ? colors.accent : Tint(0.5, 0.3, 0.1),
                     rich ? Colors.white : Tint(1, 0.93, 0.75))
            case .key:
                guard let lock = rule.lock, let i = lock.ids.firstIndex(of: node.id),
                      node.linked || (lock.isShown && i < lock.lit) else { continue }
                mark("\(i + 1)", p + Vec(side * 0.30, -side * 0.28), 17, Self.gold)
            default: break
            }
        }
    }

    // MARK: Menu screens

    /// Bosses and pieces that sit on the campaign's menu screens.
    func drawProps(_ dt: Float) {
        for prop in props where prop.frame.maxY > -80 && prop.frame.minY < layout.size.height + 80 {
            let p = Vec(CGPoint(x: prop.frame.midX, y: prop.frame.midY))
            let age = min(1, (job.appear[prop.id] ?? 0) + dt * 4)
            job.appear[prop.id] = age
            let r = Float(min(prop.frame.width, prop.frame.height)) / 2 * (0.6 + 0.4 * (1 - pow(1 - age, 3)))
            guard r > 1 else { continue }
            var prop = prop
            if let sides = propBounds {
                let room = min(prop.frame.midX - sides.lowerBound, sides.upperBound - prop.frame.midX) - prop.frame.width / 2
                prop.alpha *= Float(max(0, min(1, 1 + room / 14)))
                guard prop.alpha > 0 else { continue }
            }
            switch prop.kind {
            case let .piece(kind, tint):
                put(.node, p, Vec(repeating: r), tint, alpha: prop.alpha * age, seed: Float(kind.rawValue) * 2, extra: 0,
                    kind.look(in: wear.set), -1, 0, 1)
            case .line, .daemons, .core, .palette:
                drawSample(prop.kind, p, r, alpha: prop.alpha * age)
            case let .boss(who, damage, guards):
                var look = JobLook()
                look.gaze = Vec(sin(time * 0.7) * 0.5, sin(time * 0.43) * 0.35)
                look.wheel = time * 0.25
                look.heat = 0.12 + 0.1 * sin(time * 0.8)
                let spots = guards.indices.map { i -> (at: Vec, front: Float) in
                    let a = time * 0.35 + Float(i) * 2.094
                    return (p + Vec(cos(a) * r * 1.75, sin(a) * r * 0.62), sin(a))
                }
                func sentry(_ i: Int) {
                    let q = spots[i].at, near = spots[i].front >= 0
                    cord(near ? p + (q - p) * 0.45 : p, q, Colors.danger, (near ? 0.45 : 0.35) * age, 1.1, 0.3, i)
                    put(.node, q, Vec(repeating: r * (near ? 0.36 : 0.30)), Colors.danger, alpha: age, seed: Float(i),
                        Float(BreachKind.firewall.rawValue), -1, 0, 1)
                }
                for i in spots.indices where guards[i] && spots[i].front < 0 { sentry(i) }
                drawBoss(who, p, r, alpha: prop.alpha * age, damage: damage, hit: coreHit, look: look)
                for i in spots.indices where guards[i] && spots[i].front >= 0 { sentry(i) }
                // A defence that has just gone offline comes apart where it was.
                for (i, old) in (job.guards[prop.id] ?? []).enumerated() where old.up && guards.indices.contains(i) && !guards[i] {
                    burst(old.at, Colors.danger, 46, 520, 1.5)
                    burst(old.at, Colors.white, 14, 300)
                    splinter(.armored, at: old.at, Colors.danger)
                    wave(old.at, 1.5, speed: 760, life: 0.8)
                    shine(0.25, Colors.danger)
                    aberration = 1.4
                    shake = 9
                    coreHit = 1
                }
                job.guards[prop.id] = zip(spots, guards).map { ($0.at, $1) }
            }
        }
        let ids = Set(props.map(\.id))
        job.appear = job.appear.filter { ids.contains($0.key) }
        job.guards = job.guards.filter { ids.contains($0.key) }
    }
}

extension Corp {
    /// What appears when its boss reaches the next stage.
    func rage(_ stage: Int) -> String {
        let words: [String]
        switch self {
        case .halcyon: words = ["NOW IT IS ANGRY", "IT SEES EVERYTHING"]
        case .helix:   words = ["IT IS ANGRY", "IT IS ANGRY"]
        case .aurum:   words = ["A LONGER CODE", "EVERY LAST KEY"]
        case .kryos:   words = ["IT FIGHTS BACK", "ABSOLUTE ZERO"]
        }
        return words[min(max(stage, 1), words.count) - 1]
    }

    var taunts: [String] {
        switch self {
        case .halcyon: return ["I SEE YOU", "SUCH SMALL HANDS", "LOOK AT ME"]
        case .helix:   return ["STILL HUNGRY", "CUT. I GROW.", "COME CLOSER"]
        case .aurum:   return ["EVERYTHING HAS A PRICE", "YOU CANNOT AFFORD ME", "COUNT IT AGAIN"]
        case .kryos:   return ["BE STILL", "I HAVE TIME", "COLDER"]
        }
    }
}


// MARK: - Screenshot stage. Never part of the app: scripts/screenshots/inject.py adds this file
// and its hooks to a throwaway copy of the code.

/// What to show, from the environment: GB_SHOT=menu, campaign, breach, boss:4 and so on.
enum Shot {
    static let scene = ProcessInfo.processInfo.environment["GB_SHOT"]
    static let job: TakedownJob? = scene.flatMap { name in
        guard name.hasPrefix("boss:"), let id = Int(name.dropFirst(5)) else { return nil }
        return TakedownJob.all.first { $0.id == id }
    }

    /// A player who is well on the way, so that no screen looks empty.
    static let save: Data? = scene == nil ? nil : Data("""
    {"version":1,"soundEnabled":true,"hapticsEnabled":false,"tutorialSeen":true,"starterCreditsGranted":true,
     "cyberdeck":{"ramLevel":3,"decodeSpeedLevel":2,"shieldLevel":1,"feverLevel":2,"salvageLevel":2,"credits":2480},
     "breachBestScore":18640,"breachBestLayer":9,"breachSeenKinds":[0,1,2,3,4],
     "dailyBestScore":0,"dailyStreak":5,"dailyStreakDay":"\(DailyHack().yesterday)",
     "takedown":{"stars":[3,3,2,3,3,2,3,2,2,0,1,0,0,0,0,0],"fullAlert":[4],"loot":{},"weapon":"fang","taught":["guide.look","guide.modifiers"],"attempts":14}}
    """.utf8)

    @MainActor static let pilot = ShotPilot()
}

/// The bot of scripts/breach/sim.mjs on the real touch path of the app: it draws lines the way
/// a good player does, so that every picture is a moment of an actual run.
@MainActor
final class ShotPilot {
    private var pos = CGPoint(x: 2, y: 2)
    private var path: [CGPoint] = []
    private var rest = 0.8
    private var down = false
    private var reading = 0.0
    private let react = 0.22, think = 0.05, speed = 7.5, goal = 7, least = 4

    func drive(_ m: BreachModel, _ dt: Double) {
        let s = m.snapshot
        if m.stage == .draft {
            reading += dt
            if reading > 3.5 { reading = 0; m.pick(Int.random(in: 0..<max(1, s.draft.count))) }
            down = false
            path = []
            return
        }
        guard m.stage == .playing, s.phase == .play else { return }
        if down && !s.holding { down = false; path = []; rest = react; m.touchEnded() }
        rest -= dt
        guard rest <= 0 else { return }
        let n = s.columns
        func center(_ cell: Int) -> CGPoint { CGPoint(x: Double(cell % n) + 0.5, y: Double(cell / n) + 0.5) }
        func screen(_ p: CGPoint) -> CGPoint {
            let board = m.scene.layout.board, side = m.scene.layout.cellSize(n)
            return CGPoint(x: board.minX + p.x * side, y: board.minY + p.y * side)
        }
        func fire(_ pause: Double) { m.touchEnded(); down = false; path = []; rest = pause }

        guard let next = path.first else {
            let targets = s.nodes.filter { !$0.linked && $0.kind != .firewall }
            let danger = s.sweeps.contains { sweep in
                !sweep.fired && sweep.time > 0.5
                    && s.chain.contains { (sweep.axis == .row ? $0 / n : $0 % n) == sweep.index }
            }
            if down && (s.chain.count >= goal || danger || s.ram < 2.5
                        || (targets.isEmpty && s.chain.count >= least && Double.random(in: 0..<1) < 0.02)) {
                return fire(react * 0.6)
            }
            guard !targets.isEmpty else { return }
            if !down {
                var start = targets[0], best = Double.infinity
                for target in targets {
                    let c = center(target.cell), cost = hypot(c.x - pos.x, c.y - pos.y) + target.life * 0.6
                    if cost < best { best = cost; start = target }
                }
                pos = center(start.cell)
                m.touchBegan(screen(pos))
                down = true
                rest = react * 0.5
                return
            }
            // The nearest daemon around the firewalls.
            let walls = Set(s.nodes.filter { $0.kind == .firewall }.map(\.cell)), goals = Set(targets.map(\.cell))
            let source = min(n - 1, Int(pos.y)) * n + min(n - 1, Int(pos.x))
            var previous = [source: -1], queue = [source], hit = -1
            while !queue.isEmpty {
                let cell = queue.removeFirst()
                if cell != source && goals.contains(cell) { hit = cell; break }
                for dy in -1...1 { for dx in -1...1 where dx != 0 || dy != 0 {
                    let row = cell / n + dy, column = cell % n + dx
                    guard (0..<n).contains(row), (0..<n).contains(column) else { continue }
                    let to = row * n + column
                    guard previous[to] == nil, !walls.contains(to) else { continue }
                    previous[to] = cell
                    queue.append(to)
                } }
            }
            guard hit >= 0 else {
                if s.chain.count >= least || Double.random(in: 0..<1) < 0.03 { fire(react) }
                return
            }
            while hit != source { path.insert(center(hit), at: 0); hit = previous[hit]! }
            rest = think
            return
        }
        let gap = hypot(next.x - pos.x, next.y - pos.y), step = speed * dt
        if gap <= step {
            pos = next
            path.removeFirst()
        } else {
            pos = CGPoint(x: pos.x + (next.x - pos.x) / gap * step, y: pos.y + (next.y - pos.y) / gap * step)
        }
        m.touchMoved(screen(pos))
    }
}

import Foundation

// The Loadout screen shows what you wear on a real board. Nobody has to play it: a hand
// draws lines until yours takes over. Same engine, softer numbers, nothing at stake.

extension BreachEngine {
    /// A small, endless board with every kind on it: no clock, no traces, a core that breaks now and then.
    static func fittingRoom(seed: UInt64) -> BreachEngine {
        var config = BreachConfig()
        config.drain = 0
        config.holdDrain = 0
        config.cutCost = 0
        config.sweepFrom = 99
        config.firewallChance = 0.08
        config.coreBase = 420
        config.heatPerLink = 0.02
        var engine = BreachEngine(seed: seed, config: config)
        engine.layer = 2            // worms join on layer 3
        engine.enterLayer()
        for _ in 0..<5 { _ = engine.spawn() }
        return engine
    }
}

/// Draws one line after another, at an easy pace and around the firewalls.
struct LoadoutHand: Sendable {
    typealias Point = (x: Double, y: Double)

    /// Where the fingertip is, in grid units; nil while it is off the glass.
    private(set) var finger: Point?
    private var target: Point?
    private var wait = 0.3
    private var goal = 4
    private var held = 0.0
    private var rng: SeededRNG

    init(seed: UInt64) { rng = SeededRNG(seed: seed) }

    /// Someone touched the board: keep off it for a while.
    mutating func rest(_ seconds: Double) {
        finger = nil
        target = nil
        wait = seconds
    }

    mutating func advance(_ dt: Double, _ engine: inout BreachEngine) -> [BreachEvent] {
        guard engine.phase == .play else {
            rest(0.3)
            return []
        }
        if wait > 0 {
            wait -= dt
            return []
        }
        func middle(_ node: BreachNode) -> Point {
            (Double(node.cell % engine.columns) + 0.5, Double(node.cell / engine.columns) + 0.5)
        }
        let walls = engine.nodes.filter { $0.kind == .firewall }.map(middle)
        func isFree(_ a: Point, _ b: Point) -> Bool {
            let dx = b.x - a.x, dy = b.y - a.y, length = max(1e-9, dx * dx + dy * dy)
            return walls.allSatisfy { w in
                let t = max(0, min(1, ((w.x - a.x) * dx + (w.y - a.y) * dy) / length))
                let x = a.x + dx * t - w.x, y = a.y + dy * t - w.y
                return (x * x + y * y).squareRoot() > 0.42
            }
        }

        guard let at = finger else {
            let open = engine.nodes.filter { $0.kind != .firewall && !$0.shell }.map(middle)
            guard open.count > 1 else { return [] }
            let start = open[rng.index(open.count)]
            finger = start
            target = nil
            goal = 4 + rng.index(4)
            held = 0
            wait = 0.12
            return engine.press(x: start.x, y: start.y)
        }
        held += dt
        guard engine.holding else {     // cut
            rest(0.35)
            return []
        }
        if target.map({ !isFree(at, $0) }) == true { target = nil }
        guard let next = target else {
            func far(_ p: Point) -> Double { (p.x - at.x) * (p.x - at.x) + (p.y - at.y) * (p.y - at.y) }
            // Not the one it is on: an armored daemon is still open there, and only links when the line comes back.
            let open = engine.nodes.filter { !$0.linked && $0.kind != .firewall }.map(middle).filter { far($0) > 0.25 && isFree(at, $0) }
            if engine.chain.count >= goal || held > 5 || (open.isEmpty && engine.chain.count > 2) {
                let events = engine.release()
                rest(0.75)
                return events
            }
            target = open.min { far($0) < far($1) }
            return []
        }
        let dx = next.x - at.x, dy = next.y - at.y, distance = (dx * dx + dy * dy).squareRoot(), step = 4.2 * dt
        var tip = next
        if distance <= step {
            target = nil
            wait = 0.07
        } else {
            tip = (at.x + dx / distance * step, at.y + dy / distance * step)
        }
        finger = tip
        return engine.move(x: tip.x, y: tip.y)
    }
}

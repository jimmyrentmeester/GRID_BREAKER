import Foundation

// The sixteen rules of TAKEDOWN, on top of the BREACH engine. A rule sees every touch
// first, turns each detonation into progress, and runs its own clock. It mirrors
// scripts/breach/takedown.mjs step by step, including the order of random draws;
// scripts/enginecheck/takedown.swift replays recorded games to prove it.

/// What a rule reports, next to the events every BREACH game has.
enum JobEvent: Sendable, Equatable {
    /// STASIS caught a cut.
    case stasis(cell: Int?)
    // HALCYON
    case packetDropped(cell: Int)
    case delivered(Int)
    case click(Int)
    case jammed
    case blinked, eyeOpened
    case shieldDown, shieldUp
    // HELIX
    case ping
    case overrun(cells: [Int])
    case hatched(cell: Int)
    case clanked(cell: Int)
    case slithered
    case exposed(round: Int)
    case regrown(round: Int)
    case fed
    // AURUM
    case keyShown(cell: Int, step: Int)
    /// nil when the finger left with the code half drawn.
    case wrongKey(cell: Int?)
    case vaultOpened, vaultShut
    // KRYOS
    case froze(cell: Int)
    case chipped(cell: Int)
    case melted(cell: Int)
    case drifted
    case chill, snapped
    case thawed(held: Bool)
    case burned(heat: Int)
    case cooled(heat: Int)
    /// A boss reached its next stage.
    case stage(Int)
    case won
}

/// The state of a rule: plain values, so the view can read all of it from a snapshot.
struct JobRule: Sendable, Equatable {
    struct Light: Sendable, Equatable {
        var x, y: Double
        var tx = 0.0, ty = 0.0
        var speed, radius: Double
        var chases = false
        var on = true
    }

    /// Lights that catch a fingertip.
    struct Lights: Sendable, Equatable {
        var list: [Light] = []
        /// Seconds a fingertip may stay in one.
        var patience: Double
        /// 0…1: how close it is to catching you.
        var seen = 0.0

        func covers(_ x: Double, _ y: Double) -> Bool {
            list.contains { $0.on && (($0.x - x) * ($0.x - x) + ($0.y - y) * ($0.y - y)).squareRoot() < $0.radius }
        }
    }

    /// A body that crawls over the grid, tail first in `ids`.
    struct Snake: Sendable, Equatable {
        var ids: [Int] = []
        var head: Int?
        var step: Double
        var timer = -0.5
        /// Leaves a firewall behind every so many moves; 0 is never.
        var trail = 0
        var moves = 0
        var length: Int
        var age = 0.0
        /// Hydra's own body, not a hatchling.
        var isMain = false
    }

    /// Keys that must be drawn in the order they lit up.
    struct Lock: Sendable, Equatable {
        var hides: Bool
        var ids: [Int] = []
        var timer = 0.0
        var pace = 0.34

        var lit: Int { timer >= 0 ? min(ids.count, 1 + Int(timer / pace)) : 0 }
        var isShown: Bool { !hides || timer < pace * Double(ids.count) + 0.7 }
    }

    /// Traces that aim at your line.
    struct Wires: Sendable, Equatable { var every: Double; var timer = 0.0 }

    /// Blocks that fill the floor and only break from a blast beside them.
    struct Ice: Sendable, Equatable { var every: Double; var limit: Int; var timer = 0.0 }

    /// Rows that slide, neighbours in opposite directions.
    struct Floor: Sendable, Equatable {
        var every: Double
        var timer = 0.0
        var direction = 0
        func way(_ row: Int) -> Int { (row + direction) % 2 == 0 ? 1 : -1 }
    }

    /// Freezes that punish any movement of a held line.
    struct Cold: Sendable, Equatable {
        enum State: Sendable { case calm, warning, frozen }
        var every: Double
        var timer = 0.0
        var state = State.calm
        var from: SIMD2<Double>?
        var multiplier = 1
    }

    let job: TakedownJob
    let weapon: StolenWeapon?
    /// Boss defences that are online.
    let up: Set<BossDefence>
    /// OVERSEER: seconds of slowed time this line has used.
    var focus = 0.0
    var stasisReady: Bool
    /// Healing builds up in whole points, so the core stays an integer.
    var healing = 0.0

    var lights: Lights?
    var snakes: [Snake] = []
    var lock: Lock?
    var wires: Wires?
    var ice: Ice?
    var floor: Floor?
    var cold: Cold?

    // Plain counters; each rule uses the few it needs.
    var timer = 0.0
    var done = 0
    var stage = 0
    var stageTimer = 0.0
    var heat = 0
    /// Seconds a boss is open for: a blink, a bare heart, an open vault.
    var open = 0.0
    var delivering = false
    var sequence: [Int] = []
    var shieldOn = false
    var shieldWant = 0
    var shieldTimer = 0.0
    var blink = 0.0
    var ping = 9.0
    var call = 0.0
    var usualCache = 0.0

    init(job: TakedownJob, loadout: TakedownLoadout) {
        self.job = job
        weapon = loadout.weapon
        up = loadout.defences
        stasisReady = loadout.weapon == .stasis
    }

    static let barTop = 8
    static let barStep = 0.55
    static let sporeLimit = 12

    // What the view needs to know.
    /// The number of links the lock or the shield asks for; 0 is any.
    var want: Int {
        switch job.rule {
        case .tumbler: return sequence.indices.contains(done) ? sequence[done] : 0
        case .argus:   return shieldOn ? shieldWant : 0
        default:       return 0
        }
    }
    var isDark: Bool { job.rule == .dark || (job.rule == .hydra && up.contains(.dark)) }
    /// ZERO: what its heat adds to every hit.
    var power: Double { 1 + 0.5 * Double(heat) }
    var zeroHold: Double { 4.6 - 0.5 * Double(stage) }
}

private let forever = 1e9

extension BreachNode {
    /// Pieces of a rule stay until the rule takes them away.
    var isEndless: Bool { maxLife >= 1e8 }
}

extension BreachEngine {
    init(job: TakedownJob, loadout: TakedownLoadout, seed: UInt64) {
        self.init(seed: seed, config: job.config)
        exploits = loadout.exploits.filter { $0.value > 0 }
        ramMax += 5 * Double(level(.buffer))
        ram = ramMax
        start(job, loadout)
    }

    /// Puts a job on the board. RAM, exploits and heat stay as they are, so a run can go on to the next one.
    mutating func start(_ job: TakedownJob, _ loadout: TakedownLoadout) {
        layer = job.tier
        columns = job.columns
        cooldowns = Array(repeating: 0, count: cellCount)
        layerGhosts = level(.ghost)
        coreMax = job.goal
        core = job.goal
        rule = JobRule(job: job, loadout: loadout)
        setUpRule(job.rule)
    }

    // MARK: Board pieces

    private func node(_ id: Int) -> BreachNode? { nodes.first { $0.id == id } }

    /// Puts a piece of the rule on a cell, over whatever was there.
    @discardableResult
    private mutating func piece(_ cell: Int, _ kind: BreachKind, value: Int = 0) -> Int {
        clear(cell)
        let id = nextID
        nextID += 1
        nodes.append(BreachNode(id: id, cell: cell, kind: kind, life: forever, maxLife: forever,
                                shell: false, hop: forever, isFixed: true, value: value))
        return id
    }

    private mutating func clear(_ cell: Int) {
        guard let i = index(at: cell) else { return }
        let id = nodes[i].id
        chain.removeAll { $0 == id }
        nodes.remove(at: i)
    }

    private mutating func looseWall(_ cell: Int, life: Double) {
        nodes.append(BreachNode(id: nextID, cell: cell, kind: .firewall, life: life, maxLife: life,
                                shell: false, hop: 9))
        nextID += 1
    }

    /// A random cell with nothing on it.
    private mutating func vacant() -> Int? {
        let free = (0..<cellCount).filter { index(at: $0) == nil }
        return free.isEmpty ? nil : free[randomInt(free.count)]
    }

    private mutating func addSweep(_ axis: BreachSweep.Axis, _ index: Int) -> BreachEvent {
        sweeps.append(BreachSweep(axis: axis, index: index))
        return .sweepWarning(axis: axis, index: index)
    }

    /// Takes the loose pieces of the rule off the board, so no exploit or loop can eat them.
    mutating func shelter() -> [BreachNode] {
        let kept = nodes.filter { $0.isFixed && !$0.linked }
        nodes.removeAll { $0.isFixed && !$0.linked }
        return kept
    }

    private mutating func mend(_ amount: Double) {
        rule!.healing += amount
        let whole = Int(rule!.healing)
        rule!.healing -= Double(whole)
        core = min(coreMax, core + whole)
    }

    private mutating func topUp(_ seconds: Double) { ram = min(ramMax, ram + seconds) }

    /// The line falls apart, but nobody caught you: no cost.
    private mutating func dropLine() {
        for id in chain { if let i = index(of: id) { nodes[i].linked = false } }
        chain = []
        holding = false
    }

    // MARK: Set-up

    private mutating func setUpRule(_ kind: TakedownJob.Rule) {
        switch kind {
        case .courier:
            placePorts()
        case .tumbler:
            let wave = [3, 4, 3, 5, 4, 6, 5, 6]
            for i in 0..<coreMax { rule!.sequence.append(wave[i % wave.count] + (randomUnit() < 0.25 ? 1 : 0)) }
        case .lights:
            rule!.lights = .init(patience: 0.38)
            addLight(speed: 1.5, radius: 0.95)
            addLight(speed: 1.9, radius: 0.8)
        case .argus:
            rule!.lights = .init(patience: 0.62)
            addLight(speed: 1.7, radius: 0.85, chases: true)
            if rule!.up.contains(.secondEye) { addLight(speed: 1.7, radius: 0.8) }
            rule!.shieldOn = rule!.up.contains(.shield)
            rule!.shieldWant = 3 + randomInt(3)
        case .dark:
            rule!.ping = 1.2
        case .infection:
            for _ in 0..<3 {
                let cell = randomInt(cellCount)
                if index(at: cell) == nil { looseWall(cell, life: forever) }
            }
        case .brood:
            growSnake(3 + randomInt(3), step: 0.7)
        case .hydra:
            growHydra()
            rule!.ping = 1.2
        case .pattern:
            rule!.lock = .init(hides: true)
            dealKeys(3)
        case .interest:
            rule!.timer = 0.5
        case .tripwire:
            rule!.wires = .init(every: 2.1)
        case .midas:
            rule!.lock = .init(hides: rule!.up.contains(.hidden))
            if rule!.up.contains(.tripwires) { rule!.wires = .init(every: 4.2) }
            rule!.usualCache = config.cacheChance
            dealKeys(4)
        case .thaw:
            rule!.ice = .init(every: 0.95, limit: 13)
            for _ in 0..<3 { _ = addIce() }
        case .drift:
            rule!.floor = .init(every: 1.15, direction: randomInt(2))
        case .snap:
            rule!.cold = .init(every: 3.4)
        case .zero:
            let direction = randomInt(2)
            if rule!.up.contains(.armour) { rule!.ice = .init(every: 2.1, limit: 9) }
            if rule!.up.contains(.drift) { rule!.floor = .init(every: 2.2, direction: direction) }
            if rule!.up.contains(.snaps) { rule!.cold = .init(every: 6) }
            rule!.wires = .init(every: 4.6)
        }
    }

    // MARK: Hooks, called by the engine

    /// OVERSEER slows everything while a long line is held, for a short budget per line.
    mutating func ruleTime(_ dt: Double) -> Double {
        if !holding { rule!.focus = 0 }
        guard isSlowed else { return dt }
        rule!.focus += dt * 0.35
        return dt * 0.35
    }

    var isSlowed: Bool {
        guard let rule else { return false }
        return rule.weapon == .overseer && holding && chain.count >= 5 && rule.focus < 0.8
    }

    /// Pieces of the rule do not count as daemons, so the board stays equally full.
    var ruleTarget: Int { rule == nil ? 0 : nodes.filter { $0.isFixed && $0.kind != .firewall }.count }

    /// True when the rule dealt with the cell itself.
    mutating func ruleEnter(_ i: Int, _ events: inout [BreachEvent]) -> Bool {
        let node = nodes[i]
        switch node.kind {
        case .packet:
            return !chain.isEmpty
        case .port:
            guard isCarrying else { return true }
            rule!.delivering = true
            resolve(circuit: false, &events)
            rule!.delivering = false
            return true
        case .key:
            guard !node.linked, let ids = rule!.lock?.ids else { return false }
            let at = drawnKeys
            guard ids.indices.contains(at), ids[at] == node.id else {
                dropLine()
                ram -= 1
                rule!.lock!.timer = -0.2
                events.append(.job(.wrongKey(cell: node.cell)))
                return true
            }
            enterPlain(node.cell, &events)
            if at == ids.count - 1 { resolve(circuit: false, &events) }
            return true
        case .segment:
            guard !node.linked, let snake = rule!.snakes.first(where: { $0.ids.contains(node.id) }) else { return false }
            if tail(of: snake) == node.id { return false }
            events.append(.job(.clanked(cell: node.cell)))
            return true
        case .ice:
            return true
        case .firewall where node.isFixed:          // Hydra's head
            cut(.bite, cell: node.cell, &events)
            return true
        default:
            return false
        }
    }

    /// What letting go would take off the core, for the dial.
    func pending(_ damage: Double, _ line: [BreachNode]) -> Double {
        guard twist == nil else { return damage * twistFactor(line) }
        guard let rule else { return damage }
        guard rule.job.countsDamage else { return 0 }
        switch rule.job.rule {
        case .argus:
            return rule.shieldOn && line.count != rule.shieldWant ? 0 : damage * (rule.open > 0 && !rule.shieldOn ? 2 : 1)
        case .lights:
            return damage * (1 + Double(line.filter { isLit($0.cell) }.count) / Double(max(1, line.count)))
        case .hydra:    return rule.open > 0 ? damage * 2 : 0
        case .midas:    return rule.open > 0 ? damage : 0
        case .tripwire: return damage * (isClutch(line) ? 1.6 * config.clutchMult : 0.2)
        case .snap:     return damage * Double(rule.cold?.multiplier ?? 1)
        case .zero:
            return damage * rule.power * max(0.4, 1 - 0.1 * Double(iceCount)) * Double(rule.cold?.multiplier ?? 1)
        default:        return damage
        }
    }

    /// A line in the campaign: the rule may stop it, and decides what it is worth.
    mutating func ruleResolve(circuit: Bool, _ events: inout [BreachEvent]) {
        ruleBefore(&events)
        guard !chain.isEmpty else {
            holding = false
            return
        }
        if rule!.weapon == .touch, let i = index(of: chain[0]), nodes[i].kind == .daemon {
            nodes[i].kind = .cache
            topUp(1)
        }
        let hit = chain.compactMap(node)
        bonusArcs = rule!.weapon == .fang && hit.count >= 4 ? 2 : 0
        let left = core
        core = Int(forever)             // only the rule may finish the job
        let kept = shelter()
        let at = events.count
        detonate(circuit: circuit, &events)
        nodes += kept
        core = left
        bonusArcs = 0

        guard case var .detonated(blast) = events[at] else { return }
        let result = ruleHit(blast, hit, &events)
        blast.gain = max(0, min(core, Int(result.gain.rounded())))
        blast.note = result.note
        blast.good = result.good ?? (blast.gain > 0)
        events[at] = .detonated(blast)
        core -= blast.gain
        guard core <= 0 else {
            countContract()
            return
        }
        core = 0
        phase = .breach
        phaseTimer = 0
        nodes = []
        sweeps = []
        let bonus = finishContract()
        events.append(.breached(layer: contract?.depth ?? layer, bonus: bonus))
    }

    /// Before a line goes off. An empty chain afterwards means nothing detonates.
    mutating func ruleBefore(_ events: inout [BreachEvent]) {
        if isCarrying && !rule!.delivering {
            // Letting go too early: the packet jumps back, the daemons still count for RAM.
            let id = chain.removeFirst()
            guard let i = index(of: id) else { return }
            nodes[i].linked = false
            events.append(.job(.packetDropped(cell: nodes[i].cell)))
        }
        if let ids = rule!.lock?.ids, case let drawn = drawnKeys, drawn > 0, drawn < ids.count {
            for id in ids { if let i = index(of: id) { nodes[i].linked = false } }
            chain.removeAll { ids.contains($0) }
            rule!.lock!.timer = -0.2
            events.append(.job(.wrongKey(cell: nil)))
        }
    }

    /// Turns a detonation into progress.
    mutating func ruleHit(_ blast: BreachDetonation, _ hit: [BreachNode], _ events: inout [BreachEvent])
        -> (gain: Double, note: String, good: Bool?) {
        let damage = Double(blast.damage), count = blast.count
        switch rule!.job.rule {
        case .courier:
            guard rule!.delivering else { return (0, "NO PACKET", false) }
            placePorts()
            events.append(.job(.delivered(count)))
            return (Double(count), "DELIVERED +\(count)", nil)

        case .tumbler:
            let want = rule!.want
            guard blast.circuit || count == want else {
                events.append(.job(.jammed))
                return (0, count < want ? "TOO SHORT" : "TOO LONG", false)
            }
            rule!.done += 1
            events.append(.job(.click(rule!.done)))
            return (1, "CLICK", nil)

        case .lights:
            let lit = blast.cells.filter(isLit).count
            return (damage * (1 + Double(lit) / Double(count)), lit > 0 ? "\(lit) IN THE LIGHT" : "", nil)

        case .argus:
            if rule!.shieldOn {
                guard blast.circuit || count == rule!.shieldWant else {
                    events.append(.job(.jammed))
                    return (0, "SHIELDED", false)
                }
                rule!.shieldOn = false
                rule!.shieldTimer = 9
                events.append(.job(.shieldDown))
                return (damage, "", nil)
            }
            let gain = damage * (rule!.open > 0 ? 2 : 1)
            if advanceStage(after: gain, &events) { rule!.lights!.list[0].speed = 1.7 + 0.35 * Double(rule!.stage) }
            return (gain, rule!.open > 0 ? "BLIND HIT ×2" : "", nil)

        case .dark, .drift:
            return (damage, "", nil)

        case .infection:
            guard blast.circuit else { return (0, "CLOSE THE LOOP", false) }
            let burned = blast.burned.count
            return (Double(burned), burned > 0 ? "\(burned) BURNED" : "NOTHING TO BURN", burned > 0)

        case .brood:
            let cuts = settleSnakes(hit)
            let gain = cuts.reduce(0) { $0 + $1.taken * ($1.whole ? 2 : 1) }
            return (Double(gain), cuts.contains { $0.whole } ? "WHOLE BODY ×2" : cuts.isEmpty ? "NO TAIL" : "", gain > 0)

        case .hydra:
            let cuts = settleSnakes(hit)
            if cuts.contains(where: { $0.snake.isMain && $0.dead }) {
                rule!.open = 7
                events.append(.job(.exposed(round: rule!.done)))
                return (damage, "", nil)
            }
            if rule!.open > 0 { return (damage * 2, "HEART HIT ×2", nil) }
            let taken = cuts.reduce(0) { $0 + $1.taken }
            return (0, cuts.isEmpty ? "ARMORED" : "−\(taken) SEGMENTS", !cuts.isEmpty)

        case .pattern:
            let keys = takeKeys(hit)
            guard keys > 0 else { return (0, "", false) }
            let wave = [3, 3, 4, 4, 5, 5, 6]
            rule!.done += 1
            topUp(2)
            dealKeys(wave[min(rule!.done, wave.count - 1)])
            events.append(.job(.click(rule!.done)))
            return (Double(keys), "OPEN +\(keys)", nil)

        case .interest:
            let bars = hit.filter { $0.kind == .bar }
            let sum = bars.reduce(0) { $0 + $1.value } * (bars.count >= 3 ? 2 : 1)
            return (Double(sum), sum > 0 ? "+\(sum) GOLD" : "NO GOLD", sum > 0)

        case .tripwire:
            guard blast.clutch else { return (damage * 0.2, "TOO SAFE", false) }
            topUp(1)
            return (damage * 1.6, "JUST IN TIME", nil)

        case .midas:
            if takeKeys(hit) > 0 {
                rule!.open = 7.5
                config.cacheChance = 0.45
                for i in nodes.indices where nodes[i].kind == .daemon && !nodes[i].linked { nodes[i].kind = .cache }
                events.append(.job(.vaultOpened))
                return (damage, "", nil)
            }
            guard rule!.open > 0 else { return (0, "LOCKED", false) }
            _ = advanceStage(after: damage, &events)
            return (damage, "", nil)

        case .thaw:
            let r = blastIce(blast, &events)
            return (Double(r.gone), r.gone > 0 ? "\(r.gone) MELTED" : r.hurt > 0 ? "CRACKED" : "NO ICE NEAR", r.gone + r.hurt > 0)

        case .snap:
            let m = takeColdBonus()
            return (damage * Double(m), m > 1 ? "FROZEN SOLID ×\(m)" : "", nil)

        case .zero:
            if rule!.ice != nil { _ = blastIce(blast, &events) }
            let soak = max(0.4, 1 - 0.1 * Double(iceCount)), m = takeColdBonus()
            let gain = damage * (1 + 0.5 * Double(rule!.heat)) * soak * Double(m)
            if count >= 3 {
                rule!.heat = min(4, rule!.heat + 1)
                rule!.timer = 0
                events.append(.job(.burned(heat: rule!.heat)))
            }
            _ = advanceStage(after: gain, &events)
            return (gain, soak < 1 ? "ICE SOAKS \(Int((100 - soak * 100).rounded()))%" : m > 1 ? "FROZEN SOLID ×\(m)" : "", nil)
        }
    }

    /// The rule's own clock, after the board has moved.
    mutating func ruleTick(_ dt: Double, _ events: inout [BreachEvent]) {
        switch rule!.job.rule {
        case .courier, .tumbler:
            break
        case .lights:
            tickLights(dt, &events)
        case .argus:
            tickArgus(dt, &events)
        case .dark:
            tickPing(dt, &events)
        case .infection:
            tickSpores(dt, &events)
        case .brood:
            rule!.timer += dt
            var born: Int?
            if rule!.snakes.count < 2 && rule!.timer > 1.1 {
                rule!.timer = 0
                born = growSnake(3 + randomInt(3), step: 0.7)
            }
            tickSnakes(dt, &events)
            if let born, let node = node(born) { events.append(.job(.hatched(cell: node.cell))) }
        case .hydra:
            tickHydra(dt, &events)
        case .pattern:
            tickLock(dt, &events)
        case .interest:
            tickBars(dt, &events)
        case .tripwire:
            tickWires(dt, &events)
        case .midas:
            if rule!.open > 0 {
                rule!.open -= dt
                if rule!.open <= 0 {
                    rule!.open = 0
                    config.cacheChance = rule!.usualCache
                    dealKeys(4 + rule!.stage)
                    events.append(.job(.vaultShut))
                }
            } else {
                tickLock(dt, &events)
                if rule!.up.contains(.interest) { mend(Double(coreMax) * 0.006 * dt) }
            }
            tickWires(dt, &events)
        case .thaw:
            tickIce(dt, &events)
        case .drift:
            tickFloor(dt, &events)
        case .snap:
            tickCold(dt, &events)
        case .zero:
            rule!.timer += dt
            if rule!.heat > 0 && rule!.timer >= rule!.zeroHold {
                rule!.timer = 0
                rule!.heat -= 1
                events.append(.job(.cooled(heat: rule!.heat)))
            }
            if rule!.heat == 0 && rule!.timer > 2 { mend(Double(coreMax) * 0.008 * dt) }
            tickIce(dt, &events)
            tickFloor(dt, &events)
            tickCold(dt, &events)
            if rule!.stage > 0 { tickWires(dt, &events) }
        }
    }

    /// A boss turns nastier at two thirds and one third of its core.
    private mutating func advanceStage(after gain: Double, _ events: inout [BreachEvent]) -> Bool {
        let left = Double(core) - gain, full = Double(coreMax)
        let next = left < full * 0.33 ? 2 : left < full * 0.66 ? 1 : 0
        guard next > rule!.stage && left > 0 else { return false }
        rule!.stage = next
        topUp(4)
        events.append(.job(.stage(next)))
        return true
    }

    // MARK: DEAD DROP

    var isCarrying: Bool { chain.first.flatMap(node)?.kind == .packet }

    private mutating func placePorts() {
        for cell in nodes.filter(\.isFixed).map(\.cell) { clear(cell) }
        let n = columns, last = n - 1
        let side = randomInt(4), a = randomInt(n), b = randomInt(n)
        let ends = [(a * n, b * n + last), (a * n + last, b * n), (a, last * n + b), (last * n + a, b)][side]
        piece(ends.0, .packet)
        piece(ends.1, .port)
    }

    // MARK: Lights

    mutating func addLight(speed: Double, radius: Double, chases: Bool = false) {
        let x = randomUnit() * Double(columns), y = randomUnit() * Double(columns)
        rule!.lights!.list.append(.init(x: x, y: y, speed: speed, radius: radius, chases: chases))
        aimLight(rule!.lights!.list.count - 1)
    }

    private mutating func aimLight(_ i: Int) {
        let span = Double(columns) - 0.8
        let x = 0.4 + randomUnit() * span
        rule!.lights!.list[i].tx = x
        rule!.lights!.list[i].ty = 0.4 + randomUnit() * span
    }

    func isLit(_ cell: Int) -> Bool {
        rule?.lights?.covers(Double(cell % columns) + 0.5, Double(cell / columns) + 0.5) ?? false
    }

    private mutating func tickLights(_ dt: Double, _ events: inout [BreachEvent]) {
        let live = holding && !chain.isEmpty
        for i in rule!.lights!.list.indices {
            var light = rule!.lights!.list[i]
            guard light.on else { continue }
            let chasing = light.chases && live
            if chasing { (light.tx, light.ty) = (finger.x, finger.y) }
            let away = distance(light.x - light.tx, light.y - light.ty)
            let step = light.speed * (light.chases && !live ? 0.55 : 1) * dt
            if away > step {
                light.x += (light.tx - light.x) / away * step
                light.y += (light.ty - light.y) / away * step
            }
            rule!.lights!.list[i] = light
            if away <= step && !chasing { aimLight(i) }
        }
        guard live, fever <= 0, rule!.lights!.covers(finger.x, finger.y) else {
            rule!.lights!.seen = max(0, rule!.lights!.seen - dt * 2.5)
            return
        }
        rule!.lights!.seen += dt / rule!.lights!.patience
        guard rule!.lights!.seen >= 1 else { return }
        rule!.lights!.seen = 0
        cut(.light, cell: nil, &events)
    }

    private mutating func tickArgus(_ dt: Double, _ events: inout [BreachEvent]) {
        if rule!.open > 0 {
            rule!.open -= dt
            if rule!.open <= 0 {
                rule!.open = 0
                rule!.lights!.list[0].on = true
                events.append(.job(.eyeOpened))
            }
        } else if !rule!.up.contains(.unblinking) {
            rule!.blink += dt
            if rule!.blink >= 6 {
                rule!.blink = 0
                rule!.open = 2.4
                rule!.lights!.list[0].on = false
                events.append(.job(.blinked))
            }
        }
        if !rule!.shieldOn && rule!.up.contains(.shield) {
            rule!.shieldTimer -= dt
            if rule!.shieldTimer <= 0 {
                rule!.shieldOn = true
                rule!.shieldWant = 3 + randomInt(3)
                events.append(.job(.shieldUp))
            }
        }
        if rule!.stage > 0 && fever <= 0 {
            rule!.stageTimer += dt
            if rule!.stageTimer >= (rule!.stage == 1 ? 5 : 3.8) {
                rule!.stageTimer = 0
                var at = finger
                if !holding {
                    at.x = randomUnit() * Double(columns)
                    at.y = randomUnit() * Double(columns)
                }
                func lane(_ v: Double) -> Int { max(0, min(columns - 1, Int(v.rounded(.down)))) }
                let column = randomInt(2) == 1
                events.append(addSweep(column ? .column : .row, lane(column ? at.x : at.y)))
                if rule!.stage == 2 { events.append(addSweep(column ? .row : .column, lane(column ? at.y : at.x))) }
            }
        }
        tickLights(dt, &events)
    }

    // MARK: Darkness and spores

    private mutating func tickPing(_ dt: Double, _ events: inout [BreachEvent]) {
        rule!.ping += dt
        guard rule!.ping >= 3.4 else { return }
        rule!.ping = 0
        if rule!.isDark { events.append(.job(.ping)) }
    }

    var sporeCount: Int { nodes.filter { $0.kind == .firewall }.count }

    private mutating func tickSpores(_ dt: Double, _ events: inout [BreachEvent]) {
        for i in nodes.indices where nodes[i].kind == .firewall {
            nodes[i].life = forever
            nodes[i].maxLife = forever
        }
        rule!.timer += dt
        if rule!.timer >= 1.15 {
            rule!.timer = 0
            let from = nodes.filter { $0.kind == .firewall }
            var pool: [Int] = []
            for cell in from.isEmpty ? Array(0..<cellCount) : from.flatMap({ adjacent($0.cell) })
            where index(at: cell) == nil && !pool.contains(cell) { pool.append(cell) }
            if !pool.isEmpty {
                let cell = pool[randomInt(pool.count)]
                looseWall(cell, life: forever)
                events.append(.corrupted(cell: cell))
            }
        }
        guard sporeCount >= JobRule.sporeLimit else { return }
        overrun(.firewall, &events)
    }

    /// The board is lost: everything of that kind goes, and so do six seconds.
    private mutating func overrun(_ kind: BreachKind, _ events: inout [BreachEvent]) {
        let cells = nodes.filter { $0.kind == kind }.map(\.cell)
        nodes.removeAll { $0.kind == kind }
        ram -= 6
        if !chain.isEmpty { cut(.overrun, cell: nil, &events) }
        events.append(.job(.overrun(cells: cells)))
    }

    // MARK: Snakes

    private func isBlocked(_ cell: Int) -> Bool {
        index(at: cell).map { nodes[$0].isFixed || nodes[$0].linked } ?? false
    }

    /// Lays a body on a free path. Returns the id of its tail.
    @discardableResult
    private mutating func growSnake(_ length: Int, step: Double, head: Bool = false, trail: Int = 0,
                                    isMain: Bool = false) -> Int? {
        let total = length + (head ? 1 : 0)
        for _ in 0..<40 {
            var path = [randomInt(cellCount)]
            if isBlocked(path[0]) { continue }
            while path.count < total {
                let open = adjacent(path[path.count - 1]).filter { !path.contains($0) && !isBlocked($0) }
                if open.isEmpty { break }
                path.append(open[randomInt(open.count)])
            }
            if path.count < total { continue }
            var snake = JobRule.Snake(step: step, trail: trail, length: length, isMain: isMain)
            for (i, cell) in path.enumerated() {
                if head && i == length { snake.head = piece(cell, .firewall) } else { snake.ids.append(piece(cell, .segment)) }
            }
            rule!.snakes.append(snake)
            return snake.ids[0]
        }
        return nil
    }

    func tail(of snake: JobRule.Snake) -> Int? { snake.ids.first { node($0)?.linked == false } }

    private mutating func tickSnakes(_ dt: Double, _ events: inout [BreachEvent]) {
        for s in rule!.snakes.indices {
            rule!.snakes[s].age += dt
            let snake = rule!.snakes[s]
            let ids = snake.ids + (snake.head.map { [$0] } ?? [])
            let parts = ids.compactMap(node)
            if parts.contains(where: \.linked) { continue }
            rule!.snakes[s].timer += dt
            if rule!.snakes[s].timer < snake.step { continue }
            rule!.snakes[s].timer = 0
            guard let lead = parts.last else { continue }
            let open = adjacent(lead.cell).filter { cell in
                guard let i = index(at: cell) else { return true }
                return !nodes[i].isFixed && !nodes[i].linked && nodes[i].kind != .firewall
            }
            var cells = parts.map(\.cell)
            if open.isEmpty {
                if parts.count > 1 { place(ids, Array(cells.reversed())) }
                continue
            }
            let to = open[randomInt(open.count)], left = cells[0]
            clear(to)
            cells.removeFirst()
            place(ids, cells + [to])
            rule!.snakes[s].moves += 1
            if snake.trail > 0 && rule!.snakes[s].moves % snake.trail == 0 && index(at: left) == nil {
                looseWall(left, life: config.firewallLife)
                events.append(.corrupted(cell: left))
            }
            events.append(.job(.slithered))
        }
    }

    private mutating func place(_ ids: [Int], _ cells: [Int]) {
        for (id, cell) in zip(ids, cells) { if let i = index(of: id) { nodes[i].cell = cell } }
    }

    /// After a detonation: which bodies lost parts, and which are gone.
    private mutating func settleSnakes(_ hit: [BreachNode])
        -> [(snake: JobRule.Snake, taken: Int, dead: Bool, whole: Bool)] {
        let gone = Set(hit.filter { $0.kind == .segment }.map(\.id))
        var out: [(snake: JobRule.Snake, taken: Int, dead: Bool, whole: Bool)] = []
        for s in rule!.snakes.indices {
            let taken = rule!.snakes[s].ids.filter(gone.contains).count
            guard taken > 0 else { continue }
            rule!.snakes[s].ids.removeAll(where: gone.contains)
            let snake = rule!.snakes[s]
            out.append((snake, taken, snake.ids.isEmpty, taken == snake.length))
        }
        for cut in out where cut.dead { if let head = cut.snake.head { nodes.removeAll { $0.id == head } } }
        rule!.snakes.removeAll { $0.ids.isEmpty }
        return out
    }

    @discardableResult
    private mutating func growHydra() -> Bool {
        rule!.open = 0
        let round = rule!.done + 1
        let grown = growSnake(min(8, 4 + round), step: max(0.42, 0.72 - 0.07 * Double(round)), head: true,
                              trail: rule!.up.contains(.venom) ? 3 : 0, isMain: true)
        if grown != nil { rule!.done = round }
        return grown != nil
    }

    private mutating func tickHydra(_ dt: Double, _ events: inout [BreachEvent]) {
        tickPing(dt, &events)
        if rule!.open > 0 {
            rule!.open -= dt
            if rule!.open <= 0 && growHydra() { events.append(.job(.regrown(round: rule!.done))) }
        } else if !rule!.snakes.contains(where: \.isMain) {
            if growHydra() { events.append(.job(.regrown(round: rule!.done))) }
        } else if rule!.up.contains(.brood) {
            rule!.call += dt
            if rule!.call >= 6 && rule!.snakes.count < 2 {
                rule!.call = 0
                if let id = growSnake(2, step: 0.8), let node = node(id) { events.append(.job(.hatched(cell: node.cell))) }
            }
            // A hatchling left alone feeds the body.
            if let kid = rule!.snakes.first(where: { !$0.isMain && $0.age > 7 }),
               !kid.ids.contains(where: { node($0)?.linked == true }) {
                for id in kid.ids { if let cell = node(id)?.cell { clear(cell) } }
                rule!.snakes.removeAll { $0 == kid }
                mend(Double(coreMax) * 0.05)
                events.append(.job(.fed))
            }
        }
        tickSnakes(dt, &events)
    }

    // MARK: Keys

    /// How many keys of the code the line holds.
    var drawnKeys: Int { rule?.lock?.ids.filter { node($0)?.linked == true }.count ?? 0 }

    private mutating func dealKeys(_ length: Int) {
        for id in rule!.lock!.ids { if let cell = node(id)?.cell { clear(cell) } }
        rule!.lock!.ids = []
        rule!.lock!.timer = -0.35
        for _ in 0..<60 {
            var path = [randomInt(cellCount)]
            while path.count < length {
                let open = (0..<cellCount).filter { isNear(path[path.count - 1], $0) && !path.contains($0) }
                if open.isEmpty { break }
                path.append(open[randomInt(open.count)])
            }
            guard path.count == length else { continue }
            rule!.lock!.ids = path.map { piece($0, .key) }
            return
        }
    }

    private mutating func takeKeys(_ hit: [BreachNode]) -> Int {
        let keys = hit.filter { $0.kind == .key }.count
        if keys > 0 { rule!.lock!.ids = [] }
        return keys
    }

    private mutating func tickLock(_ dt: Double, _ events: inout [BreachEvent]) {
        let before = rule!.lock!.lit
        rule!.lock!.timer += dt
        let now = rule!.lock!.lit
        guard now > before, let node = node(rule!.lock!.ids[now - 1]) else { return }
        events.append(.job(.keyShown(cell: node.cell, step: now)))
    }

    // MARK: Gold bars and tripwires

    private mutating func tickBars(_ dt: Double, _ events: inout [BreachEvent]) {
        rule!.timer += dt
        for id in nodes.filter({ $0.kind == .bar }).map(\.id) {
            guard let i = index(of: id), !nodes[i].linked else { continue }
            nodes[i].age += dt
            nodes[i].value = min(JobRule.barTop, 1 + Int(nodes[i].age / JobRule.barStep))
            if nodes[i].age >= JobRule.barStep * Double(JobRule.barTop + 1) {
                let cell = nodes[i].cell
                clear(cell)
                events.append(.faded(cell: cell))
            }
        }
        guard rule!.timer >= 0.75, nodes.filter({ $0.kind == .bar }).count < 6 else { return }
        rule!.timer = 0
        guard let cell = vacant() else { return }
        piece(cell, .bar, value: 1)
        events.append(.spawned(cell: cell, kind: .bar))
    }

    private mutating func tickWires(_ dt: Double, _ events: inout [BreachEvent]) {
        guard rule!.wires != nil, fever <= 0 else { return }
        rule!.wires!.timer += dt
        guard rule!.wires!.timer >= rule!.wires!.every else { return }
        rule!.wires!.timer = 0
        let axis: BreachSweep.Axis = randomInt(2) == 0 ? .row : .column
        let cell = chain.isEmpty ? randomInt(cellCount) : node(chain[randomInt(chain.count)])?.cell ?? 0
        events.append(addSweep(axis, axis == .row ? cell / columns : cell % columns))
    }

    // MARK: Ice, floor and cold

    var iceCount: Int { nodes.filter { $0.kind == .ice }.count }

    private mutating func addIce() -> Int? {
        guard let cell = vacant() else { return nil }
        piece(cell, .ice, value: 2)
        return cell
    }

    private mutating func tickIce(_ dt: Double, _ events: inout [BreachEvent]) {
        guard rule!.ice != nil else { return }
        rule!.ice!.timer += dt
        guard rule!.ice!.timer >= rule!.ice!.every else { return }
        rule!.ice!.timer = 0
        guard iceCount < rule!.ice!.limit else { return overrun(.ice, &events) }
        if let cell = addIce() { events.append(.job(.froze(cell: cell))) }
    }

    private mutating func blastIce(_ blast: BreachDetonation, _ events: inout [BreachEvent]) -> (gone: Int, hurt: Int) {
        var gone = 0, hurt = 0
        for block in nodes where block.kind == .ice && blast.cells.contains(where: { isNear($0, block.cell) }) {
            guard let i = index(of: block.id) else { continue }
            nodes[i].value -= blast.count >= 5 ? 2 : 1
            if nodes[i].value <= 0 {
                gone += 1
                clear(block.cell)
                events.append(.job(.melted(cell: block.cell)))
            } else {
                hurt += 1
                events.append(.job(.chipped(cell: block.cell)))
            }
        }
        return (gone, hurt)
    }

    private mutating func tickFloor(_ dt: Double, _ events: inout [BreachEvent]) {
        guard rule!.floor != nil else { return }
        rule!.floor!.timer += dt
        guard rule!.floor!.timer >= rule!.floor!.every else { return }
        rule!.floor!.timer = 0
        let n = columns, held = Set(chain.compactMap(node).map { $0.cell / n })
        for i in nodes.indices {
            let row = nodes[i].cell / n
            if !held.contains(row) { nodes[i].cell = row * n + (nodes[i].cell % n + rule!.floor!.way(row) + n) % n }
        }
        events.append(.job(.drifted))
    }

    mutating func takeColdBonus() -> Int {
        guard let m = rule!.cold?.multiplier else { return 1 }
        rule!.cold!.multiplier = 1
        return m
    }

    private mutating func tickCold(_ dt: Double, _ events: inout [BreachEvent]) {
        guard var cold = rule!.cold else { return }
        defer { rule!.cold = cold }
        let live = holding && !chain.isEmpty, at = SIMD2(finger.x, finger.y)
        cold.timer += dt
        if !live {
            cold.multiplier = 1
            cold.from = nil
        }
        switch cold.state {
        case .calm:
            guard cold.timer >= cold.every else { return }
            cold.timer = 0
            cold.state = .warning
            events.append(.job(.chill))
        case .warning:
            guard cold.timer >= 1 else { return }
            cold.timer = 0
            cold.state = .frozen
            cold.from = live ? at : nil
            events.append(.job(.snapped))
        case .frozen:
            // Nothing ages while it is frozen.
            for i in nodes.indices where !nodes[i].isFixed { nodes[i].life += dt }
            if live {
                let from = cold.from ?? at
                cold.from = from
                if distance(from.x - at.x, from.y - at.y) > 0.35 {
                    cold.from = at
                    cut(.cold, cell: nil, &events)
                    return
                }
            }
            guard cold.timer >= 1.2 else { return }
            cold.timer = 0
            cold.state = .calm
            if live { cold.multiplier = min(4, cold.multiplier * 2) }
            events.append(.job(.thawed(held: live)))
        }
    }
}

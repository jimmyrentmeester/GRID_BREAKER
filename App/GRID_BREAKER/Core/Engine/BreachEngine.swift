import Foundation

// BREACH: draw one line through the daemons, let go, and the chain detonates into the
// data core. This file is the only authority on what happened; the view forwards raw
// touches in grid units and renders what the engine reports.

struct BreachNode: Identifiable, Sendable, Equatable {
    let id: Int
    var cell: Int
    var kind: BreachKind
    var life: Double
    var maxLife: Double
    var linked = false
    /// Armored only: the shell is still closed.
    var shell: Bool
    var hop: Double
    /// Put there by a campaign rule, which is also the only one to take it away.
    var isFixed = false
    /// Gold bar: what it is worth. Ice: blasts it can still take.
    var value = 0
    var age = 0.0

    var lifeFraction: Double { max(0, life / maxLife) }
}

/// A trace that telegraphs a row or column and then severs any line crossing it.
struct BreachSweep: Sendable, Equatable {
    enum Axis: Int, Sendable { case row, column }
    let axis: Axis
    let index: Int
    var time = 0.0
    var fired = false
}

struct BreachStats: Sendable, Equatable {
    var bestChain = 0
    var links = 0
    var circuits = 0
    var fevers = 0
    var cuts = 0
    var clutches = 0
}

enum BreachPhase: Sendable, Equatable { case play, breach, draft, over, won }

struct BreachDetonation: Sendable, Equatable {
    var cells: [Int]
    var kinds: [BreachKind]
    var arcs: [Int]
    var burned: [Int]
    var damage: Int
    var circuit: Bool
    var clutch: Bool
    var refill: Double
    /// What it took off the core. The damage in a run; in the campaign the rule decides.
    var gain = 0
    /// A word from the rule in play, such as TOO SHORT.
    var note = ""
    var good = true

    var count: Int { cells.count }
}

enum BreachEvent: Sendable, Equatable {
    enum CutReason: Sendable { case wall, sweep, light, bite, overrun, cold }

    case spawned(cell: Int, kind: BreachKind)
    case faded(cell: Int)
    case corrupted(cell: Int)
    case hopped(id: Int, from: Int, to: Int)
    case linked(cell: Int, kind: BreachKind, count: Int)
    case cracked(cell: Int)
    case ghosted(cell: Int)
    case cut(reason: CutReason, cell: Int?, cells: [Int])
    case detonated(BreachDetonation)
    case sweepWarning(axis: BreachSweep.Axis, index: Int)
    case sweepFired(axis: BreachSweep.Axis, index: Int)
    case feverStarted
    case feverEnded
    case rebooted
    case breached(layer: Int, bonus: Int)
    case draftReady
    case layerStarted(layer: Int)
    case gameOver
    case job(JobEvent)
}

/// Everything a view may know about a run at one instant.
struct BreachSnapshot: Sendable, Equatable {
    var phase: BreachPhase
    var layer: Int
    var isBoss: Bool
    var columns: Int
    var score: Int
    var ram: Double
    var ramMax: Double
    var heat: Double
    var fever: Double
    var feverMax: Double
    var core: Int
    var coreMax: Int
    var nodes: [BreachNode]
    /// Cells of the line in the order they were linked.
    var chain: [Int]
    var multiplier: Double
    /// What letting go right now would do to the core, before arcs and circuits.
    var pendingDamage: Double
    var circuitMin: Int
    var sweeps: [BreachSweep]
    var sweepWarn: Double
    var sweepLive: Double
    /// Letting go at this very instant would be a clutch.
    var clutchOpen: Bool
    var holding: Bool
    var draft: [BreachExploit]
    var exploits: [BreachExploit: Int]
    var ghostCharges: Int
    var stats: BreachStats
    /// The rule in play and everything it keeps track of: a campaign job, or the rule of the day.
    var rule: JobRule?
    /// PROTOCOL only.
    var contract: ProtocolRun?
    /// Daily only.
    var twist: DailyTwist?
    var isSlowed = false

    /// The job being played, in the campaign or in PROTOCOL; nil in a run, also when the daily borrows a rule from one.
    var job: TakedownJob? { twist == nil ? rule?.job : nil }

    var ramFraction: Double { max(0, min(1, ram / ramMax)) }
    var coreFraction: Double { coreMax > 0 ? Double(core) / Double(coreMax) : 0 }
    func node(at cell: Int) -> BreachNode? { nodes.first { $0.cell == cell } }
    /// QUARANTINE: how close the spores are to taking over, 0...1.
    var sporeLoad: Double {
        min(1, Double(nodes.filter { $0.kind == .firewall }.count) / Double(JobRule.sporeLimit))
    }
    /// DEAD DROP: the line starts on the packet.
    var carriesPacket: Bool { chain.first.flatMap(node(at:))?.kind == .packet }
}

/// The campaign adds its rules in TakedownRules.swift, PROTOCOL in ProtocolRules.swift and the daily in DailyRules.swift, which is why nothing here is private.
/// Views never hold an engine: they get a snapshot.
struct BreachEngine: Sendable {
    var config: BreachConfig
    let deck: BreachDeck

    var phase: BreachPhase = .play
    var layer = 0
    var columns = 4
    var score = 0
    var ram: Double
    var ramMax: Double
    var heat = 0.0
    var fever = 0.0
    var core = 0
    var coreMax = 0
    var nodes: [BreachNode] = []
    var sweeps: [BreachSweep] = []
    var draft: [BreachExploit] = []
    var exploits: [BreachExploit: Int] = [:]
    var stats = BreachStats()
    var holding = false
    /// Seconds of actual play, without the breach and draft pauses.
    var clock = 0.0
    /// Node ids of the line, in link order.
    var chain: [Int] = []

    var rng: SeededRNG
    var nextID = 1
    var cooldowns: [Double] = []
    var finger = (x: 0.0, y: 0.0)
    /// The cell the finger last entered; only *entering* a cell can link or cut.
    var inside = -1
    var spawnTimer = 0.0
    var sweepTimer = 0.0
    var phaseTimer = 0.0
    var layerGhosts = 0
    var deckGhosts: Int
    var rebootUsed = false
    var overkill = 0
    /// A campaign job, or the moving parts of the daily rule.
    var rule: JobRule?
    /// PROTOCOL only: the run that the job on the board is part of.
    var contract: ProtocolRun?
    /// Daily only: the date as a number, and its rule.
    var day: UInt64?
    var twist: DailyTwist?
    /// Extra daemons this one blast arcs to (HYDRA FANG).
    var bonusArcs = 0

    init(seed: UInt64, deck: BreachDeck = .starter, config: BreachConfig = BreachConfig()) {
        self.config = config
        self.deck = deck
        rng = SeededRNG(seed: seed)
        ramMax = config.ramBase + deck.ramBonus
        ram = ramMax
        deckGhosts = deck.ghosts
        // Like in the draft: no Surge in a run without Fever.
        if let start = deck.start, !(start == .surge && config.heatPerLink == 0) { install(start) }
        enterLayer()
    }

    // MARK: Derived

    func level(_ exploit: BreachExploit) -> Int { exploits[exploit] ?? 0 }
    /// The job being played, in the campaign or in PROTOCOL; nil in every other run.
    var job: TakedownJob? { twist == nil ? rule?.job : nil }
    var isBoss: Bool { job?.isBoss ?? (layer % config.bossEvery == 0) }
    var cellCount: Int { columns * columns }
    var feverMax: Double { config.feverTime + deck.feverBonus }

    func multiplier(links: Int) -> Double {
        1 + (config.multPerLink + config.ampPerLevel * Double(level(.amp)))
            * Double(max(0, links - 1 + level(.primer)))
    }

    var circuitMin: Int { max(3, config.circuitMin - (level(.circuit) > 0 ? 1 : 0)) }

    var snapshot: BreachSnapshot {
        let line = chain.compactMap { id in nodes.first { $0.id == id } }
        let mult = multiplier(links: line.count)
        let sum = line.reduce(0) { $0 + config.points($1.kind) }
        return BreachSnapshot(
            phase: phase, layer: contract?.depth ?? layer, isBoss: isBoss, columns: columns, score: score,
            ram: ram, ramMax: ramMax, heat: heat, fever: fever, feverMax: feverMax,
            core: core, coreMax: coreMax, nodes: nodes, chain: line.map(\.cell),
            multiplier: mult,
            pendingDamage: pending(Double(sum) * mult * (fever > 0 ? config.feverMult : 1), line),
            circuitMin: circuitMin, sweeps: sweeps, sweepWarn: config.sweepWarn,
            sweepLive: config.sweepLive, clutchOpen: isClutch(line), holding: holding, draft: draft,
            exploits: exploits, ghostCharges: layerGhosts + deckGhosts, stats: stats,
            rule: rule, contract: contract, twist: twist, isSlowed: isSlowed)
    }

    func index(of id: Int) -> Int? { nodes.firstIndex { $0.id == id } }
    func index(at cell: Int) -> Int? { nodes.firstIndex { $0.cell == cell } }

    /// Integer power as plain multiplication, so every platform agrees to the last bit.
    func power(_ base: Double, _ exponent: Int) -> Double {
        var result = 1.0
        for _ in 0..<max(0, exponent) { result *= base }
        return result
    }

    func distance(_ x: Double, _ y: Double) -> Double { (x * x + y * y).squareRoot() }

    // MARK: Randomness

    mutating func randomUnit() -> Double { rng.unit() }
    mutating func randomInt(_ count: Int) -> Int { rng.index(count) }

    // MARK: Difficulty curves

    private var life: Double {
        max(config.minLife, config.baseLife * power(config.lifeDecay, layer - 1))
    }

    private var drainFactor: Double {
        let l = Double(layer - 1)
        return 1 + config.drainPerLayer * l + config.drainAccel * l * l
    }

    private var spawnInterval: Double {
        let interval = max(config.minSpawn, config.spawn * power(config.spawnDecay, layer - 1))
        return fever > 0 ? min(interval, 0.2) : interval
    }

    private var targetCount: Int {
        let target = Int(config.targetBase + config.targetPerLayer * Double(layer - 1))
        return min(Int(Double(cellCount) * 0.62), fever > 0 ? target + 3 : target) + ruleTarget
    }

    // MARK: Layers

    mutating func enterLayer() {
        layer += 1
        if let day { rng = SeededRNG(seed: DailyHack.layerSeed(day, layer)) }
        columns = layer >= config.gridGrowLayer ? 5 : 4
        coreMax = Int((config.coreBase * power(config.coreGrowth, layer - 1)
                       * (isBoss ? config.bossFactor : 1)).rounded())
        core = coreMax - min(overkill, Int(Double(coreMax) * config.carryMax))
        overkill = 0
        nodes = []
        cooldowns = Array(repeating: 0, count: cellCount)
        chain = []
        holding = false
        inside = -1
        sweeps = []
        spawnTimer = 0
        sweepTimer = 0
        layerGhosts = level(.ghost)
        phase = .play
        phaseTimer = 0
        setUpTwist()
    }

    mutating func rollDraft() -> [BreachExploit] {
        if let day { return dailyDraft(day) }
        var pool = BreachExploit.allCases.filter {
            level($0) < $0.maxLevel && !($0 == .reboot && rebootUsed)
                && !($0 == .surge && config.heatPerLink == 0)     // a run without Fever
        }
        var picks: [BreachExploit] = []
        while picks.count < 3 && !pool.isEmpty {
            picks.append(pool.remove(at: randomInt(pool.count)))
        }
        return picks
    }

    /// Install one of the offered exploits and dive. Once every exploit is maxed out the
    /// draft is empty, and any index simply dives.
    mutating func pick(_ index: Int) -> [BreachEvent] {
        guard phase == .draft, draft.isEmpty || draft.indices.contains(index) else { return [] }
        if !draft.isEmpty {
            install(draft[index])
        }
        draft = []
        if contract == nil { enterLayer() } else { nextContract() }
        return [.layerStarted(layer: contract?.depth ?? layer)]
    }

    mutating func install(_ exploit: BreachExploit) {
        exploits[exploit] = level(exploit) + 1
        guard exploit == .buffer else { return }
        ramMax += 5
        ram = min(ramMax, ram + 5)
    }

    // MARK: Time

    mutating func tick(_ dt: Double) -> [BreachEvent] {
        guard dt > 0, phase == .play || phase == .breach else { return [] }
        if phase == .breach {
            phaseTimer += dt
            guard phaseTimer >= config.breachTime else { return [] }
            if job != nil && contract == nil {
                phase = .won
                return [.job(.won)]
            }
            phase = .draft
            draft = rollDraft()
            if contract != nil { planContract() }
            return [.draftReady]
        }

        var events: [BreachEvent] = []
        let dt = rule == nil ? dt : ruleTime(dt)
        clock += dt
        let lineHeld = holding && !chain.isEmpty
        // COLD BOOT slows the grid, never the RAM clock.
        let world = lineHeld ? dt * (1 - 0.22 * Double(level(.cold))) : dt
        if fever > 0 {
            fever -= dt
            if fever <= 0 {
                fever = 0
                heat = 0
                events.append(.feverEnded)
            }
        }
        ram -= dt * (config.drain * drainFactor + (lineHeld ? config.holdDrain : 0))
            * (fever > 0 ? 0.5 : 1)
        for i in cooldowns.indices where cooldowns[i] > 0 { cooldowns[i] -= world }

        ageNodes(world, &events)
        spawnNodes(world, &events)
        runSweeps(world, &events)
        checkRAM(&events)
        if rule != nil && phase == .play {
            ruleTick(dt, &events)
            checkRAM(&events)
        }
        return events
    }

    /// A daemon you ignore corrupts into a firewall. Linked nodes do not age.
    mutating func ageNodes(_ world: Double, _ events: inout [BreachEvent]) {
        for id in nodes.map(\.id) {
            guard let i = index(of: id), !nodes[i].linked else { continue }
            nodes[i].life -= world
            if nodes[i].life <= 0 {
                switch nodes[i].kind {
                case .daemon, .armored, .worm:
                    if fever > 0 {
                        nodes[i].life = 0.5
                    } else {
                        nodes[i].kind = .firewall
                        nodes[i].shell = false
                        nodes[i].life = config.firewallLife
                        nodes[i].maxLife = config.firewallLife
                        events.append(.corrupted(cell: nodes[i].cell))
                    }
                default:
                    events.append(.faded(cell: nodes[i].cell))
                    nodes.remove(at: i)
                }
                continue
            }
            guard nodes[i].kind == .worm else { continue }
            nodes[i].hop -= world
            guard nodes[i].hop <= 0 else { continue }
            nodes[i].hop = config.wormHop
            let from = nodes[i].cell
            let open = adjacent(from).filter { index(at: $0) == nil && cooldowns[$0] <= 0 }
            if !open.isEmpty {
                nodes[i].cell = open[randomInt(open.count)]
                events.append(.hopped(id: id, from: from, to: nodes[i].cell))
            }
        }
    }

    mutating func spawnNodes(_ world: Double, _ events: inout [BreachEvent]) {
        spawnTimer += world
        let interval = spawnInterval
        var live = nodes.filter { $0.kind != .firewall }.count
        while spawnTimer >= interval && live < targetCount {
            guard let node = spawn() else { break }
            spawnTimer -= interval
            live += 1
            events.append(.spawned(cell: node.cell, kind: node.kind))
        }
        spawnTimer = min(spawnTimer, interval)
    }

    mutating func spawn() -> BreachNode? {
        let free = (0..<cellCount).filter { cooldowns[$0] <= 0 && index(at: $0) == nil }
        guard !free.isEmpty else { return nil }
        let cell = free[randomInt(free.count)]
        let roll = randomUnit()
        var kind = BreachKind.daemon
        if fever <= 0 {
            let wall = min(config.firewallMax,
                           config.firewallChance + config.firewallPerLayer * Double(layer - 1))
            let cache = config.cacheChance * Double(1 + level(.honeypot))
            let armored = layer >= config.armoredFrom ? config.armoredChance : 0
            let worm = layer >= config.wormFrom ? config.wormChance : 0
            if roll < wall { kind = .firewall }
            else if roll < wall + cache { kind = .cache }
            else if roll < wall + cache + armored { kind = .armored }
            else if roll < wall + cache + armored + worm { kind = .worm }
        }
        let span: Double
        switch kind {
        case .firewall: span = config.firewallLife
        case .cache:    span = life * 0.75
        case .armored:  span = life * 1.25
        default:        span = life
        }
        let node = BreachNode(id: nextID, cell: cell, kind: kind, life: span, maxLife: span,
                              shell: kind == .armored, hop: config.wormHop)
        nextID += 1
        nodes.append(node)
        return node
    }

    mutating func runSweeps(_ world: Double, _ events: inout [BreachEvent]) {
        if layer >= config.sweepFrom && fever <= 0 {
            sweepTimer += world
            let every = isBoss ? config.sweepBoss
                : max(4.5, config.sweepEvery - 0.25 * Double(layer - config.sweepFrom))
            if sweepTimer >= every {
                sweepTimer = 0
                let axis: BreachSweep.Axis = randomInt(2) == 0 ? .row : .column
                let index = randomInt(columns)
                sweeps.append(BreachSweep(axis: axis, index: index))
                events.append(.sweepWarning(axis: axis, index: index))
            }
        }
        for i in sweeps.indices {
            sweeps[i].time += world
            guard !sweeps[i].fired, sweeps[i].time >= config.sweepWarn else { continue }
            sweeps[i].fired = true
            let sweep = sweeps[i]
            events.append(.sweepFired(axis: sweep.axis, index: sweep.index))
            let severed = holding && chain.contains { id in
                nodes.contains { $0.id == id && isOn(sweep, cell: $0.cell) }
            }
            if severed { cut(.sweep, cell: nil, &events) }
        }
        let lifetime = config.sweepWarn + config.sweepLive
        sweeps.removeAll { $0.time >= lifetime }
    }

    func isOn(_ sweep: BreachSweep, cell: Int) -> Bool {
        (sweep.axis == .row ? cell / columns : cell % columns) == sweep.index
    }

    /// The last instant before a trace severs the line: letting go there pays extra.
    func isClutch(_ line: [BreachNode]) -> Bool {
        let from = config.sweepWarn - config.clutchWindow
        return sweeps.contains { sweep in
            !sweep.fired && sweep.time >= from && line.contains { isOn(sweep, cell: $0.cell) }
        }
    }

    func adjacent(_ cell: Int) -> [Int] {
        let row = cell / columns, col = cell % columns
        var out: [Int] = []
        if row > 0 { out.append(cell - columns) }
        if row < columns - 1 { out.append(cell + columns) }
        if col > 0 { out.append(cell - 1) }
        if col < columns - 1 { out.append(cell + 1) }
        return out
    }

    func isNear(_ a: Int, _ b: Int) -> Bool {
        a != b && abs(a / columns - b / columns) <= 1 && abs(a % columns - b % columns) <= 1
    }

    mutating func checkRAM(_ events: inout [BreachEvent]) {
        guard ram <= 0, phase == .play else { return }
        let kept = rule == nil ? [] : shelter()
        defer { nodes += kept }
        if level(.reboot) > 0 && !rebootUsed {
            rebootUsed = true
            ram = min(ramMax, 10)
            nodes.removeAll { $0.kind == .firewall }
            events.append(.rebooted)
            return
        }
        ram = 0
        phase = .over
        holding = false
        chain = []
        events.append(.gameOver)
    }

    // MARK: Touch, in grid units (0…columns on both axes)

    /// A press claims the whole cell it lands in.
    mutating func press(x: Double, y: Double) -> [BreachEvent] {
        guard phase == .play else { return [] }
        holding = true
        chain = []
        for i in nodes.indices { nodes[i].linked = false }
        finger = (x, y)
        guard let cell = cellIndex(x, y) else {
            inside = -1
            return []
        }
        inside = cell
        var events: [BreachEvent] = []
        enter(cell, &events)
        return events
    }

    /// A drag links a cell only when it passes near the centre, and firewalls are
    /// smaller still, so slipping between two of them diagonally is a fair move.
    mutating func move(x: Double, y: Double) -> [BreachEvent] {
        guard holding, phase == .play else { return [] }
        var events: [BreachEvent] = []
        let from = finger
        let steps = max(1, Int((distance(x - from.x, y - from.y) / 0.12).rounded(.up)))
        for i in 1...steps {
            guard holding else { break }
            let px = from.x + (x - from.x) * Double(i) / Double(steps)
            let py = from.y + (y - from.y) * Double(i) / Double(steps)
            guard let cell = cellIndex(px, py) else {
                inside = -1
                continue
            }
            if cell == inside { continue }
            let offset = distance(px - Double(cell % columns) - 0.5, py - Double(cell / columns) - 0.5)
            let isWall = nodes.contains { $0.cell == cell && $0.kind == .firewall }
            if offset <= (isWall ? config.wallRadius : config.linkRadius) {
                inside = cell
                enter(cell, &events)
            } else if inside >= 0 {
                let away = distance(px - Double(inside % columns) - 0.5,
                                    py - Double(inside / columns) - 0.5)
                if away > 0.62 { inside = -1 }
            }
        }
        finger = (x, y)
        return events
    }

    /// Letting go is the trigger: the whole line detonates.
    mutating func release() -> [BreachEvent] {
        guard phase == .play, holding else { return [] }
        guard !chain.isEmpty else {
            holding = false
            return []
        }
        var events: [BreachEvent] = []
        resolve(circuit: false, &events)
        return events
    }

    func cellIndex(_ x: Double, _ y: Double) -> Int? {
        guard x >= 0, y >= 0, x < Double(columns), y < Double(columns) else { return nil }
        return Int(y) * columns + Int(x)
    }

    mutating func enter(_ cell: Int, _ events: inout [BreachEvent]) {
        guard let i = index(at: cell) else { return }
        if rule != nil && ruleEnter(i, &events) { return }
        enterPlain(cell, &events)
    }

    /// What a cell does by itself, without a campaign rule in between.
    mutating func enterPlain(_ cell: Int, _ events: inout [BreachEvent]) {
        guard let i = index(at: cell) else { return }
        if nodes[i].kind == .firewall {
            nodes.remove(at: i)
            cooldowns[cell] = config.cooldown
            if layerGhosts > 0 {
                layerGhosts -= 1
                events.append(.ghosted(cell: cell))
            } else if deckGhosts > 0 {
                deckGhosts -= 1
                events.append(.ghosted(cell: cell))
            } else {
                cut(.wall, cell: cell, &events)
            }
            return
        }
        if nodes[i].linked {
            if nodes[i].id == chain.first && chain.count >= circuitMin {
                resolve(circuit: true, &events)
            }
            return
        }
        if nodes[i].shell && chain.count < 2 {
            nodes[i].shell = false
            nodes[i].life = max(nodes[i].life, 1.2)
            events.append(.cracked(cell: cell))
            return
        }
        nodes[i].shell = false
        nodes[i].linked = true
        chain.append(nodes[i].id)
        events.append(.linked(cell: cell, kind: nodes[i].kind, count: chain.count))
    }

    mutating func cut(_ reason: BreachEvent.CutReason, cell: Int?,
                      _ events: inout [BreachEvent]) {
        if rule?.stasisReady == true {
            rule!.stasisReady = false
            events.append(.job(.stasis(cell: cell)))
            return
        }
        var cells: [Int] = []
        for id in chain {
            guard let i = index(of: id) else { continue }
            cells.append(nodes[i].cell)
            nodes[i].linked = false
            nodes[i].life = max(nodes[i].life, 0.8)
        }
        chain = []
        holding = false
        ram -= config.cutCost
        if fever <= 0 { heat *= 0.5 }
        stats.cuts += 1
        events.append(.cut(reason: reason, cell: cell, cells: cells))
        checkRAM(&events)
    }

    mutating func resolve(circuit: Bool, _ events: inout [BreachEvent]) {
        if job == nil { detonate(circuit: circuit, &events) } else { ruleResolve(circuit: circuit, &events) }
    }

    mutating func detonate(circuit: Bool, _ events: inout [BreachEvent]) {
        let hit = chain.compactMap { id in nodes.first { $0.id == id } }
        let count = hit.count
        let arcs = nodes.filter { node in
            !node.linked && node.kind != .firewall && hit.contains { isNear($0.cell, node.cell) }
        }.prefix(level(.fork) + bonusArcs)
        var burned: [BreachNode] = []
        if circuit {
            burned = nodes.filter { $0.kind == .firewall }
        } else if level(.burner) > 0 && count >= 5 {
            burned = nodes.filter { node in
                node.kind == .firewall && hit.contains { isNear($0.cell, node.cell) }
            }
        }

        let sum = (hit + arcs).reduce(0) { $0 + config.points($1.kind) } + burned.count * 10
        let clutch = isClutch(hit)
        let twisted = twistBonus(hit, clutch: clutch)
        let mult = multiplier(links: count)
            * (fever > 0 ? config.feverMult : 1)
            * (circuit ? config.circuitMult + 0.5 * Double(level(.circuit)) : 1)
            * (clutch ? config.clutchMult : 1)
            * twisted.factor
        let damage = Int((Double(sum) * mult).rounded())
        score += damage
        core -= damage

        let links = Double(count)
        let refill = (count > 1 ? config.refillLink : config.refillSolo) * links
            + (deck.linkBonus + 0.13 * Double(level(.leech))) * links
            + config.refillLong * Double(max(0, count - 2))
        ram = min(ramMax, ram + refill)

        let gone = Set((hit + arcs + burned).map(\.id))
        for node in nodes where gone.contains(node.id) {
            cooldowns[node.cell] = config.cooldown + 0.05 * links
        }
        nodes.removeAll { gone.contains($0.id) }
        chain = []
        holding = false
        stats.bestChain = max(stats.bestChain, count)
        stats.links += count
        if circuit { stats.circuits += 1 }
        if clutch { stats.clutches += 1 }
        events.append(.detonated(BreachDetonation(
            cells: hit.map(\.cell), kinds: hit.map(\.kind), arcs: arcs.map(\.cell),
            burned: burned.map(\.cell), damage: damage, circuit: circuit, clutch: clutch,
            refill: refill, gain: damage, note: twisted.note)))

        if core <= 0 {
            overkill = -core
            core = 0
            let bonus = layer * config.breachBonus
            score += bonus
            ram = min(ramMax, ram + config.refillLayer)
            phase = .breach
            phaseTimer = 0
            nodes = []
            sweeps = []
            events.append(.breached(layer: layer, bonus: bonus))
            return
        }
        guard fever <= 0, count >= 3 else { return }
        heat += config.heatPerLink * links * (1 + 0.35 * Double(level(.surge)))
        guard heat >= 1 else { return }
        heat = 1
        fever = feverMax
        stats.fevers += 1
        sweeps = []
        for i in nodes.indices where nodes[i].kind == .firewall {
            nodes[i].kind = .daemon
            nodes[i].life = life
            nodes[i].maxLife = life
        }
        events.append(.feverStarted)
    }

    /// Training only: replace the board with a fixed position.
    mutating func setUp(_ placed: [(cell: Int, kind: BreachKind)], sweepRow: Int?, ram: Double, coreLeft: Int?) {
        guard phase == .play else { return }
        cancelTouch()
        nodes = placed.map { cell, kind in
            defer { nextID += 1 }
            return BreachNode(id: nextID, cell: cell, kind: kind, life: life, maxLife: life,
                              shell: kind == .armored, hop: config.wormHop)
        }
        cooldowns = Array(repeating: 0, count: cellCount)
        sweeps = sweepRow.map { [BreachSweep(axis: .row, index: $0)] } ?? []
        self.ram = min(ramMax, ram)
        core = coreLeft ?? coreMax
    }

    /// Pausing or losing the touch drops the line without detonating or punishing it.
    mutating func cancelTouch() {
        for i in nodes.indices { nodes[i].linked = false }
        chain = []
        holding = false
    }
}

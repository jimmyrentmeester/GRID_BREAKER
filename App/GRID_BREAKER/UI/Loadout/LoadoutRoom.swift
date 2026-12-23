import SwiftUI

/// The board of the Loadout screen: a real one, on the real engine, that plays itself until
/// you touch it. It only shows what you try on; nothing on it counts.
@MainActor
final class LoadoutRoom {
    let scene = BreachScene(colors: .equipped())
    private var engine = BreachEngine.fittingRoom(seed: .random(in: .min ... .max))
    private var hand = LoadoutHand(seed: .random(in: .min ... .max))
    private var snapshot: BreachSnapshot
    /// Your line makes sounds, the hand's does not: this screen may stay open for a while.
    private var isMine = false
    private let haptics = Haptics()

    init() {
        snapshot = engine.snapshot
        scene.isGentle = true
        scene.onCue = { [weak self] in self?.feel($0) }
        scene.beginRun()
    }

    func wear(_ look: Wear, _ palette: Palette, _ line: TrailSkin) {
        scene.wear = look
        scene.colors = .of(palette, line)
    }

    /// What you just tried on says hello.
    func greet(_ slot: LoadoutSlot) {
        switch slot {
        case .core:
            scene.coreHit = 1
            scene.ring(scene.core, scene.colors.primary, radius: Float(scene.layout.coreRadius) * 2.4, life: 0.5)
        case .daemons, .palette:
            for node in snapshot.nodes {
                scene.pulse[node.cell] = 1
                scene.ring(scene.center(node.cell), scene.tint(node.kind), radius: scene.cellSize * 0.7)
            }
        case .line, .icon:
            break
        }
        if slot == .palette { scene.wave(scene.boardCenter, 1, speed: 700) }
    }

    func celebrate() {
        for tint in [scene.colors.primary, scene.colors.secondary, scene.colors.accent] { scene.burst(scene.core, tint, 26, 560, 1.4) }
        scene.wave(scene.core, 1.4, speed: 800)
    }

    // MARK: Frame

    func frame(_ elapsed: Double) -> (NeonUniforms, [NeonInstance]) {
        apply(engine.tick(elapsed))
        if engine.phase == .draft {
            engine = .fittingRoom(seed: .random(in: .min ... .max))
            snapshot = engine.snapshot
            hand.rest(0.4)
            scene.beginLayer(warp: 0.5)
        }
        if !isMine {
            apply(hand.advance(elapsed, &engine))
            scene.finger = hand.finger.map(point)
        }
        scene.showsFinger = !isMine
        let picture = scene.frame(Float(elapsed), snapshot)
        scene.hitPause = 0
        return picture
    }

    private func point(_ p: LoadoutHand.Point) -> Vec {
        let side = scene.layout.cellSize(snapshot.columns), board = scene.layout.board
        return Vec(CGPoint(x: board.minX + p.x * side, y: board.minY + p.y * side))
    }

    private func apply(_ events: [BreachEvent]) {
        snapshot = engine.snapshot
        guard !events.isEmpty else { return }
        scene.handle(events, snapshot)
        events.forEach(feel)
    }

    // MARK: Touch

    func press(_ press: NeonStageView.Press) {
        switch press {
        case let .down(at):
            let g = scene.layout.grid(at, columns: snapshot.columns)
            guard g.y > -0.4, g.y < Double(snapshot.columns) + 0.4, g.x > -0.4, g.x < Double(snapshot.columns) + 0.4 else { return }
            if engine.holding { apply(engine.release()) }
            isMine = true
            scene.finger = Vec(at)
            apply(engine.press(x: g.x, y: g.y))
        case let .move(at):
            guard isMine, scene.finger != nil else { return }
            let g = scene.layout.grid(at, columns: snapshot.columns)
            scene.finger = Vec(at)
            apply(engine.move(x: g.x, y: g.y))
        case .up, .lost:
            guard isMine else { return }
            if case .up = press { apply(engine.release()) } else { engine.cancelTouch(); snapshot = engine.snapshot }
            scene.finger = nil
            isMine = false
            hand.rest(3)
        }
    }

    // MARK: Sound

    /// Until the blast of your own line has landed.
    private var hears = false

    private func feel(_ event: BreachEvent) {
        let audio = AudioEngine.shared
        func side(_ cell: Int) -> Float { AudioEngine.pan(cell: cell, columns: snapshot.columns) }
        switch event {
        case let .linked(cell, _, count):
            hears = isMine
            guard isMine else { return }
            audio.play(.link, step: count - 1, pan: side(cell))
            haptics.impact(.light, intensity: 0.7)
        case .cut:
            guard isMine else { return }
            audio.play(.cut)
            haptics.error()
        default:
            break
        }
    }

    private func feel(_ cue: BreachScene.Cue) {
        guard hears, case let .pop(index, count, cell) = cue else { return }
        AudioEngine.shared.play(.pop, step: index, pan: AudioEngine.pan(cell: cell, columns: snapshot.columns))
        haptics.impact(.medium, intensity: 0.6)
        if index >= count - 1 { hears = false }
    }
}

/// The room, full screen, behind the shelves.
struct LoadoutStage: UIViewRepresentable {
    let room: LoadoutRoom
    let calm: Bool
    let paused: Bool

    func makeUIView(context: Context) -> NeonStageView {
        let view = NeonStageView(maximumFPS: 60)
        view.onFrame = { [weak room] dt in room?.frame(dt) }
        view.onPress = { [weak room] in room?.press($0) }
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: NeonStageView, context: Context) {
        room.scene.calm = calm
        view.isPaused = paused
    }
}

/// One look by itself on a small stage of its own, for the end of a run.
struct LookSample: UIViewRepresentable {
    let item: LoadoutItem
    let calm: Bool

    @MainActor final class Coordinator { let scene = BreachScene(colors: .equipped()) }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NeonStageView {
        let view = NeonStageView(maximumFPS: 60), scene = context.coordinator.scene
        if case let .palette(palette) = item { scene.colors = .of(palette, TrailSkins.equipped) }
        view.onFrame = { [weak scene] dt in scene?.frame(Float(dt), nil) }
        view.onLayout = { [weak scene, item] size in
            guard let scene, let sample = item.sample, size.width > 0 else { return }
            scene.layout = BreachLayout(room: CGRect(origin: .zero, size: size), in: size)
            // Leaves room for the parts that stick out.
            let frame = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.16, dy: size.height * 0.16)
            scene.props = [StageProp(id: item.id, kind: sample, frame: frame)]
        }
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: NeonStageView, context: Context) { context.coordinator.scene.calm = calm }
}

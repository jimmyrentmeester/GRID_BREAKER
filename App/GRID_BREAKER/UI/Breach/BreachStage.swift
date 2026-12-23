import MetalKit
import SwiftUI

/// The Metal surface. It asks its source for a frame on every display refresh and, for
/// the game, passes raw touches on. Runs at whatever the display can do, up to 120 Hz.
final class NeonStageView: MTKView, MTKViewDelegate {
    var onFrame: ((Double) -> (NeonUniforms, [NeonInstance])?)?
    var onLayout: ((CGSize) -> Void)?
    var model: BreachModel?
    /// Raw touches for a board that is not a run.
    var onPress: ((Press) -> Void)?
    enum Press { case down(CGPoint), move(CGPoint), up, lost }
    /// Numbers are never smaller than this; higher where the stage is shown shrunk.
    var smallestText: CGFloat = 0
    /// Pixels per point, as a share of what the screen has. MTKView gets this wrong in a view that
    /// is scaled down: it asks for more pixels the smaller it is shown, past what Metal allows.
    var detail: CGFloat = 1 {
        didSet {
            guard detail != oldValue else { return }
            autoResizeDrawable = detail >= 1
            setNeedsLayout()
        }
    }

    private let renderer: NeonRenderer?
    private var last: CFTimeInterval = 0
    private weak var tracked: UITouch?
    private let countLabel = UILabel()
    private let multLabel = UILabel()
    private var markLabels: [UILabel] = []

    init(maximumFPS: Int) {
        renderer = NeonRenderer()
        super.init(frame: .zero, device: NeonPipelines.shared?.device)
        colorPixelFormat = NeonPipelines.screenFormat
        framebufferOnly = true
        isOpaque = true
        isMultipleTouchEnabled = false
        preferredFramesPerSecond = maximumFPS
        renderer?.budget = 1 / Double(maximumFPS)
        delegate = self
        for (label, size) in [(countLabel, 44.0), (multLabel, 14.0)] {
            label.font = .monospacedSystemFont(ofSize: size, weight: .black)
            label.textAlignment = .center
            label.isHidden = true
            label.layer.shadowOpacity = 0.9
            label.layer.shadowRadius = 8
            label.layer.shadowOffset = .zero
            addSubview(label)
        }
        countLabel.textColor = .white
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !autoResizeDrawable {
            let scale = UIScreen.main.scale * detail
            drawableSize = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        }
        onLayout?(bounds.size)
    }

    // MARK: Frames

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        // A hiccup must never cost the player RAM, so one frame is at most 1/20 s.
        let dt = last == 0 ? 0 : min(0.05, now - last)
        last = now
        guard bounds.width > 0, let (uniforms, instances) = onFrame?(dt) else { return }
        renderer?.draw(in: view, uniforms: uniforms, instances: instances)
        updateLabels()
        updateMarks()
    }

    /// Numbers that belong to things on the board. Labels are reused from frame to frame.
    private func updateMarks() {
        guard let marks = model?.scene.marks else { return }
        while markLabels.count < marks.count {
            let label = UILabel()
            label.font = .monospacedSystemFont(ofSize: 40, weight: .black)
            label.textAlignment = .center
            label.layer.shadowOpacity = 1
            label.layer.shadowRadius = 8
            label.layer.shadowOffset = .zero
            insertSubview(label, belowSubview: countLabel)
            markLabels.append(label)
        }
        for (i, label) in markLabels.enumerated() {
            label.isHidden = i >= marks.count
            guard i < marks.count else { continue }
            let mark = marks[i]
            if label.text != mark.text {
                label.text = mark.text
                label.bounds = CGRect(origin: .zero, size: label.intrinsicContentSize)
            }
            label.textColor = UIColor(Color(mark.tint))
            label.layer.shadowColor = UIColor(Color(mark.glow)).cgColor
            let size = max(mark.size, smallestText) / 40
            label.transform = CGAffineTransform(scaleX: size, y: size)
            label.center = CGPoint(x: CGFloat(mark.at.x), y: CGFloat(mark.at.y))
        }
    }

    /// Chain length and multiplier ride above the finger, where you are looking anyway.
    private func updateLabels() {
        guard let model else { return }
        let state = model.snapshot, count = state.chain.count
        let want = state.rule?.want ?? 0
        let visible = count > (want > 0 ? 0 : 1) && state.holding && model.scene.finger != nil
        countLabel.isHidden = !visible
        multLabel.isHidden = !visible || want > 0 || state.rule?.job.countsDamage == false
        guard visible, let finger = model.scene.finger else { return }
        let x = min(max(46, CGFloat(finger.x)), bounds.width - 46)
        let y = max(model.scene.layout.board.minY - 6, CGFloat(finger.y) - 104)
        let text = want > 0 ? "\(count)/\(want)" : "\(count)"
        if countLabel.text != text {
            countLabel.text = text
            multLabel.text = String(format: "×%.1f", state.multiplier)
            multLabel.textColor = UIColor(NeonTheme.gold)
            countLabel.layer.shadowColor = UIColor(NeonTheme.cyan).cgColor
            countLabel.textColor = want == 0 ? .white : count == want ? UIColor(NeonTheme.gold) : count > want ? UIColor(NeonTheme.danger) : .white
            countLabel.bounds = CGRect(x: 0, y: 0, width: 150, height: 54)
            multLabel.bounds = CGRect(x: 0, y: 0, width: 90, height: 20)
            let size = 0.62 + min(0.6, CGFloat(count) * 0.07)
            countLabel.transform = CGAffineTransform(scaleX: size * 1.35, y: size * 1.35)
            UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.5, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.countLabel.transform = CGAffineTransform(scaleX: size, y: size)
            }
        }
        countLabel.center = CGPoint(x: x, y: y)
        let small = max(1, smallestText / 14)
        multLabel.transform = CGAffineTransform(scaleX: small, y: small)
        multLabel.center = CGPoint(x: x, y: y + 24 + 10 * small)
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard model != nil || onPress != nil, tracked == nil, let touch = touches.first else { return }
        tracked = touch
        model?.touchBegan(touch.location(in: self))
        onPress?(.down(touch.location(in: self)))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = tracked, touches.contains(touch) else { return }
        // Every sample the digitizer took, so a fast flick never skips a node.
        for sample in event?.coalescedTouches(for: touch) ?? [touch] {
            model?.touchMoved(sample.location(in: self))
            onPress?(.move(sample.location(in: self)))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = tracked, touches.contains(touch) else { return }
        tracked = nil
        model?.touchMoved(touch.location(in: self))
        model?.touchEnded()
        onPress?(.up)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = tracked, touches.contains(touch) else { return }
        tracked = nil
        model?.dropLine()
        onPress?(.lost)
    }
}

/// The playing field of a run.
struct BreachStage: UIViewRepresentable {
    let model: BreachModel
    let layout: BreachLayout
    let calm: Bool
    let paused: Bool
    var maximumFPS = UIScreen.main.maximumFramesPerSecond
    /// Pixels per point, as a share of what the screen has. For a stage that is shown smaller.
    var detail: CGFloat = 1

    func makeUIView(context: Context) -> NeonStageView {
        let view = NeonStageView(maximumFPS: maximumFPS)
        view.model = model
        view.onFrame = { [weak model] dt in model?.frame(dt) }
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Game board"
        view.accessibilityTraits = .allowsDirectInteraction
        return view
    }

    func updateUIView(_ view: NeonStageView, context: Context) {
        model.scene.layout = layout
        model.scene.calm = calm
        view.isPaused = paused
        view.detail = detail
        if detail < 1 { view.smallestText = 12 / detail }
    }
}

/// The same field for Endless, Daily and Protocol. Cells stay SwiftUI on top,
/// so tapping and VoiceOver work as they always did; this draws what is in them.
struct ClassicStage: UIViewRepresentable {
    let model: GameViewModel
    let layout: BreachLayout
    let calm: Bool

    func makeUIView(context: Context) -> NeonStageView {
        let view = NeonStageView(maximumFPS: UIScreen.main.maximumFramesPerSecond)
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.onFrame = { [weak model] dt in
            guard let model else { return nil }
            return model.scene.frame(Float(dt), classic: model.snapshot, progress: model.coreProgress)
        }
        return view
    }

    func updateUIView(_ view: NeonStageView, context: Context) {
        model.scene.layout = layout
        model.scene.calm = calm
    }
}

/// The same world without a run: the tunnel, and on the main menu an idling core.
struct NeonBackdrop: UIViewRepresentable {
    /// Centre of the core as a fraction of the height; the menu keeps its text clear of it.
    let coreHeight: CGFloat
    let showsCore: Bool
    /// Changes with every screen: moving through the menus is a short dive.
    let place: Int
    /// Read so that an equipped or previewed palette recolours the world at once.
    let palette: String
    /// Campaign screens: whose colours, and what floats where.
    var corp: Corp?
    var props: [StageProp] = []
    let calm: Bool

    @MainActor final class Coordinator {
        let scene = BreachScene(colors: .equipped())
        var place: Int?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NeonStageView {
        // Atmosphere does not need 120 Hz, and half of it is kind to the battery.
        let view = NeonStageView(maximumFPS: 60)
        let scene = context.coordinator.scene
        view.onFrame = { [weak scene] dt in scene?.frame(Float(dt), nil) }
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: NeonStageView, context: Context) {
        let coordinator = context.coordinator, scene = coordinator.scene
        let height = coreHeight, showsCore = showsCore
        scene.colors = .equipped()
        scene.wear = .equipped()
        scene.calm = calm
        scene.corp = corp
        scene.props = props
        if let old = coordinator.place, old != place { scene.surge(0.4) }
        coordinator.place = place
        view.onLayout = { [weak scene] size in
            guard let scene, size.width > 0 else { return }
            let target = CGPoint(x: size.width / 2, y: size.height * height)
            if scene.idle == nil || scene.layout.size != size {
                scene.layout = BreachLayout(size: size, safeTop: 0, safeBottom: 0)
                scene.layout.core = target
            }
            scene.idle = (target, showsCore)
        }
        view.setNeedsLayout()
    }
}

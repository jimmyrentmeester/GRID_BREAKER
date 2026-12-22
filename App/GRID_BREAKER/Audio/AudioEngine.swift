import Foundation
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

/// Game audio: effects from the bundled `Sounds/` folder, and a soundtrack in layers that
/// follows the game (`Soundtrack`). Both are rendered by `scripts/sound`. Defensive
/// throughout: if audio fails to start, the game plays on silently.
///
/// Shared singleton: audio is a global service; the game and the menus just call `play`,
/// and the running mode says what the music should express through `score`.
@MainActor
final class AudioEngine {
    static let shared = AudioEngine()

    /// One-shot effects, each traced to a real game event (mirrors the juice layer). The
    /// raw value is the file name.
    enum SFX: String, CaseIterable, Sendable {
        // Drawing and detonating a line. Notes of the scale the soundtrack is in.
        case link, linkArmored = "link_armored", linkCache = "link_cache", linkWorm = "link_worm"
        case pop, popSlow = "pop_slow", coreHit = "core_hit", coreBreach = "core_breach"
        case slowDown = "slow_down", speedUp = "speed_up", clutch
        case sweepWarn = "sweep_warn", sweepFire = "sweep_fire", cut, corrupt, crack
        case draft, install, dive
        // Shared
        case fever, feverEnd = "fever_end", ramLow = "ram_low", gameOver = "game_over", win
        case start, count, milestone, record, powerUp = "power_up", uiTap = "ui_tap"
        // The tap modes
        case decode, decodeWorm = "decode_worm", decodeBig = "decode_big", decodeArmored = "decode_armored", miss

        /// How many pitches the sound was rendered at; `play(_:step:)` walks up them.
        var steps: Int {
            switch self {
            case .link, .pop, .popSlow: return 12
            case .decode: return 8
            default: return 1
            }
        }

        /// Heavy sounds push the music aside: down to this level, and back in so many seconds.
        var duck: (depth: Double, release: Double)? {
            switch self {
            case .coreBreach, .win: return (0.30, 0.35)
            case .cut:              return (0.40, 0.35)
            case .gameOver:         return (0.15, 0.90)
            case .fever, .record:   return (0.60, 0.35)
            default:                return nil
            }
        }
    }

    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: LoopMixer.sampleRate, channels: 2)!
    private let soundtrack = Soundtrack()
    private let bus = AVAudioMixerNode()
    private let sfxBus = AVAudioMixerNode()
    /// Catches the peaks when a core breaks in the middle of a full mix.
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private var sfxPool: [AVAudioPlayerNode] = []
    private var sfxIndex = 0
    private var buffers: [SFX: [AVAudioPCMBuffer]] = [:]

    private(set) var isRunning = false
    /// Master toggle (persisted in settings). Stops and starts effects and music.
    var enabled = true { didSet { soundtrack.enabled = enabled } }
    /// Independent channel volumes (0…1), persisted in settings.
    var sfxVolume: Double = 0.7 { didSet { sfxBus.outputVolume = Float(max(0, min(1, sfxVolume))) } }
    var musicVolume: Double = 0.85 { didSet { soundtrack.volume = max(0, min(1, musicVolume)) } }

    /// What the music should express. Set it as often as you like: once per frame is fine.
    var score = MusicScore.menu { didSet { soundtrack.score = score } }
    /// How deep in slow motion the game is (0…1): the music brakes and goes under water.
    var slow: Double = 0 { didSet { soundtrack.slow = slow } }

    // MARK: Lifecycle

    /// One-time graph/buffer/observer setup done. Kept separate from `isRunning` so a
    /// failed `engine.start()` (e.g. launch during a phone call) retried later via
    /// `resume()` → `start()` can't attach a second pool or duplicate observers.
    private var didSetup = false

    /// Configure the audio session, build the graph and start the engine. Idempotent.
    func start() {
        guard !isRunning else { return }
        #if canImport(UIKit)
        // .ambient: respects the ring/silent switch and mixes politely, as a casual
        // arcade game should.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif

        if !didSetup {
            didSetup = true
            for node in [bus, sfxBus, limiter, soundtrack.node] as [AVAudioNode] { engine.attach(node) }
            engine.connect(soundtrack.node, to: bus, format: format)
            engine.connect(sfxBus, to: bus, format: format)
            engine.connect(bus, to: limiter, format: format)
            engine.connect(limiter, to: engine.mainMixerNode, format: format)
            // The step to the device's own sample rate comes after the limiter and can add a hair.
            engine.mainMixerNode.outputVolume = 0.94
            for _ in 0..<16 {                   // a pool, so a long line's pops overlap
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: sfxBus, format: format)
                sfxPool.append(node)
            }
            loadEffects()
            registerObservers()
        }
        sfxBus.outputVolume = Float(max(0, min(1, sfxVolume)))

        engine.prepare()
        do {
            try engine.start()
            isRunning = true
            sfxPool.forEach { $0.play() }
        } catch {
            isRunning = false      // game continues silently
        }
        soundtrack.start()
    }

    private var isResuming = false

    /// Self-heal: recover audio after an interruption, a route or config change, or coming
    /// back to the foreground, but NOT on every screen change (that churn caused
    /// intermittent main-thread hangs). The reentrancy guard stops a restart from looping
    /// via the configuration-change notification it can emit.
    func resume() {
        guard isRunning else { start(); return }
        guard !isResuming else { return }
        isResuming = true
        defer { isResuming = false }
        #if canImport(UIKit)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
        if engine.isRunning {
            sfxPool.forEach { if !$0.isPlaying { $0.play() } }
        }
    }

    private func registerObservers() {
        let nc = NotificationCenter.default
        // The engine stops itself on a route/config change: restart it.
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        }
        #if canImport(UIKit)
        // Audio-session interruption (calls, other apps, system sounds): resume on end.
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            MainActor.assumeIsolated { self?.resume() }
        }
        // Returning to the foreground is a reliable moment to re-check audio.
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        }
        #endif
    }

    // MARK: Effects

    /// `step` selects the pitch (clamped to the top) of the sounds that have more than
    /// one, so a chain climbs the scale. `gain` is relative to how the sound was mixed.
    func play(_ sfx: SFX, step: Int = 0, gain: Float = 1) {
        guard isRunning, engine.isRunning, enabled, let family = buffers[sfx], !family.isEmpty else { return }
        let node = sfxPool[sfxIndex]
        sfxIndex = (sfxIndex + 1) % sfxPool.count
        node.volume = gain
        node.scheduleBuffer(family[min(max(0, step), family.count - 1)], at: nil, options: .interrupts, completionHandler: nil)
        if let duck = sfx.duck { soundtrack.duck(to: duck.depth, release: duck.release) }
    }

    /// Decode every effect off the main thread. Until a sound is in, it is simply silent.
    private func loadEffects() {
        let format = format
        Task.detached(priority: .userInitiated) {
            for sfx in SFX.allCases {
                let family = Loaded((0..<sfx.steps).compactMap { step in
                    Self.read(sfx.steps == 1 ? sfx.rawValue : String(format: "%@_%02d", sfx.rawValue, step), format)
                })
                await MainActor.run { AudioEngine.shared.buffers[sfx] = family.buffers }
            }
        }
    }

    /// Buffers are filled once and never written again, so they may cross threads.
    private struct Loaded: @unchecked Sendable {
        let buffers: [AVAudioPCMBuffer]
        init(_ buffers: [AVAudioPCMBuffer]) { self.buffers = buffers }
    }

    private nonisolated static func read(_ name: String, _ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "flac", subdirectory: "Sounds"),
              let file = try? AVAudioFile(forReading: url), file.processingFormat == format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil else {
            assertionFailure("Missing or unreadable sound: \(name)")
            return nil
        }
        return buffer
    }
}

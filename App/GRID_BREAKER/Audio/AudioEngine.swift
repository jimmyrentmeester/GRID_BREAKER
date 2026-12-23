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
        case draft, install, dive, warden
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

        /// Sounds you hear over and over come in a few takes, played in turn. Same names on disk
        /// as the pitches: `crack_00`, `crack_01`...
        var takes: Int {
            switch self {
            case .linkArmored, .linkCache, .linkWorm, .coreHit, .crack, .corrupt,
                 .miss, .decodeWorm, .decodeBig, .decodeArmored: return 3
            default: return 1
            }
        }

        /// Heavy sounds push the music aside: down to this level, and back in so many seconds.
        var duck: (depth: Double, release: Double)? {
            switch self {
            case .coreBreach, .win: return (0.30, 0.35)
            case .cut:              return (0.40, 0.35)
            case .gameOver:         return (0.15, 0.90)
            case .warden:           return (0.45, 1.10)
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
    private var lastTake: [SFX: Int] = [:]

    private(set) var isRunning = false
    /// Master toggle (persisted in settings). Stops and starts effects and music.
    var enabled = true { didSet { soundtrack.enabled = enabled } }
    /// Independent channel volumes (0…1), persisted in settings.
    var sfxVolume: Double = 0.7 { didSet { sfxBus.outputVolume = effectsLevel } }
    var musicVolume: Double = 0.85 { didSet { soundtrack.volume = max(0, min(1, musicVolume)) } }

    /// A little above the slider, so the effects stay on top of a heavy soundtrack.
    private var effectsLevel: Float { Float(max(0, min(1, sfxVolume))) * 1.15 }

    /// What the music should express. Set it as often as you like: once per frame is fine.
    var score = MusicScore.menu { didSet { soundtrack.score = score } }
    /// Which tracks take turns. Changing it in Settings is heard at once.
    var playlist = MusicPlaylist() {
        didSet { if !playlist.tracks.contains(score.sector) { score.sector = playlist.track() } }
    }

    /// A run begins: the next track is up.
    func nextRun() { playlist.turn += 1 }

    /// Back in the menu, with the track that was playing.
    func enterMenu() {
        let keeps = playlist.tracks.contains(score.sector)
        score = MusicScore(sector: keeps ? score.sector : playlist.track(), scene: .menu)
    }

    /// Settings lets you hear a track, also one that is off.
    func audition(_ sector: MusicSector) { score = MusicScore(sector: sector, scene: .menu) }

    /// How deep in slow motion the game is (0…1): the music brakes and goes under water.
    var slow: Double = 0 { didSet { soundtrack.slow = slow } }

    /// How hard the music hits right now (0…1), for the core on screen. A picture drawn now is
    /// on the glass about a frame and a half later, so look that far ahead.
    var beat: Double { isRunning ? soundtrack.beat(at: CACurrentMediaTime() + 0.02) : 0 }

    /// Why there is no music while the slider is up. Shown in Settings: silence must explain itself.
    var musicNote: String? {
        if soundtrack.yields { return "Silent while another app is playing" }
        return soundtrack.unreadable.isEmpty ? nil : "Music files could not be read: " + soundtrack.unreadable.sorted().joined(separator: ", ")
    }

    // MARK: Lifecycle

    /// One-time graph/buffer/observer setup done. Kept separate from `isRunning` so a
    /// failed `engine.start()` (e.g. launch during a phone call) retried later via
    /// `resume()` → `start()` can't attach a second pool or duplicate observers.
    private var didSetup = false
    private var isObserving = false

    /// Configure the audio session, build the graph and start the engine. Idempotent, and
    /// returns at once: the sound follows when the session is open.
    func start() {
        guard !isRunning else { return }
        if !isObserving {               // first, so nothing that happens while the session opens is missed
            isObserving = true
            registerObservers()
        }
        wake { $0.launch() }
    }

    /// Opening the session can take a few tenths of a second, so that happens off the main
    /// thread. One at a time; a request that comes in meanwhile only counts if the engine
    /// is still down afterwards, so a restart cannot loop on the notification it causes. With
    /// `reopen` iOS may have closed the session in between, so then it always runs again.
    private func wake(reopen: Bool = false, _ then: @escaping @MainActor (AudioEngine) -> Void) {
        guard !isWaking else { askedAgain = true; mustReopen = mustReopen || reopen; return }
        isWaking = true
        Task {
            await Task.detached(priority: .userInitiated) { Self.openSession() }.value
            if !isAway { then(self) }
            isWaking = false
            let retry = !isAway && (mustReopen || (askedAgain && !engine.isRunning))
            askedAgain = false
            mustReopen = false
            if retry { resume() }
        }
    }
    private var isWaking = false
    private var askedAgain = false
    private var mustReopen = false

    private nonisolated static func openSession() {
        #if canImport(UIKit)
        // .ambient: respects the ring/silent switch and mixes politely, as a casual
        // arcade game should.
        let session = AVAudioSession.sharedInstance()
        if session.category != .ambient { try? session.setCategory(.ambient, options: [.mixWithOthers]) }
        try? session.setActive(true)
        #endif
    }

    private func launch() {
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
        }
        sfxBus.outputVolume = effectsLevel

        engine.prepare()
        do {
            try engine.start()
            isRunning = true
            startPool()
        } catch {
            isRunning = false      // game continues silently
        }
        soundtrack.start()
        makeRoom()
        measureLatency()
        keepWatch()
    }

    private func measureLatency() {
        #if canImport(UIKit)
        soundtrack.latency = AVAudioSession.sharedInstance().outputLatency
        #endif
    }

    /// Someone who is already listening to music or a video keeps it: ours stays silent, the
    /// effects play on top. iOS does not always say when the other app stops, so while we
    /// wait we ask again every second.
    private func makeRoom() {
        #if canImport(UIKit)
        soundtrack.yields = AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
        guard soundtrack.yields, !isWaitingForRoom else { return }
        isWaitingForRoom = true
        Task {
            try? await Task.sleep(for: .seconds(1))
            isWaitingForRoom = false
            makeRoom()
        }
        #endif
    }
    private var isWaitingForRoom = false

    /// Self-heal: recover audio after an interruption, a route or config change, or coming
    /// back to the foreground, but NOT on every screen change (that churn caused
    /// intermittent main-thread hangs).
    func resume(reopen: Bool = false) {
        wake(reopen: reopen) { $0.isRunning ? $0.restart() : $0.launch() }
    }

    private func restart() {
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
        startPool()
        makeRoom()
        measureLatency()
    }

    /// Everything down, so the next start is a clean one. After a locked screen iOS can leave an
    /// engine that says it runs and makes no sound.
    private func halt() {
        engine.stop()
        for node in sfxPool { node.stop() }
    }

    /// iOS does not always say that it took the sound away, or that we may have it back, and an
    /// attempt to start can fail. So while the game is on screen, look twice a second whether
    /// the music is still being asked for samples, and start again if not.
    private func keepWatch() {
        guard watch == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAlive() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }
    private var watch: Timer?
    private var silence = SilenceWatch()

    private func checkAlive() {
        #if canImport(UIKit)
        guard UIApplication.shared.applicationState == .active else { silence = SilenceWatch(); return }
        #endif
        guard !isAway, !isWaking, silence.mustRestart(heartbeat: soundtrack.heartbeat) else { return }
        halt()
        resume(reopen: true)
    }

    /// In the background: the engine is down, and stays down until the game is back.
    private var isAway = false

    /// A player may only start while the engine runs, and the engine can stop at any moment.
    private func startPool() {
        for node in sfxPool where engine.isRunning && !node.isPlaying { node.play() }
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
            MainActor.assumeIsolated { self?.resume(reopen: true) }
        }
        // Another app starts or stops its music while the game is open.
        nc.addObserver(forName: AVAudioSession.silenceSecondaryAudioHintNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.makeRoom() }
        }
        // Headphones in or out: the sound takes another road to the ear.
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.measureLatency() }
        }
        // Home, or the screen locks: stop by ourselves, before iOS does it halfway.
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isAway = true
                self?.halt()
            }
        }
        // Returning to the foreground is a reliable moment to re-check audio.
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isAway = false
                self?.resume(reopen: true)
            }
        }
        #endif
    }

    // MARK: Effects

    /// `step` selects the pitch (clamped to the top) of the sounds that have more than
    /// one, so a chain climbs the scale. `gain` is relative to how the sound was mixed, `pan`
    /// runs from -1 (left) to 1.
    func play(_ sfx: SFX, step: Int = 0, gain: Float = 1, pan: Float = 0) {
        guard isRunning, engine.isRunning, enabled, let family = buffers[sfx], !family.isEmpty else { return }
        let node = sfxPool[sfxIndex]
        sfxIndex = (sfxIndex + 1) % sfxPool.count
        node.volume = gain
        node.pan = pan
        var index = step
        if sfx.takes > 1 {
            index = ((lastTake[sfx] ?? -1) + 1) % family.count
            lastTake[sfx] = index
        }
        node.scheduleBuffer(family[min(max(0, index), family.count - 1)], at: nil, options: .interrupts, completionHandler: nil)
        if let duck = sfx.duck { soundtrack.duck(to: duck.depth, release: duck.release) }
    }

    /// Where a cell of the board sits between left and right. Not all the way to the sides:
    /// with headphones on, one empty ear is unpleasant.
    static func pan(cell: Int, columns: Int) -> Float {
        columns > 1 ? (Float(cell % columns) / Float(columns - 1) * 2 - 1) * 0.55 : 0
    }

    /// Decode every effect off the main thread. Until a sound is in, it is simply silent.
    private func loadEffects() {
        let format = format
        Task.detached(priority: .userInitiated) {
            for sfx in SFX.allCases {
                let family = Loaded((0..<max(sfx.steps, sfx.takes)).compactMap { step in
                    Self.read(max(sfx.steps, sfx.takes) == 1 ? sfx.rawValue : String(format: "%@_%02d", sfx.rawValue, step), format)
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

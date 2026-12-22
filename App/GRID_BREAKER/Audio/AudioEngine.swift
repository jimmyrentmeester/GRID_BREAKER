import Foundation
import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

/// Game audio. SFX are synthesized into PCM buffers and played via AVAudioEngine.
/// Music is the player's own MP3s (see `MusicPlayer`) — drop files into the
/// bundled `Music/` folder. Defensive throughout — if audio fails to start, the
/// game plays on silently (it never throws into the game loop).
///
/// Shared singleton: audio is a global service; the game/menu just call `play`.
@MainActor
final class AudioEngine {
    static let shared = AudioEngine()

    /// One-shot SFX, each traced to a real game event (mirrors the juice layer).
    enum SFX { case decode, decodeWorm, decodeBig, decodeArmored, breach, miss, bomb, fever, gameOver, uiTap, purchase, ramLow
        // BREACH
        case link, pop, popSlow, slowDown, corrupt, coreHit, coreBreach, sweepWarn, sweepFire, clutch }

    private let engine = AVAudioEngine()
    private let musicPlayer = MusicPlayer()
    private var sfxPool: [AVAudioPlayerNode] = []
    private var sfxIndex = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var buffers: [SFX: AVAudioPCMBuffer] = [:]
    /// Decode hit rendered at rising pitches — `play(.decode, step:)` walks up this
    /// as the combo climbs, so chained decodes sound like an ascending arpeggio.
    private var decodeSteps: [AVAudioPCMBuffer] = []
    /// BREACH: the line climbs a minor scale while you draw it, and the detonation
    /// answers with the same scale, louder.
    private var linkSteps: [AVAudioPCMBuffer] = []
    private var popSteps: [AVAudioPCMBuffer] = []
    private var popSlowSteps: [AVAudioPCMBuffer] = []

    private(set) var isRunning = false
    /// Master toggle (persisted in settings). Stops/starts SFX and the music.
    var enabled = true {
        didSet {
            guard oldValue != enabled else { return }
            musicPlayer.setEnabled(enabled)
        }
    }
    /// Independent channel volumes (0…1), persisted in settings. SFX defaults a
    /// little quieter than music so hits don't dominate the mix.
    var sfxVolume: Double = 0.7 { didSet { applySfxVolume() } }
    var musicVolume: Double = 0.85 { didSet { musicPlayer.setVolume(musicVolume) } }

    /// How deep in slow motion the game is (0…1): the music steps back so the moment is
    /// about the hit. Set every frame; only real changes reach the player.
    var slow: Double = 0 {
        didSet {
            guard abs(slow - appliedSlow) > 0.04 || (slow == 0 && appliedSlow != 0) else { return }
            appliedSlow = slow
            musicPlayer.duck(slow)
        }
    }
    private var appliedSlow = 0.0

    private func applySfxVolume() {
        let v = Float(max(0, min(1, sfxVolume)))
        sfxPool.forEach { $0.volume = v }
    }

    private var sampleRate: Double { format.sampleRate }

    // MARK: Lifecycle

    /// One-time graph/buffer/observer setup done — kept separate from `isRunning` so a
    /// failed `engine.start()` (e.g. launch during a phone call) retried later via
    /// `resume()` → `start()` can't attach a second SFX pool or duplicate observers.
    private var didSetup = false

    /// Configure the audio session, build buffers and start the engine. Idempotent.
    func start() {
        guard !isRunning else { return }
        #if canImport(UIKit)
        // .ambient: respects the ring/silent switch and mixes politely — standard
        // for a casual arcade game.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif

        if !didSetup {
            didSetup = true
            buildBuffers()
            for _ in 0..<12 {                   // pool so rapid SFX overlap
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: format)
                sfxPool.append(node)
            }
            engine.mainMixerNode.outputVolume = 0.9
            registerObservers()
        }
        applySfxVolume()                       // per-channel SFX level

        engine.prepare()
        do {
            try engine.start()
            isRunning = true
            sfxPool.forEach { $0.play() }
        } catch {
            isRunning = false      // game continues silently
        }

        // Music is independent of the SFX engine (plays the player's MP3s).
        musicPlayer.loadTracks()
        musicPlayer.setVolume(musicVolume)
        musicPlayer.setEnabled(enabled)
    }

    private var isResuming = false

    /// Self-heal: recover audio after an interruption / route or config change /
    /// returning to the foreground — NOT on every screen navigation (that churn caused
    /// intermittent main-thread hangs + dropped music). The reentrancy guard stops a
    /// restart from looping via the configuration-change notification it can emit.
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
        musicPlayer.resume()
    }

    // MARK: Resilience

    private func registerObservers() {
        let nc = NotificationCenter.default
        // The SFX engine stops itself on a route/config change — restart it.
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

    // MARK: Playback

    /// `step` selects the decode pitch (clamped to the top of the run); ignored by
    /// every other SFX. Lets a decode chain ascend musically with the combo.
    func play(_ sfx: SFX, step: Int = 0) {
        guard isRunning, enabled else { return }
        let steps: [AVAudioPCMBuffer]
        switch sfx {
        case .decode: steps = decodeSteps
        case .link:   steps = linkSteps
        case .pop:    steps = popSteps
        case .popSlow: steps = popSlowSteps
        default:      steps = []
        }
        let buffer = steps.isEmpty ? buffers[sfx] : steps[min(max(0, step), steps.count - 1)]
        guard let buffer else { return }
        let node = sfxPool[sfxIndex]
        sfxIndex = (sfxIndex + 1) % sfxPool.count
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    }

    // MARK: Synthesis helpers

    private func buffer(seconds: Double, _ fill: (_ i: Int, _ t: Double) -> Float) -> AVAudioPCMBuffer {
        let frames = max(1, Int(sampleRate * seconds))
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buf.frameLength = AVAudioFrameCount(frames)
        let ptr = buf.floatChannelData![0]
        for i in 0..<frames { ptr[i] = fill(i, Double(i) / sampleRate) }
        return buf
    }

    private func sine(_ f: Double, _ t: Double) -> Double { sin(2 * .pi * f * t) }
    private func saw(_ f: Double, _ t: Double) -> Double { 2 * ((t * f).truncatingRemainder(dividingBy: 1)) - 1 }
    private func square(_ f: Double, _ t: Double) -> Double { sine(f, t) >= 0 ? 1 : -1 }
    private func decayEnv(_ t: Double, _ tau: Double) -> Double { exp(-t / tau) }
    private func noise() -> Double { Double.random(in: -1...1) }
    /// Analog-style warmth/limiting.
    private func softClip(_ x: Double) -> Double { tanh(1.5 * x) }
    /// Two slightly-detuned saws — the fat "synth stab" core of the dark set.
    private func detSaw(_ f: Double, _ t: Double, det: Double = 0.006) -> Double {
        (saw(f * (1 - det), t) + saw(f * (1 + det), t)) * 0.5
    }

    /// One-pole low-pass with a per-sample cutoff. A *closing* sweep is the
    /// signature "dark pluck" of the SFX family; an opening one reads as energy
    /// building. Reference type so render closures can drive it statefully.
    private final class LowPass {
        private var y = 0.0
        private let sr: Double
        init(sampleRate: Double) { self.sr = sampleRate }
        func step(_ x: Double, cutoff: Double) -> Double {
            let a = 1 - exp(-2 * .pi * max(20, cutoff) / sr)
            y += a * (x - y)
            return y
        }
    }

    /// A short FM "blip" — a carrier phase-modulated by a sibling oscillator, with a
    /// quick downward pitch glide. The FM gives a clean metallic/digital timbre
    /// (on-theme for "decrypting") that's far more musical than a raw chirp.
    private func fmBlip(_ f: Double, _ t: Double,
                        glide: Double, index: Double, ratio: Double, decay: Double) -> Double {
        let fT = f * (1 + glide * decayEnv(t, 0.012))            // pluck: starts sharp, settles
        let mod = sine(f * ratio, t) * decayEnv(t, decay * 0.6)  // modulator fades faster
        let carrier = sin(2 * .pi * fT * t + index * mod)
        return carrier * decayEnv(t, decay)
    }

    private func buildBuffers() {
        // Dark-cyberpunk synth family (D24; prototyped as WAVs in the session's
        // `gb_sfx.py` before this rewrite). Design language: detuned dual-saw
        // stabs through a CLOSING one-pole low-pass (the "dark pluck"), sub-sine
        // weight an octave down, tanh soft-clip warmth, dark minor fundamentals
        // an octave below the old bell set. Noise is only ever a short attack
        // transient, never the body.

        // Decode hit: a dark "data pulse" rendered up a rising minor run
        // (A3…D5). The filter opens per step, so a clean chain audibly brightens
        // as the combo climbs (see `play(_:step:)`).
        let decodeScale: [Double] = [220, 261.63, 293.66, 329.63, 392, 440, 523.25, 587.33]
        decodeSteps = decodeScale.enumerated().map { step, f in
            let lp = LowPass(sampleRate: sampleRate)
            let baseCut = 700.0 + 350.0 * Double(step)
            return buffer(seconds: 0.16) { _, t in
                let x = self.detSaw(f, t) * self.decayEnv(t, 0.055) * 0.55
                      + self.sine(f / 2, t) * self.decayEnv(t, 0.07) * 0.35
                      + self.noise() * self.decayEnv(t, 0.004) * 0.25
                let cut = baseCut * (0.35 + 0.65 * self.decayEnv(t, 0.03))
                return Float(self.softClip(lp.step(x, cutoff: cut) * 1.6) * 0.6)
            }
        }
        buffers[.decode] = decodeSteps.first    // fallback for step-less callers
        // Worm decode: a dark upward "slither" — wobbling detuned saw, low-passed.
        buffers[.decodeWorm] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.18) { _, t in
                let wob = 1 + 0.06 * self.sine(28, t)                  // alive, squirming
                let f = (180.0 + 140 * min(1, t / 0.10)) * wob         // dark upward slither
                let x = self.detSaw(f, t) * self.decayEnv(t, 0.07) * 0.6
                      + self.noise() * self.decayEnv(t, 0.004) * 0.2
                let cut = 900 * (0.4 + 0.6 * self.decayEnv(t, 0.05))
                return Float(self.softClip(lp.step(x, cutoff: cut) * 1.6) * 0.55)
            }
        }()
        // Cache kill: a heavy, dark "haul" — sub drop + low saw stab + FM ping.
        buffers[.decodeBig] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.26) { _, t in
                let fsub = 55 + 45 * self.decayEnv(t, 0.05)            // 100 → 55 Hz drop
                let sub  = self.sine(fsub, t) * self.decayEnv(t, 0.16) * 0.5
                let stab = self.detSaw(110, t) * self.decayEnv(t, 0.09) * 0.45
                let ping = self.fmBlip(440, t, glide: 0.05, index: 2.5, ratio: 1.5, decay: 0.05) * 0.15
                let cut = 1200 * (0.35 + 0.65 * self.decayEnv(t, 0.05))
                return Float(self.softClip((sub + lp.step(stab, cutoff: cut) + ping) * 1.3) * 0.6)
            }
        }()
        // Armored shell breach (1st tap): a muted, low "crack" that SETS UP the
        // kill — deliberately darker/duller than `.decodeArmored` so the two taps rise.
        buffers[.breach] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.10) { _, t in
                let thunk = self.sine(185 * (1 + 0.3 * self.decayEnv(t, 0.010)), t) * self.decayEnv(t, 0.04) * 0.55
                let snap  = self.noise() * self.decayEnv(t, 0.012) * 0.35
                let cut = 2500 * self.decayEnv(t, 0.03) + 300
                return Float(self.softClip(lp.step(thunk + snap, cutoff: cut) * 1.4) * 0.5)
            }
        }()
        // Armored kill (2nd tap): the dark "unlock" — the filter sweeps OPEN then
        // shuts (a rising "zhwip"), clearly resolving above the muted breach.
        buffers[.decodeArmored] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.22) { _, t in
                let stab = self.detSaw(220, t) * self.decayEnv(t, 0.08) * 0.55
                let sub  = self.sine(110, t) * self.decayEnv(t, 0.12) * 0.30
                let tick = self.noise() * self.decayEnv(t, 0.003) * 0.2
                let cut = 500 + 1700 * min(1, t / 0.06) * self.decayEnv(t, 0.10)
                return Float(self.softClip(lp.step(stab + tick, cutoff: cut) * 1.6 + sub) * 0.6)
            }
        }()
        // Miss: "access denied" — a dark descending buzz, heavily low-passed.
        buffers[.miss] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.18) { _, t in
                let f = 98 * pow(2.0, -t * 2)
                let x = self.square(f, t) * self.decayEnv(t, 0.07) * 0.30
                      + self.noise() * self.decayEnv(t, 0.05) * 0.12
                return Float(self.softClip(lp.step(x, cutoff: 700) * 1.5) * 0.5)
            }
        }()
        // Firewall detonation: sub boom + detuned tritone saw crash (130/184 Hz =
        // alarm dissonance) + noise blast, all through a slamming-shut filter.
        buffers[.bomb] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.60) { _, t in
                let sub   = self.sine(48 + 50 * self.decayEnv(t, 0.12), t) * self.decayEnv(t, 0.32) * 0.5
                let crash = (self.detSaw(130, t) * 0.35 + self.detSaw(184, t) * 0.25) * self.decayEnv(t, 0.20)
                let blast = self.noise() * self.decayEnv(t, 0.14) * 0.35
                let cut = 300 + 2700 * self.decayEnv(t, 0.12)
                let x = sub + lp.step(crash + blast, cutoff: cut)
                return Float(self.softClip(x * 1.4) * 0.62 * min(1, t * 80))   // tiny attack
            }
        }()
        // Fever: a dark riser — minor arp (A3 C4 E4 A4) with an OPENING filter and
        // a swelling sub. Energy building, not a fanfare.
        buffers[.fever] = {
            let lp = LowPass(sampleRate: sampleRate)
            let steps: [Double] = [220, 261.63, 329.63, 440]
            return buffer(seconds: 0.55) { _, t in
                let idx = min(steps.count - 1, Int(t / 0.13))
                let local = t - Double(idx) * 0.13
                let stab = self.detSaw(steps[idx], t) * self.decayEnv(local, 0.09) * 0.5
                let sub  = self.sine(110, t) * 0.18 * min(1, t / 0.55)
                let cut = 600 + 1800 * min(1, t / 0.55)
                return Float(self.softClip(lp.step(stab, cutoff: cut) * 1.5 + sub) * 0.5)
            }
        }()
        // Game over: a power-down — an accelerating "tape-stop" pitch fall with the
        // filter dying alongside it (the connection physically winding down).
        buffers[.gameOver] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.95) { _, t in
                let f = 196 * pow(2.0, -2.2 * t * t)
                let x = self.detSaw(f, t) * 0.5 + self.sine(f / 2, t) * 0.3
                      + self.noise() * self.decayEnv(t, 0.3) * 0.05
                let cut = 1400 * pow(2.0, -2 * t)
                return Float(self.softClip(lp.step(x, cutoff: cut) * 1.4) * self.decayEnv(t, 0.50) * 0.55)
            }
        }()
        // Subtle UI blip: a quiet, dark tick.
        buffers[.uiTap] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.05) { _, t in
                let x = self.sine(660, t) * self.decayEnv(t, 0.012) * 0.6
                      + self.noise() * self.decayEnv(t, 0.002) * 0.2
                return Float(self.softClip(lp.step(x, cutoff: 1800) * 1.4) * 0.30)
            }
        }()
        // Low-RAM warning: two urgent low pulses — a dark "power dying" cue that
        // cuts under the music without celebrating anything (fires once per dip).
        buffers[.ramLow] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.22) { _, t in
                let lt = t < 0.11 ? t : t - 0.11          // pulse at 0 ms and 110 ms
                let x = self.detSaw(147, t) * self.decayEnv(lt, 0.035) * 0.6
                      + self.sine(73.5, t) * self.decayEnv(lt, 0.05) * 0.3
                let cut = 900 * self.decayEnv(lt, 0.04) + 200
                return Float(self.softClip(lp.step(x, cutoff: cut) * 1.5) * 0.45)
            }
        }()
        // Purchase confirm: "transaction accepted" — two dark stabs a fifth apart
        // (A3 → E4), weighty rather than bell-bright.
        buffers[.purchase] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.45) { _, t in
                var out = 0.0
                for (f, start) in [(220.0, 0.0), (330.0, 0.18)] where t >= start {
                    let lt = t - start
                    out += self.detSaw(f, t) * self.decayEnv(lt, 0.10) * 0.45
                         + self.sine(f / 2, t) * self.decayEnv(lt, 0.12) * 0.25
                }
                let cut = 1500 * (0.4 + 0.6 * self.decayEnv(t.truncatingRemainder(dividingBy: 0.18), 0.06))
                return Float(self.softClip(lp.step(out, cutoff: cut) * 1.4) * 0.5)
            }
        }()
        buildBreachBuffers()
    }

    /// The BREACH family: same dark plucks, tuned so drawing and detonating a line is
    /// one musical phrase, call and answer.
    private func buildBreachBuffers() {
        let scale: [Double] = [0, 3, 5, 7, 10, 12, 15, 17, 19, 22, 24, 27].map { 220 * pow(2, $0 / 12) }
        linkSteps = scale.enumerated().map { step, f in
            let lp = LowPass(sampleRate: sampleRate)
            let open = 1100.0 + 330 * Double(step)
            return buffer(seconds: 0.18) { _, t in
                let x = self.detSaw(f, t) * self.decayEnv(t, 0.05) * 0.45
                      + self.sine(f * 2, t) * self.decayEnv(t, 0.03) * 0.25
                let cut = open * (0.3 + 0.7 * self.decayEnv(t, 0.04))
                return Float(self.softClip(lp.step(x, cutoff: cut) * 1.6) * 0.42)
            }
        }
        // The same explosion in slow motion: an octave down, long and heavy.
        popSlowSteps = scale.enumerated().map { step, f in
            let lp = LowPass(sampleRate: sampleRate)
            let open = 1300.0 + 200 * Double(step)
            return buffer(seconds: 0.62) { _, t in
                let kick = self.sine(34 + 44 * self.decayEnv(t, 0.07), t) * self.decayEnv(t, 0.17) * 0.75
                let stab = self.detSaw(f * 0.75, t) * self.decayEnv(t, 0.20) * 0.5
                         + self.noise() * self.decayEnv(t, 0.03) * 0.3
                let cut = open * (0.22 + 0.78 * self.decayEnv(t, 0.12))
                return Float(self.softClip((lp.step(stab, cutoff: cut) + kick) * 1.4) * 0.55)
            }
        }
        // Time itself braking: a tone and a breath of air that both sink away.
        buffers[.slowDown] = {
            let lp = LowPass(sampleRate: sampleRate)
            var phase = 0.0
            return buffer(seconds: 0.70) { _, t in
                phase += (48 + 260 * self.decayEnv(t, 0.16)) / self.sampleRate
                let tone = sin(2 * .pi * phase) * 0.5
                let air = lp.step(self.noise(), cutoff: 180 + 2600 * self.decayEnv(t, 0.14)) * 0.55
                return Float(self.softClip(tone + air) * min(1, t * 60) * self.decayEnv(t, 0.24) * 0.5)
            }
        }()
        popSteps = scale.enumerated().map { step, f in
            let lp = LowPass(sampleRate: sampleRate)
            let open = 2200.0 + 350 * Double(step)
            return buffer(seconds: 0.30) { _, t in
                let kick = self.sine(46 + 60 * self.decayEnv(t, 0.03), t) * self.decayEnv(t, 0.07) * 0.6
                let stab = self.detSaw(f * 1.5, t) * self.decayEnv(t, 0.09) * 0.5
                         + self.noise() * self.decayEnv(t, 0.012) * 0.35
                let cut = open * (0.25 + 0.75 * self.decayEnv(t, 0.05))
                return Float(self.softClip((lp.step(stab, cutoff: cut) + kick) * 1.4) * 0.55)
            }
        }
        // Falling square: a daemon you ignored has turned.
        buffers[.corrupt] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.20) { _, t in
                let x = self.square(110 * pow(2, -t * 3), t) * self.decayEnv(t, 0.06) * 0.3
                return Float(self.softClip(lp.step(x, cutoff: 600) * 1.4) * 0.30)
            }
        }()
        buffers[.coreHit] = buffer(seconds: 0.14) { _, t in
            Float(self.softClip(self.sine(42 + 30 * self.decayEnv(t, 0.03), t) * self.decayEnv(t, 0.05)) * 0.55)
        }
        // The core gives way: a sub drop under a minor chord that stays hanging.
        buffers[.coreBreach] = {
            let lp = LowPass(sampleRate: sampleRate)
            let chord: [Double] = [220, 261.63, 329.63, 440]
            return buffer(seconds: 1.3) { _, t in
                let sub = self.sine(28 + 44 * self.decayEnv(t, 0.25), t) * self.decayEnv(t, 0.45) * 0.75
                let blast = self.noise() * self.decayEnv(t, 0.22) * 0.5
                let pad = chord.reduce(0.0) { $0 + self.detSaw($1, t) } * 0.13 * self.decayEnv(t, 0.55)
                let cut = 200 + 7000 * self.decayEnv(t, 0.20)
                return Float(self.softClip((sub + lp.step(blast, cutoff: cut) + pad) * 1.3) * 0.62)
            }
        }()
        buffers[.sweepWarn] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.26) { _, t in
                let local = t < 0.14 ? t : t - 0.14
                let x = self.square(660, t) * self.decayEnv(local, 0.03) * 0.35
                return Float(self.softClip(lp.step(x, cutoff: 1900)) * 0.34)
            }
        }()
        buffers[.sweepFire] = {
            let lp = LowPass(sampleRate: sampleRate)
            return buffer(seconds: 0.34) { _, t in
                let x = self.noise() * self.decayEnv(t, 0.09) * 0.5
                      + self.detSaw(240 * pow(2, -t * 6), t) * self.decayEnv(t, 0.10) * 0.35
                return Float(self.softClip(lp.step(x, cutoff: 300 + 6000 * self.decayEnv(t, 0.08)) * 1.4) * 0.5)
            }
        }()
        buffers[.clutch] = buffer(seconds: 0.45) { _, t in
            let ping = self.fmBlip(880, t, glide: 0.04, index: 2, ratio: 1.5, decay: 0.14) * 0.5
                     + (t > 0.05 ? self.fmBlip(1320, t - 0.05, glide: 0.04, index: 2, ratio: 1.5, decay: 0.16) * 0.4 : 0)
            return Float(self.softClip(ping) * 0.42)
        }
    }
}

// MARK: - Music (player-supplied MP3s)

/// Plays the player's own background music from MP3 files bundled in the app's
/// `Music/` folder. Drop any number of `.mp3` files in there and rebuild — no
/// code changes needed. On each launch the tracks are shuffled (so a random one
/// starts), and when a track finishes the next in the shuffled order plays;
/// after the last, the list reshuffles and continues.
///
/// Uses AVAudioPlayer (not the SFX AVAudioEngine) — simplest path for file
/// playback + a "finished" callback. NSObject for the delegate. Created and used
/// on the main thread; the finish callback also fires on the main run loop.
final class MusicPlayer: NSObject, AVAudioPlayerDelegate {
    private var queue: [URL] = []
    private var index = 0
    private var player: AVAudioPlayer?
    private var enabled = true
    private var volume: Float = 0.85

    /// Set the music level (0…1); applies live and to future tracks.
    func setVolume(_ v: Double) {
        volume = Float(max(0, min(1, v)))
        applyVolume()
    }

    /// Step back for slow motion: 0 is full level, 1 is a third of it.
    func duck(_ depth: Double) {
        ducking = Float(1 - 0.67 * max(0, min(1, depth)))
        applyVolume()
    }

    private var ducking: Float = 1
    private func applyVolume() { player?.volume = volume * ducking }

    /// Discover bundled tracks and shuffle them (random first track per launch).
    func loadTracks() {
        var urls = Bundle.main.urls(forResourcesWithExtension: "mp3", subdirectory: "Music") ?? []
        if urls.isEmpty {
            // Fallback: MP3s added loose to the bundle (not in the Music folder).
            urls = Bundle.main.urls(forResourcesWithExtension: "mp3", subdirectory: nil) ?? []
        }
        queue = urls.shuffled()
        index = 0
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        if on { play() } else { stop() }
    }

    /// Start playing if enabled and not already playing.
    func play() {
        guard enabled, player == nil else { return }
        playCurrent()
    }

    func stop() {
        player?.stop()
        player = nil
    }

    /// Resume after an interruption. Robust against a stale player: `isPlaying` can
    /// lie (read true after the audio was torn down by a session/engine churn), so we
    /// force `play()` — a no-op if genuinely playing, a resume if paused — and only if
    /// that fails do we recreate the player. This is what keeps the music from going
    /// permanently silent after an interruption.
    func resume() {
        guard enabled else { return }
        if let p = player, p.play() { return }   // (re)started or already playing
        player = nil                             // dead player → rebuild
        playCurrent()
    }

    private func playCurrent(attempts: Int = 0) {
        // `attempts` guards the retry walk: if every file is unreadable, stop
        // after one full pass instead of recursing forever (audit C6).
        guard !queue.isEmpty, attempts < queue.count else { return }
        if index >= queue.count { queue.shuffle(); index = 0 }   // wrap → reshuffle
        do {
            let p = try AVAudioPlayer(contentsOf: queue[index])
            p.delegate = self
            p.volume = volume * ducking
            p.prepareToPlay()
            p.play()
            player = p
        } catch {
            // Skip an unreadable file and try the next (wrapping at the top) —
            // failing on the *last* track no longer leaves permanent silence.
            index += 1
            playCurrent(attempts: attempts + 1)
        }
    }

    /// A track finished → advance to the next (reshuffles after the last).
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        self.player = nil
        guard enabled else { return }
        index += 1
        playCurrent()
    }
}

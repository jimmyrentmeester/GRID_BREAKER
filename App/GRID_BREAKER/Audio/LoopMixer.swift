import Foundation
import os

/// Sixteen-bit stereo samples of one loop, exactly a whole number of bars long.
final class LoopSamples: @unchecked Sendable {
    let frames: Int
    let data: UnsafeMutablePointer<Int16>      // interleaved left, right

    init(frames: Int) {
        self.frames = frames
        data = .allocate(capacity: frames * 2)
        data.initialize(repeating: 0, count: frames * 2)
    }

    deinit { data.deallocate() }
}

/// How hard the drums of a loop hit, 0...1 for every moment. The core on screen breathes with
/// this. The hits come from the same script that plays the drums, so they are exactly in time.
struct LoopPulse: Sendable {
    /// Frames per value: 400 in a bar, about 6 ms each.
    static let step = 245
    private var values: [Float]

    /// `hits` holds pairs: the frame of a drum, and its strength.
    init(frames: Int, hits: [[Double]]) {
        let count = frames / Self.step
        values = [Float](repeating: 0, count: count)
        for hit in hits where hit.count == 2 {
            let at = hit[0] / Double(Self.step), first = Int(at.rounded(.down)) - 2
            for i in 0..<min(count, 170) {
                // Up in two values, down over a third of a second. Past the end it goes on at the start.
                let since = Double(first + i) - at
                let height = since < 0 ? max(0, 1 + since / 2) : exp(-since * Double(Self.step) / LoopMixer.sampleRate / 0.13)
                let index = ((first + i) % count + count) % count
                values[index] = max(values[index], Float(hit[1] * height))
            }
        }
    }

    /// The bare tempo: four soft beats in a bar, for when there are no drums.
    static let tempo = LoopPulse(frames: LoopMixer.barFrames, hits: (0..<4).map { [Double($0 * LoopMixer.barFrames / 4), 0.35] })

    /// Every track's drums, from the `beats.json` that `scripts/sound` writes.
    static func read(_ json: Data) -> [MusicSector: LoopPulse] {
        let tracks = (try? JSONDecoder().decode([String: [[Double]]].self, from: json)) ?? [:]
        var pulses: [MusicSector: LoopPulse] = [:]
        for sector in MusicSector.allCases {
            guard let hits = tracks[sector.rawValue] else { continue }
            pulses[sector] = LoopPulse(frames: MusicLayer.beat.bars * LoopMixer.barFrames, hits: hits)
        }
        return pulses
    }

    func value(at position: Double) -> Float {
        guard !values.isEmpty, position.isFinite else { return 0 }
        let at = position / Double(Self.step), whole = at.rounded(.down)
        let i = (Int(whole) % values.count + values.count) % values.count, f = Float(at - whole)
        return values[i] * (1 - f) + values[(i + 1) % values.count] * f
    }
}

/// Notices that the engine stopped asking for samples, whatever the engine itself says. Ask it
/// at a steady pace. It waits longer after every attempt that did not help, up to sixteen looks.
struct SilenceWatch {
    private var last: Double?
    private var attempts = 0
    private var patience = 0

    mutating func mustRestart(heartbeat: Double) -> Bool {
        guard heartbeat == last else {
            self = SilenceWatch()
            last = heartbeat
            return false
        }
        guard patience == 0 else { patience -= 1; return false }
        patience = 1 << min(4, attempts)
        attempts += 1
        return true
    }
}

/// One track, loaded: a loop for every `MusicLayer`, in case order.
final class LoopDeck: Sendable {
    let sector: MusicSector
    let layers: [LoopSamples]

    init(sector: MusicSector, layers: [LoopSamples]) {
        precondition(layers.count == MusicLayer.allCases.count)
        self.sector = sector
        self.layers = layers
    }
}

/// Plays all layers of a track as one instrument: one position for everything, so nothing
/// can drift apart. Slowing down, muffling and changing track all happen in here, on the
/// audio thread. The main thread only hands over wishes. No AVFoundation, so a check can
/// render it without a device.
final class LoopMixer: @unchecked Sendable {
    static let sampleRate = 44_100.0
    /// 108 BPM: one bar is exactly this many frames.
    static let barFrames = 98_000
    private static let count = MusicLayer.allCases.count
    private static let block = 64
    /// A new track rises over this many frames (3 ms): too short to soften a kick, enough to not click.
    private static let rise: Float = 128

    /// The wishes. Only touched while holding the lock.
    private struct Wishes {
        var gains = SIMD8<Float>(repeating: 0)      // one per layer; no array, so no memory traffic
        var volume: Float = 0
        var slow: Float = 0
        var duck: (id: Int, depth: Float, release: Float) = (0, 1, 1)
        var next: LoopDeck?
        /// Tracks the audio thread is done with. Freed on the main thread.
        var retired: (replaced: LoopDeck?, finished: LoopDeck?)
        var playing: MusicSector?
        var clock = Clock()
    }

    /// Where the music was at one moment, so the picture can work out where it is now.
    struct Clock {
        var position = 0.0
        var time = -Double.infinity     // host time in seconds
        var rate = 1.0
        var beat: Float = 0, bass: Float = 0
    }
    private let lock = OSAllocatedUnfairLock(uncheckedState: Wishes())

    // Everything below belongs to the audio thread.
    private var wish = Wishes()
    private var deck: LoopDeck?
    private var fading: LoopDeck?
    private var leaving: LoopDeck?
    private var position = 0.0
    private var fadingPosition = 0.0
    private var fade: Float = 0
    private var risen: Float = 1
    private var rate = 1.0
    private let level: UnsafeMutablePointer<Float>
    private var volume: Float = 0
    private var duckLevel: Float = 1
    private var duckHold = 0
    private var duckID = 0
    private var muffle: Float = 0
    private var filter = (l1: Float(0), l2: Float(0), r1: Float(0), r2: Float(0))

    init() {
        level = .allocate(capacity: Self.count)
        level.initialize(repeating: 0, count: Self.count)
    }

    deinit { level.deallocate() }

    // MARK: From the main thread

    func set(score: MusicScore, volume: Double, slow: Double) {
        var gains = SIMD8<Float>(repeating: 0)
        for layer in MusicLayer.allCases { gains[layer.rawValue] = Float(score.gain(layer)) }
        let wanted = gains
        lock.withLockUnchecked { w in
            w.gains = wanted
            w.volume = Float(volume)
            w.slow = Float(max(0, min(1, slow)))
        }
    }

    /// Step back at once for a heavy sound, and return over `release` seconds.
    func duck(to depth: Double, release: Double) {
        lock.withLockUnchecked { $0.duck = ($0.duck.id + 1, Float(depth), Float(release)) }
    }

    /// Comes in on the next bar, from its own first beat.
    func queue(_ deck: LoopDeck) {
        lock.withLockUnchecked { $0.next = deck }
    }

    /// What is playing. Also frees the tracks that are no longer needed.
    func collect() -> MusicSector? {
        let (playing, old) = lock.withLockUnchecked { w in
            defer { w.retired = (nil, nil) }
            return (w.playing, w.retired)
        }
        return withExtendedLifetime(old) { playing }
    }

    /// The track that sounds, and its clock. Only as fresh as the last render.
    func clock() -> (MusicSector, Clock)? {
        lock.withLockUnchecked { w in w.playing.map { ($0, w.clock) } }
    }

    /// When samples were last asked for. Stands still when the engine does.
    var heartbeat: Double { lock.withLockUnchecked { $0.clock.time } }

    // MARK: Audio thread

    /// `time` is when the first of these frames reaches the output, in seconds of host time.
    func render(_ frames: Int, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, at time: Double = 0) {
        exchange(time)
        if wish.volume == 0 && volume < 0.0001 {        // sound is off: cost nothing
            volume = 0
            for i in 0..<frames { left[i] = 0; right[i] = 0 }
            return
        }
        var done = 0
        while done < frames {
            let n = min(Self.block, frames - done)
            renderBlock(n, left + done, right + done)
            done += n
        }
    }

    /// Take over the wishes if nobody is writing them; otherwise the last ones still hold.
    private func exchange(_ time: Double) {
        let mine = self
        _ = lock.withLockIfAvailableUnchecked { w in
            mine.wish.gains = w.gains
            mine.wish.volume = w.volume
            mine.wish.slow = w.slow
            mine.wish.duck = w.duck
            if let next = w.next {
                if let old = mine.wish.next { w.retired.replaced = old }
                mine.wish.next = next
                w.next = nil
            }
            if let old = mine.leaving {
                w.retired.finished = old
                mine.leaving = nil
            }
            w.playing = mine.deck?.sector
            let heard: Float = mine.volume > 0.0001 ? 1 : 0
            w.clock = Clock(position: mine.position, time: time, rate: mine.rate,
                            beat: mine.level[MusicLayer.beat.rawValue] * heard, bass: mine.level[MusicLayer.bass.rawValue] * heard)
        }
    }

    private func renderBlock(_ n: Int, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        for i in 0..<n { left[i] = 0; right[i] = 0 }
        let dt = Double(n) / Self.sampleRate

        let slow = Double(wish.slow)
        let wanted = 1 - 0.42 * slow
        rate += (wanted - rate) * (1 - exp(-dt * (wanted < rate ? 18 : 7)))
        if abs(wanted - rate) < 0.0005 {
            rate = wanted
            if wanted == 1 { position = position.rounded(.down) }      // whole samples again
        }

        // The next track starts on a bar line; the old one is gone in a few hundredths.
        if wish.next != nil && fading == nil && leaving == nil {
            let bar = Double(Self.barFrames)
            let start = position.truncatingRemainder(dividingBy: bar)
            if deck == nil || start + rate * Double(n) >= bar || (position < 1 && volume < 0.001) {
                fading = deck
                fadingPosition = position
                fade = 1
                deck = wish.next
                wish.next = nil
                position = 0
                risen = 0
            }
        }
        guard let deck else { return }

        let up = min(1, risen + Float(n) / Self.rise)
        for layer in 0..<Self.count {
            let from = level[layer], to = wish.gains[layer]
            var end = from + (to - from) * Float(1 - exp(-dt * (to > from ? 8 : 2.6)))
            if abs(to - end) < 0.0005 { end = to }
            level[layer] = end
            if from == 0 && end == 0 { continue }
            Self.add(deck.layers[layer], at: position, rate: rate, n, from * risen, end * up, left, right)
            if let fading {
                let gone = max(0, fade - Float(dt / 0.06))
                Self.add(fading.layers[layer], at: fadingPosition, rate: rate, n, from * fade, end * gone, left, right)
            }
        }
        risen = up
        position += rate * Double(n)
        if fading != nil {
            fadingPosition += rate * Double(n)
            fade -= Float(dt / 0.06)
            if fade <= 0 {
                leaving = fading
                fading = nil
            }
        }
        // All loops divide sixteen bars, so the position can wrap there.
        let whole = Double(16 * Self.barFrames)
        if position >= whole { position -= whole }

        finish(n, dt, slow, left, right)
    }

    private static func add(_ loop: LoopSamples, at start: Double, rate: Double, _ n: Int, _ from: Float, _ to: Float,
                            _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        let data = loop.data, frames = loop.frames
        let scale: Float = 1 / 32_768
        var gain = from * scale
        let step = (to - from) * scale / Float(n)
        let whole = Int(start)
        var index = whole % frames
        if rate == 1 && Double(whole) == start {
            for i in 0..<n {
                left[i] += Float(data[index &* 2]) * gain
                right[i] += Float(data[index &* 2 &+ 1]) * gain
                gain += step
                index &+= 1
                if index == frames { index = 0 }
            }
            return
        }
        var part = start - Double(whole)
        for i in 0..<n {
            let next = index + 1 == frames ? 0 : index + 1
            let f = Float(part)
            left[i] += (Float(data[index &* 2]) * (1 - f) + Float(data[next &* 2]) * f) * gain
            right[i] += (Float(data[index &* 2 &+ 1]) * (1 - f) + Float(data[next &* 2 &+ 1]) * f) * gain
            gain += step
            part += rate
            if part >= 1 {
                part -= 1
                index = next
            }
        }
    }

    /// Volume, ducking, and the low-pass that puts slow motion under water.
    private func finish(_ n: Int, _ dt: Double, _ slow: Double,
                        _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        if wish.duck.id != duckID {
            duckID = wish.duck.id
            duckHold = Int(0.25 * Self.sampleRate)
        }
        let from = volume * duckLevel
        if duckHold > 0 {
            duckHold -= n
            duckLevel += (wish.duck.depth - duckLevel) * Float(1 - exp(-dt / 0.015))
        } else {
            duckLevel += (1 - duckLevel) * Float(1 - exp(-dt / Double(max(0.05, wish.duck.release))))
        }
        volume += (wish.volume - volume) * Float(1 - exp(-dt / 0.05))
        let step = (volume * duckLevel - from) / Float(n)

        muffle += (Float(slow) - muffle) * Float(1 - exp(-dt / 0.05))
        if muffle < 0.002 && slow == 0 { muffle = 0 }
        let cutoff = 18_000 * pow(0.039, Double(muffle))
        let g = Float(tan(.pi * cutoff / Self.sampleRate)), k: Float = 1.25
        let h = 1 / (1 + g * (g + k))
        // Blend the filter in, so passing through zero does not click.
        let wet = min(1, muffle * 12)
        var gain = from
        for i in 0..<n {
            gain += step
            let l = left[i] * gain, r = right[i] * gain
            let lv3 = l - filter.l2, lv1 = h * (filter.l1 + g * lv3), lv2 = filter.l2 + g * lv1
            filter.l1 = 2 * lv1 - filter.l1; filter.l2 = 2 * lv2 - filter.l2
            let rv3 = r - filter.r2, rv1 = h * (filter.r1 + g * rv3), rv2 = filter.r2 + g * rv1
            filter.r1 = 2 * rv1 - filter.r1; filter.r2 = 2 * rv2 - filter.r2
            left[i] = l + (lv2 - l) * wet
            right[i] = r + (rv2 - r) * wet
        }
    }
}

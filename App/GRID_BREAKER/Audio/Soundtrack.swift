import AVFoundation

/// The adaptive music: loads the tracks, and passes the score on to the `LoopMixer`.
/// Tracks are decoded in the background, one at a time; at most two are in memory for
/// longer than a bar.
@MainActor
final class Soundtrack {
    var score = MusicScore.menu { didSet { if score != oldValue { push() } } }
    var slow = 0.0 { didSet { if slow != oldValue { push() } } }
    var volume = 0.85 { didSet { push() } }
    var enabled = true { didSet { push() } }
    /// Another app is playing something the player chose: stay silent.
    var yields = false { didSet { if yields != oldValue { push() } } }
    /// Music files that could not be read, for Settings to report.
    private(set) var unreadable: Set<String> = []

    let node: AVAudioSourceNode
    private let mixer = LoopMixer()
    private var loading: MusicSector?
    /// Handed to the mixer, but not heard yet. While the music is silent or the engine is
    /// stopped that can take forever, and decoding the same track again would not help.
    private var queued: MusicSector?
    private var timer: Timer?
    /// Per track: where the drums hit.
    private let pulses: [MusicSector: LoopPulse]
    /// Seconds between the engine and the ear. Next to nothing on the speaker, a lot over Bluetooth.
    var latency = 0.0

    /// The files repeat themselves this many frames past both ends. See `scripts/sound/pack.py`.
    private nonisolated static let margin = 8_192

    init() {
        node = Self.source(mixer)
        let beats = Bundle.main.url(forResource: "beats", withExtension: "json", subdirectory: "Music")
        pulses = beats.flatMap { try? Data(contentsOf: $0) }.map(LoopPulse.read) ?? [:]
        assert(pulses.count == MusicSector.allCases.count, "beats.json is missing or damaged")
    }

    /// Outside the main actor, because the block runs on the audio thread.
    private nonisolated static func source(_ mixer: LoopMixer) -> AVAudioSourceNode {
        let format = AVAudioFormat(standardFormatWithSampleRate: LoopMixer.sampleRate, channels: 2)!
        return AVAudioSourceNode(format: format) { _, stamp, frames, output in
            let channels = UnsafeMutableAudioBufferListPointer(output)
            guard channels.count == 2, let left = channels[0].mData, let right = channels[1].mData else { return noErr }
            let known = stamp.pointee.mFlags.contains(.hostTimeValid)
            let host = known ? stamp.pointee.mHostTime : mach_absolute_time()
            mixer.render(Int(frames), left.assumingMemoryBound(to: Float.self), right.assumingMemoryBound(to: Float.self),
                         at: AVAudioTime.seconds(forHostTime: host))
            return noErr
        }
    }

    func start() {
        guard timer == nil else { return }
        push()
        look()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func duck(to depth: Double, release: Double) { mixer.duck(to: depth, release: release) }

    /// Changes for as long as the engine asks for samples, also while the music is silent.
    var heartbeat: Double { mixer.heartbeat }

    /// How hard the music hits at this moment, 0...1: the drums, or the bare tempo while only the
    /// bass plays. Zero when nothing sounds. `time` is host time in seconds.
    func beat(at time: Double) -> Double {
        guard let (sector, clock) = mixer.clock() else { return 0 }
        let since = time - latency - clock.time
        guard abs(since) < 1 else { return 0 }            // the engine stands still
        let position = clock.position + since * clock.rate * LoopMixer.sampleRate
        let drums = (pulses[sector]?.value(at: position) ?? 0) * clock.beat
        return Double(min(1, max(drums, LoopPulse.tempo.value(at: position) * clock.bass)))
    }

    private func push() {
        mixer.set(score: score, volume: enabled && !yields ? volume * 0.72 : 0, slow: slow)
    }

    /// Is the right track playing? If not, fetch it; the mixer brings it in on the bar.
    private func look() {
        let playing = mixer.collect()
        guard enabled, !yields, loading == nil, playing != score.sector, queued != score.sector else { return }
        let sector = score.sector
        loading = sector
        Task.detached(priority: .userInitiated) { [mixer] in
            let (deck, missing) = Self.load(sector)
            if let deck { mixer.queue(deck) }
            await MainActor.run {
                if deck != nil { self.queued = sector }
                self.unreadable.formUnion(missing)
            }
            // Leave room for the bar line to pass before looking again. A file that cannot
            // be read is not worth trying ten times a second either.
            try? await Task.sleep(for: .seconds(deck == nil ? 30 : 4.2))
            await MainActor.run { self.loading = nil }
        }
    }

    /// A loop that cannot be read stays silent; the rest of the track plays on.
    private nonisolated static func load(_ sector: MusicSector) -> (deck: LoopDeck?, missing: [String]) {
        var layers: [LoopSamples] = [], missing: [String] = []
        for layer in MusicLayer.allCases {
            let name = layer == .danger ? "common_danger" : "\(sector.rawValue)_\(layer)"
            let frames = layer.bars * LoopMixer.barFrames
            if let url = Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "Music"),
               let loop = read(url, frames: frames) {
                layers.append(loop)
            } else {
                assertionFailure("Missing or unreadable loop: \(name)")
                missing.append(name)
                layers.append(LoopSamples(frames: frames))
            }
        }
        return (missing.count == layers.count ? nil : LoopDeck(sector: sector, layers: layers), missing)
    }

    private nonisolated static func read(_ url: URL, frames: Int) -> LoopSamples? {
        let chunk: AVAudioFrameCount = 32_768
        guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true),
              file.processingFormat.channelCount == 2, file.processingFormat.sampleRate == LoopMixer.sampleRate,
              file.length >= margin + frames,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else { return nil }
        let loop = LoopSamples(frames: frames)
        // Read from the top and drop the margin: a jump into an MP3 is not sample-exact.
        var done = -margin
        while done < frames {
            guard (try? file.read(into: buffer, frameCount: min(chunk, AVAudioFrameCount(frames - done)))) != nil,
                  buffer.frameLength > 0, let samples = buffer.int16ChannelData?[0] else { return nil }
            let n = Int(buffer.frameLength), skip = max(0, min(n, -done))
            if n > skip { (loop.data + (done + skip) * 2).update(from: samples + skip * 2, count: (n - skip) * 2) }
            done += n
        }
        return loop
    }
}

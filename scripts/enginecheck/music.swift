// The soundtrack: does the score follow the game, and does the mixer keep every promise
// it makes (no seams, no jumps, track changes on the bar)? Runs without an audio device.
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok   \(what)" : "  FAIL \(what)")
    if !ok { failures += 1 }
}

// MARK: Score

var run = BreachEngine(seed: 1).snapshot
run.phase = .play; run.layer = 1; run.isBoss = false; run.chain = []; run.heat = 0; run.fever = 0; run.ram = run.ramMax
let calm = MusicScore.breach(run)
check(calm.sector == .skyline && calm.gain(.beat) == 1 && calm.gain(.hype) == 0, "layer 1 has a beat and no lead")
run.chain = Array(0..<8)
check(MusicScore.breach(run).gain(.arp) > calm.gain(.arp), "a long line adds the arpeggio")
run.fever = 3
check(MusicLayer.allCases.filter { $0 != .danger && $0 != .atmos }.allSatisfy { MusicScore.breach(run).gain($0) == 1 }, "fever opens every layer")
run.fever = 0; run.ram = run.ramMax * 0.1
check(MusicScore.breach(run).gain(.danger) == 1, "an empty buffer sounds the alarm")
run.phase = .draft
check(MusicScore.breach(run).gain(.beat) == 0 && MusicScore.breach(run).gain(.danger) == 0, "the draft drops the drums")
run.phase = .play; run.layer = 4; run.isBoss = true
check(MusicScore.breach(run).sector == .warden, "the Warden has his own track")
run.isBoss = false; run.ram = run.ramMax
let floors = [1, 2, 3, 5, 6, 7, 9, 10, 11].map { layer -> Double in run.layer = layer; run.chain = []; return MusicScore.breach(run).energy }
check((0..<3).allSatisfy { c in floors[c * 3] < floors[c * 3 + 1] && floors[c * 3 + 1] < floors[c * 3 + 2] }, "every layer of a track is fuller than the last")
for core in Campaign.cores { check(!core.isBoss || MusicScore.taps(GridEngine(config: .campaign(for: core), deck: .starter, gridSize: .threeByThree, seed: 1, targetScore: core.targetScore, difficultyBias: core.difficultyBias).snapshot, core: core).sector == .warden, "core \(core.id) picks its track") }

// MARK: Playlist

/// The tracks of a run, layer by layer, and of the draft before each layer.
func breachTracks(_ playlist: MusicPlaylist, layers: Int) -> (played: [MusicSector], drafted: [MusicSector]) {
    var state = BreachEngine(seed: 1).snapshot
    func at(_ layer: Int, _ phase: BreachPhase) -> MusicSector {
        state.layer = layer; state.isBoss = layer % 4 == 0; state.phase = phase
        return MusicScore.breach(state, playlist).sector
    }
    return ((1...layers).map { at($0, .play) }, (1..<layers).map { at($0, .draft) })
}
func neverTwice(_ list: [MusicSector]) -> Bool { zip(list, list.dropFirst()).allSatisfy { $0 != $1 } }

let first = breachTracks(MusicPlaylist(), layers: 8)
check(first.played == [.skyline, .undertow, .kernel, .warden, .skyline, .undertow, .kernel, .warden], "every layer brings the next track")
check(first.drafted == Array(first.played.dropFirst()), "the draft already plays the next layer's track")
check(breachTracks(MusicPlaylist(turn: 1), layers: 4).played == [.undertow, .kernel, .skyline, .warden], "the next run starts with the next track")
check(breachTracks(MusicPlaylist(off: ["warden"]), layers: 5).played == [.skyline, .undertow, .kernel, .skyline, .undertow], "without the Warden's track a boss takes the next one")
check(breachTracks(MusicPlaylist(off: ["skyline", "undertow", "kernel"]), layers: 5).played.allSatisfy { $0 == .warden }, "one track left on plays everywhere")
check(MusicPlaylist(off: MusicSector.allCases.map(\.rawValue)).tracks.count == 4, "everything off counts as everything on")
check((0..<8).map { MusicPlaylist().track($0) } == MusicSector.allCases + MusicSector.allCases, "without bosses all four take turns")
var orders = Set<[MusicSector]>(), fair = true, varied = true
for seed in UInt64(0)..<200 {
    let shuffled = MusicPlaylist(shuffled: true, seed: seed), list = (0..<40).map { shuffled.track($0) }
    orders.insert(Array(list.prefix(4)))
    fair = fair && stride(from: 0, to: 40, by: 4).allSatisfy { Set(list[$0..<$0 + 4]).count == 4 }
    varied = varied && neverTwice(list) && neverTwice(breachTracks(shuffled, layers: 40).played)
        && neverTwice((0..<10).map { MusicPlaylist(off: ["kernel", "warden"], shuffled: true, seed: seed).track($0) })
}
check(fair && varied && orders.count > 12, "shuffle plays every track once per round, never one twice in a row")

// MARK: Mixer

/// A track whose every layer is the same sine, a whole number of periods per bar.
func tone(_ sector: MusicSector, _ hz: Double, phase: Double = 0) -> LoopDeck {
    LoopDeck(sector: sector, layers: MusicLayer.allCases.map { layer in
        let loop = LoopSamples(frames: layer.bars * LoopMixer.barFrames)
        for i in 0..<loop.frames {
            let v = Int16(6000 * sin(2 * .pi * hz * Double(i) / LoopMixer.sampleRate + phase))
            loop.data[i * 2] = v; loop.data[i * 2 + 1] = v
        }
        return loop
    })
}
let mixer = LoopMixer()
let left = UnsafeMutablePointer<Float>.allocate(capacity: 512), right = UnsafeMutablePointer<Float>.allocate(capacity: 512)
var out: [Float] = []
func play(_ seconds: Double) {
    for _ in 0..<Int(seconds * LoopMixer.sampleRate / 512) {
        mixer.render(512, left, right)
        out += UnsafeBufferPointer(start: left, count: 512)
    }
}
func roughest(_ from: Int, _ to: Int) -> Float { (from + 1..<to).reduce(0) { max($0, abs(out[$1] - out[$1 - 1])) } }
let unit = LoopMixer.sampleRate / Double(LoopMixer.barFrames)          // one period per bar, in Hz
var score = MusicScore(sector: .skyline, scene: .run, energy: 1)
mixer.set(score: score, volume: 0.5, slow: 0)
mixer.queue(tone(.skyline, unit * 420))
play(3)
check(mixer.collect() == .skyline, "the first track starts at once")
let steady = roughest(88_200, out.count)
let t0 = Date()
play(34)
check(roughest(88_200, out.count) < steady * 1.05, "sixteen bars go round without a click")
print(String(format: "       37 s of music in %.2f s", Date().timeIntervalSince(t0)))

let before = out.count
mixer.queue(tone(.warden, unit * 420))
play(2.6)
check(mixer.collect() == .warden, "the next track is in within a bar")
// While they swap, both tones sound at once. In phase that is twice as steep; a click would be far steeper.
check(roughest(before, out.count) < steady * 2.1, "tracks change without a click")
// The hardest case: a track that starts at the top of its wave. Without a rise this is 38 times as steep.
var mark = out.count
mixer.queue(tone(.kernel, unit * 420, phase: .pi / 2))
play(2.6)
check(mixer.collect() == .kernel && roughest(mark, out.count) < steady * 2.5, "a track that does not start at zero comes in without a click")
print(String(format: "       steepest step %.2f times the steady tone", roughest(mark, out.count) / steady))
mark = out.count
mixer.set(score: score, volume: 0.5, slow: 1); play(1)
mixer.set(score: score, volume: 0.5, slow: 0); play(1.5)
check(roughest(mark, out.count) < steady * 1.6, "slow motion in and out without a click")
mark = out.count
mixer.duck(to: 0.2, release: 0.3); play(1.5)
check(roughest(mark, out.count) < steady * 1.6 && out[(mark + 8000)..<(mark + 9000)].map(abs).max()! < 0.4 * out.suffix(4000).map(abs).max()!, "a heavy hit pushes the music down and lets it back")
mixer.set(score: score, volume: 0, slow: 0); play(2)
check(out.suffix(512).allSatisfy { $0 == 0 }, "sound off is silence")

// MARK: The beat on screen

let two = LoopPulse(frames: 98_000, hits: [[0, 1], [24_500, 0.5]])
check(two.value(at: 0) > 0.98 && abs(two.value(at: 24_500) - 0.5) < 0.02, "the core is largest on the hit itself")
check(two.value(at: 23_500) < 0.05 && two.value(at: 97_900) > 0.5, "it rises just before, also over the end of the loop")
var same = true
for i in 0..<98 {
    let at = Double(i * 1000)
    same = same && abs(two.value(at: at) - two.value(at: at + 294_000)) < 0.001 && abs(two.value(at: at) - two.value(at: at - 98_000)) < 0.001
}
check(same, "the pulse goes round with the loop")
let pulses = LoopPulse.read((try? Data(contentsOf: URL(fileURLWithPath: "App/GRID_BREAKER/Music/beats.json"))) ?? Data())
check(pulses.count == MusicSector.allCases.count, "every track has its drums in beats.json")
for (sector, pulse) in pulses {
    let bars = (0..<8).map { pulse.value(at: Double($0 * LoopMixer.barFrames)) }
    check(bars.allSatisfy { $0 > 0.98 }, "\(sector) hits on the first beat of every bar")
}
check(LoopPulse.read(Data("nonsense".utf8)).isEmpty, "a damaged beats.json is no crash")

let timed = LoopMixer()
timed.set(score: score, volume: 0.5, slow: 0)
timed.queue(tone(.skyline, unit * 420))
for i in 0..<400 { timed.render(512, left, right, at: 100 + Double(i * 512) / 44_100) }
if let (sector, clock) = timed.clock() {
    check(sector == .skyline && abs((clock.time - 100) * 44_100 - clock.position) < 600 && clock.beat > 0.9, "the clock tells where the music is")
} else { check(false, "the clock tells where the music is") }
timed.set(score: score, volume: 0, slow: 0)
for i in 400..<500 { timed.render(512, left, right, at: 100 + Double(i * 512) / 44_100) }
check(timed.clock()?.1.beat == 0, "no music, no pulse")

// MARK: Sound that stops without a word

var watch = SilenceWatch()
var asked = false
for i in 500..<540 {                                // the music is off, the engine runs
    timed.render(512, left, right, at: 100 + Double(i * 512) / 44_100)
    asked = asked || watch.mustRestart(heartbeat: timed.heartbeat)
}
check(!asked, "silent music is not a dead engine")
var tries: [Int] = []
for look in 1...60 where watch.mustRestart(heartbeat: timed.heartbeat) { tries.append(look) }
check(tries == [1, 3, 6, 11, 20, 37, 54], "a dead engine is started at once, then less and less often")
timed.render(512, left, right, at: 200)
check(!watch.mustRestart(heartbeat: timed.heartbeat) && watch.mustRestart(heartbeat: timed.heartbeat), "after a recovery it is quick again")
let fresh = LoopMixer()
var early = SilenceWatch()
check(!early.mustRestart(heartbeat: fresh.heartbeat) && early.mustRestart(heartbeat: fresh.heartbeat), "an engine that never started counts as dead")

print(failures == 0 ? "music: all good" : "music: \(failures) failed")
exit(failures == 0 ? 0 : 1)

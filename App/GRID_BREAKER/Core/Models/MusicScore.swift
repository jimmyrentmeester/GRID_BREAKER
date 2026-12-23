import Foundation

/// The four tracks. Same tempo and key, so the music may move between them at any bar.
enum MusicSector: String, CaseIterable, Sendable {
    case skyline, undertow, kernel, warden

    var title: String { rawValue.capitalized }
}

/// The tracks take turns. Which one plays is a pure function of the turn, so the music of a
/// whole run is fixed by its first turn (and the seed, when shuffled).
struct MusicPlaylist: Sendable, Equatable {
    /// The tracks the player left on. Never empty: for silence there is the volume slider.
    let tracks: [MusicSector]
    var shuffled: Bool
    var seed: UInt64
    /// Goes up with every run, so the next run starts with the next track.
    var turn = 0

    init(off: [String] = [], shuffled: Bool = false, seed: UInt64 = 0, turn: Int = 0) {
        let on = MusicSector.allCases.filter { !off.contains($0.rawValue) }
        tracks = on.isEmpty ? MusicSector.allCases : on
        self.shuffled = shuffled
        self.seed = seed
        self.turn = turn
    }

    /// The track `step` places into a run. In a mode with bosses the Warden is kept for them.
    func track(_ step: Int = 0, bosses: Bool = false) -> MusicSector {
        let others = bosses ? tracks.filter { $0 != .warden } : tracks
        let list = others.isEmpty ? tracks : others
        let place = turn + step
        guard shuffled, list.count > 2 else { return list[(place + (shuffled ? Int(seed % 2) : 0)) % list.count] }
        let round = order(of: list, round: place / list.count)
        return round[place % list.count]
    }

    /// The boss brings the Warden's track, unless that is switched off.
    func boss(_ step: Int = 0) -> MusicSector { tracks.contains(.warden) ? .warden : track(step, bosses: true) }

    /// Every track once per round, and never the same one twice in a row.
    private func order(of list: [MusicSector], round: Int) -> [MusicSector] {
        func deal(_ round: Int) -> [MusicSector] {
            var rng = SeededRNG(seed: seed &+ UInt64(round) &* 0x9E37_79B9)
            return list.shuffled(using: &rng)
        }
        var now = deal(round)
        if round > 0, now.first == deal(round - 1).last { now.swapAt(0, 1) }
        return now
    }
}

/// One track is six loops that start on the same sample. `danger` is shared by all of them.
/// The case order is the order in which the mixer stores them.
enum MusicLayer: Int, CaseIterable, Sendable {
    case atmos, bass, beat, tops, arp, hype, danger

    /// Length of the loop, in bars.
    var bars: Int {
        switch self {
        case .beat, .tops: return 8
        case .danger:      return 4
        default:           return 16
        }
    }
}

/// What the soundtrack should express right now. A pure function of the game state, so
/// the music can never claim something the engine did not say.
struct MusicScore: Sendable, Equatable {
    enum Scene: Sendable { case menu, pause, run }

    var sector = MusicSector.skyline
    var scene = Scene.menu
    /// 0…1: how much is going on. Every layer has its own threshold.
    var energy = 0.0
    /// 0…1: how close the RAM is to empty.
    var danger = 0.0

    static let menu = MusicScore()

    func gain(_ layer: MusicLayer) -> Double {
        switch scene {
        case .menu:
            switch layer {                  // the groove is there from the first screen
            case .atmos: return 1
            case .bass:  return 0.7
            case .beat:  return 0.6
            case .tops:  return 0.5
            case .arp:   return 0.6
            default:     return 0
            }
        case .pause:         // the drums drop out, the pulse stays
            switch layer {
            case .atmos: return 1
            case .bass:  return 0.7
            case .tops:  return 0.5
            case .arp:   return 0.6
            default:     return 0
            }
        case .run:
            switch layer {
            case .atmos:  return 1 - 0.35 * Self.ramp(energy, 0.60, 1)
            case .bass:   return Self.ramp(energy, 0.10, 0.24)
            case .beat:   return Self.ramp(energy, 0.20, 0.34) * (1 - 0.25 * danger)
            case .tops:   return Self.ramp(energy, 0.28, 0.40)
            case .arp:    return Self.ramp(energy, 0.50, 0.68) * (1 - 0.4 * danger)
            case .hype:   return Self.ramp(energy, 0.82, 0.94) * (1 - 0.5 * danger)
            case .danger: return danger
            }
        }
    }

    private static let bossEvery = BreachConfig().bossEvery

    /// BREACH: every layer the next track, the Warden always his own. Depth sets the floor, a
    /// long line and a hot meter lift it, Fever opens everything. The draft already belongs
    /// to the layer after it, so the new track is in before the drums return. PROTOCOL does the same.
    static func breach(_ run: BreachSnapshot, _ playlist: MusicPlaylist = MusicPlaylist()) -> MusicScore {
        let cycle = (run.layer - 1) / 4, step = (run.layer - 1) % 4
        if let job = run.job, run.contract == nil { return takedown(run, job, playlist) }
        let every = bossEvery
        let layer = run.phase == .draft ? run.layer + 1 : run.layer
        let boss = run.phase == .draft ? layer % every == 0 : run.isBoss
        // Layers with the Warden's own track do not use up a turn.
        let turns = playlist.tracks.contains(.warden) ? layer - 1 - (layer - 1) / every : layer - 1
        let sector = boss ? playlist.boss(turns) : playlist.track(turns, bosses: true)
        switch run.phase {
        case .over, .draft: return MusicScore(sector: sector, scene: .pause)
        default:     break
        }
        let floor = (run.isBoss ? 0.66 : 0.36 + 0.12 * Double(step)) + min(0.14, Double(cycle) * 0.06)
        let hot = run.fever > 0
        return MusicScore(
            sector: sector, scene: .run,
            energy: hot ? 1 : min(1, floor + 0.22 * min(1, Double(run.chain.count) / 8) + 0.14 * run.heat),
            danger: hot || run.phase != .play ? 0 : danger(run.ramFraction))
    }

    /// A campaign job keeps one track. The closer you get, the more of it plays.
    private static func takedown(_ run: BreachSnapshot, _ job: TakedownJob, _ playlist: MusicPlaylist) -> MusicScore {
        let sector = job.isBoss ? playlist.boss() : playlist.track(bosses: true)
        guard run.phase == .play || run.phase == .breach else { return MusicScore(sector: sector, scene: .pause) }
        let hot = run.fever > 0
        let floor = (job.isBoss ? 0.60 : 0.40) + 0.20 * (1 - run.coreFraction)
        return MusicScore(
            sector: sector, scene: .run,
            energy: hot ? 1 : min(1, floor + 0.20 * min(1, Double(run.chain.count) / 8) + 0.10 * run.heat),
            danger: hot || run.phase != .play ? 0 : danger(run.ramFraction))
    }

    /// The tap modes. A campaign core keeps one track, in a longer run they change every minute.
    static func taps(_ run: SessionSnapshot, core: DataCore?, _ playlist: MusicPlaylist = MusicPlaylist()) -> MusicScore {
        let progress = run.targetScore != nil ? run.targetProgress : min(1, run.elapsed / 120)
        let sector: MusicSector
        if let core {
            sector = core.isBoss ? playlist.boss() : playlist.track(bosses: true)
        } else {
            sector = playlist.track(Int(run.elapsed / 60))
        }
        guard !run.isGameOver else { return MusicScore(sector: sector, scene: .pause) }
        return MusicScore(
            sector: sector, scene: .run,
            energy: run.feverActive ? 1 : min(1, 0.40 + 0.22 * progress + 0.30 * run.comboProgress),
            danger: run.feverActive ? 0 : danger(run.ramFraction))
    }

    func paused() -> MusicScore {
        var score = self
        if scene == .run { score.scene = .pause; score.danger = 0 }
        return score
    }

    private static func danger(_ ram: Double) -> Double { 1 - ramp(ram, 0.16, 0.30) }

    private static func ramp(_ x: Double, _ from: Double, _ to: Double) -> Double {
        max(0, min(1, (x - from) / (to - from)))
    }
}

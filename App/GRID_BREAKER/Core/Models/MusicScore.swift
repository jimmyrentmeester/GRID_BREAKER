import Foundation

/// The four tracks. Same tempo and key, so the music may move between them at any bar.
enum MusicSector: String, CaseIterable, Sendable {
    case skyline, undertow, kernel, warden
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

    /// BREACH: every four layers a new track, the Warden always his own. Depth sets the
    /// floor, a long line and a hot meter lift it, Fever opens everything.
    static func breach(_ run: BreachSnapshot) -> MusicScore {
        let cycle = (run.layer - 1) / 4, step = (run.layer - 1) % 4
        let tracks: [MusicSector] = [.skyline, .undertow, .kernel]
        let sector = run.isBoss ? .warden : cycle < 3 ? tracks[cycle] : tracks[1 + cycle % 2]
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

    /// The tap modes. Campaign picks the track by chapter, the others by how far you are.
    static func taps(_ run: SessionSnapshot, core: DataCore?, objectives: Bool) -> MusicScore {
        let progress = run.targetScore != nil ? run.targetProgress : min(1, run.elapsed / 120)
        let sector: MusicSector
        if let core {
            sector = core.isBoss ? .warden : core.chapter == 1 ? .skyline : core.chapter == 2 ? .undertow : .kernel
        } else if objectives {
            sector = .undertow
        } else {
            sector = run.elapsed < 60 ? .skyline : run.elapsed < 120 ? .undertow : .kernel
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

package nl.gridbreaker.core

import kotlin.math.*

/// The four tracks. Same tempo and key, so the music may move between them at any bar.
enum class MusicSector {
    skyline, undertow, kernel, warden;

    val title: String get() = name.replaceFirstChar { it.uppercase() }
}

/// The tracks take turns. Which one plays is a pure function of the turn, so the music of a
/// whole run is fixed by its first turn (and the seed, when shuffled).
class MusicPlaylist {
    /// The tracks the player left on. Never empty: for silence there is the volume slider.
    val tracks: List<MusicSector>
    var shuffled: Boolean
    var seed: ULong
    /// Goes up with every run, so the next run starts with the next track.
    var turn: Int = 0

    constructor(off: List<String> = listOf(), shuffled: Boolean = false, seed: ULong = 0uL, turn: Int = 0) {
        val on = MusicSector.entries.filter { !off.contains(it.name) }
        tracks = if (on.isEmpty()) MusicSector.entries else on
        this.shuffled = shuffled
        this.seed = seed
        this.turn = turn
    }

    /// The track `step` places into a run. In a mode with bosses the Warden is kept for them.
    fun track(step: Int = 0, bosses: Boolean = false): MusicSector {
        val others = if (bosses) tracks.filter { it != warden } else tracks
        val list = if (others.isEmpty()) tracks else others
        val place = turn + step
        if (!(shuffled && list.size > 2)) return list[(place + (if (shuffled) (seed % 2uL).toInt() else 0)) % list.size]
        val round = order(list, place / list.size)
        return round[place % list.size]
    }

    /// The boss brings the Warden's track, unless that is switched off.
    fun boss(step: Int = 0): MusicSector = if (tracks.contains(warden)) warden else track(step, true)

    /// Every track once per round, and never the same one twice in a row.
    private fun order(list: List<MusicSector>, round: Int): List<MusicSector> {
        fun deal(round: Int): List<MusicSector> {
            var rng = SeededRNG(seed = seed + (round).toULong() * 0x9E3779B9uL)
            return rng.shuffled(list)
        }
        var now = deal(round)
        if (round > 0 && now.first() == deal(round - 1).last()) { now = listOf(now[1], now[0]) + now.drop(2) }
        return now
    }
}

/// One track is six loops that start on the same sample. `danger` is shared by all of them.
/// The case order is the order in which the mixer stores them.
enum class MusicLayer {
    atmos, bass, beat, tops, arp, hype, danger;

    /// Length of the loop, in bars.
    val bars: Int get() {
        when (this) {
            beat, tops -> return 8
            danger -> return 4
            else -> return 16
        }
    }
}

/// What the soundtrack should express right now. A pure function of the game state, so
/// the music can never claim something the engine did not say.
data class MusicScore(
    var sector: MusicSector = MusicSector.skyline,
    var scene: Scene = Scene.menu,
    /// 0…1: how much is going on. Every layer has its own threshold.
    var energy: Double = 0.0,
    /// 0…1: how close the RAM is to empty.
    var danger: Double = 0.0,
) {
    enum class Scene { menu, pause, run }

    fun gain(layer: MusicLayer): Double {
        when (scene) {
            Scene.menu -> {
                when (layer) {                  // the groove is there from the first screen
                    atmos -> return 1.0
                    bass -> return 0.7
                    beat -> return 0.6
                    tops -> return 0.5
                    arp -> return 0.6
                    else -> return 0.0
                }
            }
            Scene.pause -> {         // the drums drop out, the pulse stays
                when (layer) {
                    atmos -> return 1.0
                    bass -> return 0.7
                    tops -> return 0.5
                    arp -> return 0.6
                    else -> return 0.0
                }
            }
            Scene.run -> {
                when (layer) {
                    atmos -> return 1 - 0.35 * ramp(energy, 0.60, 1.0)
                    bass -> return ramp(energy, 0.10, 0.24)
                    beat -> return ramp(energy, 0.20, 0.34) * (1 - 0.25 * danger)
                    tops -> return ramp(energy, 0.28, 0.40)
                    arp -> return ramp(energy, 0.50, 0.68) * (1 - 0.4 * danger)
                    hype -> return ramp(energy, 0.82, 0.94) * (1 - 0.5 * danger)
                    MusicLayer.danger -> return danger
                }
            }
        }
    }

    fun paused(): MusicScore {
        val score = copy()
        if (scene == Scene.run) { score.scene = Scene.pause; score.danger = 0.0 }
        return score
    }

    companion object {
        val menu: MusicScore get() = MusicScore()
        private val bossEvery: Int = BreachConfig().bossEvery
        /// BREACH: every layer the next track, the Warden always his own. Depth sets the floor, a
        /// long line and a hot meter lift it, Fever opens everything. The draft already belongs
        /// to the layer after it, so the new track is in before the drums return. PROTOCOL does the same.
        fun breach(run: BreachSnapshot, playlist: MusicPlaylist = MusicPlaylist()): MusicScore {
            val cycle = (run.layer - 1) / 4; val step = (run.layer - 1) % 4
            val job = run.job; if (job != null && run.contract == null) { return takedown(run, job, playlist) }
            val every = bossEvery
            val layer = if (run.phase == draft) run.layer + 1 else run.layer
            val boss = if (run.phase == draft) layer % every == 0 else run.isBoss
            // Layers with the Warden's own track do not use up a turn.
            val turns = if (playlist.tracks.contains(warden)) layer - 1 - (layer - 1) / every else layer - 1
            val sector = if (boss) playlist.boss(turns) else playlist.track(turns, true)
            when (run.phase) {
                over, draft -> return MusicScore(sector = sector, scene = Scene.pause)
                else -> {}
            }
            val floor = (if (run.isBoss) 0.66 else 0.36 + 0.12 * step.toDouble()) + min(0.14, cycle.toDouble() * 0.06)
            val hot = run.fever > 0
            return MusicScore(sector = sector, scene = Scene.run,
                energy = (if (hot) 1.0 else min(1.0, floor + 0.22 * min(1.0, run.chain.size.toDouble() / 8) + 0.14 * run.heat)),
                danger = (if (hot || run.phase != play) 0.0 else danger(run.ramFraction)))
        }
        /// A campaign job keeps one track. The closer you get, the more of it plays.
        private fun takedown(run: BreachSnapshot, job: TakedownJob, playlist: MusicPlaylist): MusicScore {
            val sector = if (job.isBoss) playlist.boss() else playlist.track(bosses = true)
            if (!(run.phase == play || run.phase == BreachPhase.breach)) return MusicScore(sector = sector, scene = Scene.pause)
            val hot = run.fever > 0
            val floor = (if (job.isBoss) 0.60 else 0.40) + 0.20 * (1 - run.coreFraction)
            return MusicScore(sector = sector, scene = Scene.run,
                energy = (if (hot) 1.0 else min(1.0, floor + 0.20 * min(1.0, run.chain.size.toDouble() / 8) + 0.10 * run.heat)),
                danger = (if (hot || run.phase != play) 0.0 else danger(run.ramFraction)))
        }
        /// The tap modes. A campaign core keeps one track, in a longer run they change every minute.
        fun taps(run: SessionSnapshot, playlist: MusicPlaylist = MusicPlaylist()): MusicScore {
            val progress = if (run.targetScore != null) run.targetProgress else min(1.0, run.elapsed / 120)
            val sector = playlist.track((run.elapsed / 60).toInt())
            if (run.isGameOver) return MusicScore(sector = sector, scene = Scene.pause)
            return MusicScore(sector = sector, scene = Scene.run,
                energy = (if (run.feverActive) 1.0 else min(1.0, 0.40 + 0.22 * progress + 0.30 * run.comboProgress)),
                danger = (if (run.feverActive) 0.0 else danger(run.ramFraction)))
        }
        private fun danger(ram: Double): Double = 1 - ramp(ram, 0.16, 0.30)
        private fun ramp(x: Double, from: Double, to: Double): Double {
            return max(0.0, min(1.0, (x - from) / (to - from)))
        }
    }
}

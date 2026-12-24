package nl.gridbreaker.ui

import nl.gridbreaker.core.MusicPlaylist
import nl.gridbreaker.core.MusicScore
import nl.gridbreaker.core.MusicSector
import kotlin.math.max
import kotlin.math.min

/// One-shot effects, each traced to a real game event. The file name is what the iPhone uses.
enum class Sfx(val file: String, val steps: Int = 1, val takes: Int = 1, val duck: Duck? = null) {
    // Drawing and detonating a line. Notes of the scale the soundtrack is in.
    link("link", steps = 12), linkArmored("link_armored", takes = 3), linkCache("link_cache", takes = 3),
    linkWorm("link_worm", takes = 3), pop("pop", steps = 12), popSlow("pop_slow", steps = 12),
    coreHit("core_hit", takes = 3), coreBreach("core_breach", duck = Duck(0.30, 0.35)),
    slowDown("slow_down"), speedUp("speed_up"), clutch("clutch"), sweepWarn("sweep_warn"), sweepFire("sweep_fire"),
    cut("cut", duck = Duck(0.40, 0.35)), corrupt("corrupt", takes = 3), crack("crack", takes = 3),
    draft("draft"), install("install"), dive("dive"), warden("warden", duck = Duck(0.45, 1.10)),
    // Shared
    fever("fever", duck = Duck(0.60, 0.35)), feverEnd("fever_end"), ramLow("ram_low"),
    gameOver("game_over", duck = Duck(0.15, 0.90)), win("win", duck = Duck(0.30, 0.35)), start("start"), count("count"),
    milestone("milestone"), record("record", duck = Duck(0.60, 0.35)), powerUp("power_up"), uiTap("ui_tap"),
    // The tap modes
    decode("decode", steps = 8), decodeWorm("decode_worm", takes = 3), decodeBig("decode_big", takes = 3),
    decodeArmored("decode_armored", takes = 3), miss("miss", takes = 3);

    /// Heavy sounds push the music aside: down to `depth`, and back in `release` seconds.
    data class Duck(val depth: Double, val release: Double)

    /// Pitches and takes are numbered files: `crack_00`, `crack_01`...
    val variants: Int get() = max(steps, takes)
    fun fileName(variant: Int) = if (variants == 1) file else "%s_%02d".format(file, variant)
}

/// What actually makes the sound. The phone has one, a test does not.
interface SoundOutput {
    fun play(sound: Sfx, variant: Int, pan: Double, volume: Double)
    fun duck(depth: Double, release: Double)
    fun music(score: MusicScore, volume: Double, slow: Double)
    /// How hard the music hits, 0...1, this many seconds from now.
    fun beat(ahead: Double): Double
}

/// Effects, and a soundtrack in layers that follows the game. The game and the menus just call
/// `play`, and the running mode says what the music should express through `score`.
object AudioEngine {
    var output: SoundOutput? = null
        set(value) { field = value; push() }

    var enabled = true
        set(value) { field = value; push() }
    var sfxVolume = 0.7
    var musicVolume = 0.85
        set(value) { field = value; push() }

    /// What the music should express. Set it as often as you like: once per frame is fine.
    var score = MusicScore.menu
        set(value) { if (field != value) { field = value; push() } }
    /// How deep in slow motion the game is (0…1): the music brakes and goes under water.
    var slow = 0.0
        set(value) { if (field != value) { field = value; push() } }
    /// Which tracks take turns. Changing it in Settings is heard at once.
    var playlist = MusicPlaylist()
        set(value) {
            field = value
            if (score.sector !in value.tracks) { score = score.copy(sector = value.track()) }
        }

    /// How hard the music hits right now (0…1), for the core on screen. A picture drawn now is
    /// on the glass about a frame and a half later, so look that far ahead.
    val beat: Double get() = output?.beat(0.02) ?: 0.0

    private val lastTake = IntArray(Sfx.entries.size) { -1 }

    /// Settings: silence must explain itself.
    var musicNote: String? = null

    private fun push() {
        output?.music(score, if (enabled) min(1.0, max(0.0, musicVolume)) else 0.0, slow)
    }

    fun play(sound: Sfx, step: Int = 0, pan: Double = 0.0, volume: Double = 1.0) {
        val output = output ?: return
        if (!enabled) return
        val variant = when {
            sound.steps > 1 -> min(max(0, step), sound.steps - 1)
            sound.takes > 1 -> { lastTake[sound.ordinal] = (lastTake[sound.ordinal] + 1) % sound.takes; lastTake[sound.ordinal] }
            else -> 0
        }
        // A little above the slider, so the effects stay on top of a heavy soundtrack.
        output.play(sound, variant, pan, volume * min(1.0, max(0.0, sfxVolume)) * 1.15)
        sound.duck?.let { output.duck(it.depth, it.release) }
    }

    /// Effects come from where they happen on the board, but never all the way left or right.
    fun pan(cell: Int, columns: Int): Double =
        if (columns < 2) 0.0 else (cell % columns / (columns - 1.0) * 2 - 1) * 0.55

    /// A run begins: the next track is up.
    fun nextRun() { playlist.turn += 1 }

    /// Back in the menu, with the track that was playing.
    fun enterMenu() {
        slow = 0.0
        score = MusicScore(sector = if (score.sector in playlist.tracks) score.sector else playlist.track())
    }

    /// Settings lets you hear a track, also one that is off.
    fun audition(sector: MusicSector) { score = MusicScore(sector = sector) }
}

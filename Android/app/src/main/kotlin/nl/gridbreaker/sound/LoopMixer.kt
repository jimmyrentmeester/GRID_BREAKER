package nl.gridbreaker.sound

import nl.gridbreaker.core.MusicLayer
import nl.gridbreaker.core.MusicScore
import nl.gridbreaker.core.MusicSector
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.tan

/// One track, loaded: for every `MusicLayer`, in order, sixteen-bit stereo samples (left, right,
/// left...) of exactly a whole number of bars.
class LoopDeck(val sector: MusicSector, val layers: List<ShortArray>) {
    init { require(layers.size == MusicLayer.entries.size) }
}

/// Plays all layers of a track as one instrument: one position for everything, so nothing can
/// drift apart. Slowing down, muffling and changing track all happen in here, on the sound
/// thread. The others only hand over wishes. A copy of LoopMixer.swift, down to the numbers.
class LoopMixer {
    private class Wish(val gains: FloatArray, val volume: Float, val slow: Float)
    private class Duck(val depth: Float, val release: Float)

    @Volatile private var wished = Wish(FloatArray(count), 0f, 0f)
    @Volatile private var ducked: Duck? = null
    private val next = AtomicReference<LoopDeck?>()
    /// What is playing.
    @Volatile var playing: MusicSector? = null
        private set

    /// Where the music was at one moment, so that the picture can work out where it is now.
    class Clock(val sector: MusicSector, val position: Double, val time: Double, val rate: Double, val beat: Float, val bass: Float)
    /// Only as fresh as the last `mark`. Null when nothing sounds.
    @Volatile var clock: Clock? = null
        private set

    // Everything below belongs to the sound thread.
    private var wish = wished
    private var deck: LoopDeck? = null
    private var fading: LoopDeck? = null
    private var position = 0.0
    private var fadingPosition = 0.0
    private var fade = 0f
    private var risen = 1f
    private var rate = 1.0
    private val level = FloatArray(count)
    private var volume = 0f
    private var duck: Duck? = null
    private var duckLevel = 1f
    private var duckHold = 0
    private var muffle = 0f
    private var l1 = 0f
    private var l2 = 0f
    private var r1 = 0f
    private var r2 = 0f

    // MARK: From the other threads

    fun set(score: MusicScore, volume: Double, slow: Double) {
        val gains = FloatArray(count) { score.gain(MusicLayer.entries[it]).toFloat() }
        wished = Wish(gains, volume.toFloat(), max(0.0, min(1.0, slow)).toFloat())
    }

    /// Step back at once for a heavy sound, and return over `release` seconds.
    fun duck(depth: Double, release: Double) { ducked = Duck(depth.toFloat(), release.toFloat()) }

    /// Comes in on the next bar, from its own first beat.
    fun queue(deck: LoopDeck) { next.set(deck) }

    // MARK: Sound thread

    /// The next frame to be rendered is heard at `time`, in seconds.
    fun mark(time: Double) {
        val sector = deck?.sector
        clock = if (sector == null || volume <= 0.0001f) null else
            Clock(sector, position, time, rate, level[MusicLayer.beat.ordinal], level[MusicLayer.bass.ordinal])
    }

    /// Writes one block of at most 64 frames.
    fun render(n: Int, left: FloatArray, right: FloatArray) {
        for (i in 0 until n) { left[i] = 0f; right[i] = 0f }
        wish = wished
        if (wish.volume == 0f && volume < 0.0001f) {        // sound is off: cost nothing
            volume = 0f
            return
        }
        val dt = n / sampleRate
        val slow = wish.slow.toDouble()
        val wanted = 1 - 0.42 * slow
        rate += (wanted - rate) * (1 - exp(-dt * (if (wanted < rate) 18.0 else 7.0)))
        if (abs(wanted - rate) < 0.0005) {
            rate = wanted
            if (wanted == 1.0) { position = floor(position) }      // whole samples again
        }

        // The next track starts on a bar line; the old one is gone in a few hundredths.
        if (fading == null && next.get() != null) {
            val start = position % barFrames
            if (deck == null || start + rate * n >= barFrames || (position < 1 && volume < 0.001f)) {
                fading = deck
                fadingPosition = position
                fade = 1f
                deck = next.getAndSet(null)
                playing = deck?.sector
                position = 0.0
                risen = 0f
            }
        }
        val deck = deck ?: return
        val old = fading

        val up = min(1f, risen + n / rise)
        val gone = max(0f, fade - (dt / 0.06).toFloat())
        for (layer in 0 until count) {
            val from = level[layer]; val to = wish.gains[layer]
            var end = from + (to - from) * (1 - exp(-dt * (if (to > from) 8.0 else 2.6))).toFloat()
            if (abs(to - end) < 0.0005f) { end = to }
            level[layer] = end
            if (from == 0f && end == 0f) { continue }
            add(deck.layers[layer], position, n, from * risen, end * up, left, right)
            if (old != null) { add(old.layers[layer], fadingPosition, n, from * fade, end * gone, left, right) }
        }
        risen = up
        position += rate * n
        if (old != null) {
            fadingPosition += rate * n
            fade = gone
            if (fade <= 0f) { fading = null }
        }
        // All loops divide sixteen bars, so the position can wrap there.
        if (position >= whole) { position -= whole }

        finish(n, dt, left, right)
    }

    private fun add(loop: ShortArray, start: Double, n: Int, from: Float, to: Float, left: FloatArray, right: FloatArray) {
        val frames = loop.size / 2
        var gain = from / 32_768f
        val step = (to - from) / 32_768f / n
        val whole = start.toInt()
        var index = whole % frames
        if (rate == 1.0 && whole.toDouble() == start) {
            for (i in 0 until n) {
                left[i] += loop[index * 2] * gain
                right[i] += loop[index * 2 + 1] * gain
                gain += step
                if (++index == frames) { index = 0 }
            }
            return
        }
        var part = start - whole
        for (i in 0 until n) {
            val after = if (index + 1 == frames) 0 else index + 1
            val f = part.toFloat()
            left[i] += (loop[index * 2] * (1 - f) + loop[after * 2] * f) * gain
            right[i] += (loop[index * 2 + 1] * (1 - f) + loop[after * 2 + 1] * f) * gain
            gain += step
            part += rate
            if (part >= 1) { part -= 1; index = after }
        }
    }

    /// Volume, ducking, and the low-pass that puts slow motion under water.
    private fun finish(n: Int, dt: Double, left: FloatArray, right: FloatArray) {
        val asked = ducked
        if (asked !== duck) {
            duck = asked
            duckHold = (0.25 * sampleRate).toInt()
        }
        val from = volume * duckLevel
        if (duckHold > 0) {
            duckHold -= n
            duckLevel += ((asked?.depth ?: 1f) - duckLevel) * (1 - exp(-dt / 0.015)).toFloat()
        } else {
            duckLevel += (1 - duckLevel) * (1 - exp(-dt / max(0.05, (asked?.release ?: 1f).toDouble()))).toFloat()
        }
        volume += (wish.volume - volume) * (1 - exp(-dt / 0.05)).toFloat()
        val step = (volume * duckLevel - from) / n

        muffle += (wish.slow - muffle) * (1 - exp(-dt / 0.05)).toFloat()
        if (muffle < 0.002f && wish.slow == 0f) { muffle = 0f }
        val cutoff = 18_000 * 0.039.pow(muffle.toDouble())
        val g = tan(PI * cutoff / sampleRate).toFloat(); val k = 1.25f
        val h = 1 / (1 + g * (g + k))
        // Blend the filter in, so passing through zero does not click.
        val wet = min(1f, muffle * 12)
        var gain = from
        for (i in 0 until n) {
            gain += step
            val l = left[i] * gain; val r = right[i] * gain
            val lv3 = l - l2; val lv1 = h * (l1 + g * lv3); val lv2 = l2 + g * lv1
            l1 = 2 * lv1 - l1; l2 = 2 * lv2 - l2
            val rv3 = r - r2; val rv1 = h * (r1 + g * rv3); val rv2 = r2 + g * rv1
            r1 = 2 * rv1 - r1; r2 = 2 * rv2 - r2
            left[i] = l + (lv2 - l) * wet
            right[i] = r + (rv2 - r) * wet
        }
    }

    companion object {
        const val sampleRate = 44_100.0
        /// 108 BPM: one bar is exactly this many frames.
        const val barFrames = 98_000
        private const val whole = 16.0 * barFrames
        private val count = MusicLayer.entries.size
        /// A new track rises over this many frames (3 ms): too short to soften a kick, enough to not click.
        private const val rise = 128f
    }
}

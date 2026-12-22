package nl.gridbreaker.sound

import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min

/// Everything you hear, added up: the music, up to sixteen effects at once, and a limiter that
/// catches the peaks when a core breaks in the middle of a full mix. Knows nothing of Android,
/// so a check can render it without a phone.
class SoundDesk {
    val music = LoopMixer()

    private class Shot(val samples: ShortArray, val left: Float, val right: Float) { var at = 0 }
    private val asked = ConcurrentLinkedQueue<Shot>()

    // Everything below belongs to the sound thread.
    private val voices = arrayOfNulls<Shot>(16)
    private var turn = 0
    private val left = FloatArray(block)
    private val right = FloatArray(block)
    private val lateLeft = FloatArray(block)
    private val lateRight = FloatArray(block)
    private var gain = 1f
    private var lateNeed = 1f

    /// Sixteen-bit stereo samples, played once. `pan` runs from -1 (left) to 1.
    fun play(samples: ShortArray, volume: Double, pan: Double) {
        asked.add(Shot(samples, (volume * min(1.0, 1 - pan)).toFloat(), (volume * min(1.0, 1 + pan)).toFloat()))
    }

    /// Forget effects that were asked for while nobody was listening.
    fun clear() = asked.clear()

    /// Writes the next `block` frames, left and right in turn, starting at `at`.
    fun render(out: FloatArray, at: Int) {
        music.render(block, left, right)
        while (true) {
            val shot = asked.poll() ?: break
            // A free voice, or else the one that has been busy the longest.
            val free = voices.indexOf(null)
            if (free >= 0) { voices[free] = shot } else { voices[turn] = shot; turn = (turn + 1) % voices.size }
        }
        for (v in voices.indices) {
            val shot = voices[v] ?: continue
            val n = min(block, shot.samples.size / 2 - shot.at)
            var s = shot.at * 2
            for (i in 0 until n) {
                left[i] += shot.samples[s++] * shot.left / 32_768f
                right[i] += shot.samples[s++] * shot.right / 32_768f
            }
            shot.at += n
            if (n < block) { voices[v] = null }
        }
        limit(out, at)
    }

    /// Looks one block (1.5 ms) ahead: by the time a peak comes out, the level is already down,
    /// and it only changes in straight lines. What comes out never passes the ceiling.
    private fun limit(out: FloatArray, at: Int) {
        var peak = 0f
        for (i in 0 until block) { peak = max(peak, max(abs(left[i]), abs(right[i]))) }
        val need = if (peak > 1f) 1 / peak else 1f
        val end = min(min(lateNeed, need), gain + (1 - gain) * release)
        val step = (end - gain) / block
        for (i in 0 until block) {
            gain += step
            out[at + i * 2] = lateLeft[i] * gain * ceiling
            out[at + i * 2 + 1] = lateRight[i] * gain * ceiling
        }
        gain = end
        lateNeed = need
        left.copyInto(lateLeft); right.copyInto(lateRight)
    }

    companion object {
        const val block = 64
        /// Going to the phone's own sample rate comes after this and can add a hair.
        const val ceiling = 0.94f
        private val release = (1 - exp(-block / LoopMixer.sampleRate / 0.08)).toFloat()
    }
}

/// From 44,100 frames a second to what the phone's own hardware runs at. Android only takes the
/// short road to the speaker if an app delivers that rate itself.
class Resampler(private val source: SoundDesk, rate: Int) {
    private val step = LoopMixer.sampleRate / rate
    private val plain = rate == LoopMixer.sampleRate.toInt()
    private val fresh = FloatArray(SoundDesk.block * 2)
    private var next = SoundDesk.block
    /// The four frames around the point being read.
    private val around = FloatArray(8)
    private var part = 0.0

    fun render(out: FloatArray, frames: Int) {
        for (i in 0 until frames) {
            if (plain) { pull(); out[i * 2] = around[6]; out[i * 2 + 1] = around[7]; continue }
            while (part >= 1) { pull(); part -= 1 }
            val t = part.toFloat()
            for (c in 0..1) {
                val a = around[c]; val b = around[2 + c]; val d = around[4 + c]; val e = around[6 + c]
                val m = (d - a) * 0.5f; val n = (e - b) * 0.5f
                out[i * 2 + c] = ((2 * (b - d) + m + n) * t + (3 * (d - b) - 2 * m - n)) * t * t + m * t + b
            }
            part += step
        }
    }

    private fun pull() {
        if (next == SoundDesk.block) { source.render(fresh, 0); next = 0 }
        around.copyInto(around, 0, 2, 8)
        around[6] = fresh[next * 2]; around[7] = fresh[next * 2 + 1]
        next++
    }
}

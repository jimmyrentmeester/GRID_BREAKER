package nl.gridbreaker.sound

import nl.gridbreaker.core.MusicLayer
import nl.gridbreaker.core.MusicSector
import org.json.JSONObject
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/// How hard the drums of a loop hit, 0...1 for every moment. The core on screen breathes with
/// this. The hits come from the same script that plays the drums, so they are exactly in time.
/// `hits` holds pairs: the frame of a drum, and its strength.
class LoopPulse(frames: Int, hits: List<Pair<Double, Double>>) {
    private val values = FloatArray(frames / STEP)

    init {
        for ((frame, strength) in hits) {
            val at = frame / STEP; val first = floor(at).toInt() - 2
            for (i in 0 until min(values.size, 170)) {
                // Up in two values, down over a third of a second. Past the end it goes on at the start.
                val since = first + i - at
                val height = if (since < 0) max(0.0, 1 + since / 2) else exp(-since * STEP / LoopMixer.sampleRate / 0.13)
                val index = (first + i).mod(values.size)
                values[index] = max(values[index], (strength * height).toFloat())
            }
        }
    }

    fun value(position: Double): Double {
        if (values.isEmpty() || !position.isFinite()) return 0.0
        val at = position / STEP; val whole = floor(at)
        val i = whole.toLong().mod(values.size); val f = at - whole
        return values[i] * (1 - f) + values[(i + 1) % values.size] * f
    }

    companion object {
        /// Frames per value: 400 in a bar, about 6 ms each.
        private const val STEP = 245

        /// The bare tempo: four soft beats in a bar, for when there are no drums.
        val tempo = LoopPulse(LoopMixer.barFrames, List(4) { it * LoopMixer.barFrames / 4.0 to 0.35 })

        /// Every track's drums, from the `beats.json` that `scripts/sound` writes.
        fun read(json: String): Map<MusicSector, LoopPulse> {
            val tracks = JSONObject(json)
            return MusicSector.entries.filter { tracks.has(it.name) }.associateWith { sector ->
                val hits = tracks.getJSONArray(sector.name)
                LoopPulse(MusicLayer.beat.bars * LoopMixer.barFrames,
                    List(hits.length()) { i -> hits.getJSONArray(i).let { it.getDouble(0) to it.getDouble(1) } })
            }
        }

        /// How hard the music hits at `time`, 0...1: the drums, or the bare tempo while only the
        /// bass plays. Zero when nothing sounds. `time` in seconds, on the clock's own scale.
        fun beat(pulses: Map<MusicSector, LoopPulse>, clock: LoopMixer.Clock?, time: Double): Double {
            clock ?: return 0.0
            val since = time - clock.time
            if (abs(since) >= 1) return 0.0         // the speaker stands still
            val position = clock.position + since * clock.rate * LoopMixer.sampleRate
            val drums = (pulses[clock.sector]?.value(position) ?: 0.0) * clock.beat
            return min(1.0, max(drums, tempo.value(position) * clock.bass))
        }
    }
}

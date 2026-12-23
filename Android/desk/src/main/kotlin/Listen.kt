import nl.gridbreaker.core.*
import nl.gridbreaker.sound.*
import java.io.File
import kotlin.math.*

/// Sound without a speaker: is everything where it should be, and does nothing click or clip?
/// `<folder>` holds the music as raw sixteen-bit stereo, made with ffmpeg.
fun listen(folder: String, out: String?): Boolean {
    var good = true
    fun check(what: String, ok: Boolean, extra: Any = "") { println("${if (ok) "ok  " else "FAIL"} $what $extra"); good = good && ok }
    fun raw(name: String, frames: Int): ShortArray {
        val b = java.nio.ByteBuffer.wrap(File(folder, "$name.raw").readBytes()).order(java.nio.ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        b.position(8192 * 2)
        return ShortArray(frames * 2).also { b.get(it) }
    }
    fun deck(sector: MusicSector) = LoopDeck(sector, MusicLayer.entries.map {
        raw(if (it == MusicLayer.danger) "common_danger" else "${sector.name}_${it.name}", it.bars * LoopMixer.barFrames) })
    val a = deck(MusicSector.skyline); val b = deck(MusicSector.kernel)
    val bar = LoopMixer.barFrames

    val desk = SoundDesk()
    val full = MusicScore(sector = MusicSector.skyline, scene = MusicScore.Scene.run, energy = 1.0)
    desk.music.set(full, 0.6, 0.0)
    desk.music.queue(a)
    val blocks = bar * 6 / 64
    val sound = FloatArray(blocks * 128)
    val hit = ShortArray(44100 * 2) { if (it / 2 % 100 < 50) 30000 else -30000 }
    var changed = -1
    val began = System.nanoTime()
    for (i in 0 until blocks) {
        val at = i * 64
        if (at in bar * 2 until bar * 2 + 64) { desk.music.queue(b) }
        if (at in bar * 4 until bar * 4 + 64) { repeat(6) { desk.play(hit, 1.0, 0.0) }; desk.music.duck(0.3, 0.35) }
        if (at in bar * 5 until bar * 5 + 64) { desk.music.set(full, 0.6, 1.0) }
        desk.render(sound, i * 128)
        if (changed < 0 && desk.music.playing == MusicSector.kernel) { changed = at }
    }
    val cost = (System.nanoTime() - began) / 1e9 / (blocks * 64 / 44100.0)
    check("the next track starts at the bar line", changed in bar * 3 - 64..bar * 3, changed - bar * 3)
    val peak = sound.maxOf { abs(it) }
    check("six loud hits at once stay under the ceiling", peak <= SoundDesk.ceiling + 1e-4f, peak)
    fun rms(from: Int, to: Int) = sqrt((from * 2 until to * 2).sumOf { sound[it].toDouble().pow(2) } / ((to - from) * 2))
    check("music plays", rms(bar, bar * 2) > 0.05, "%.3f".format(rms(bar, bar * 2)))
    // Compare with the loops themselves, added by hand: same sample, one block later.
    var off = 0.0; var size = 0.0
    for (i in bar until bar + 20_000) {
        var s = 0.0
        for (l in MusicLayer.entries) { val d = a.layers[l.ordinal]; s += d[(i % (d.size / 2)) * 2] / 32768.0 * full.gain(l) }
        val mine = sound[(i + 64) * 2] / SoundDesk.ceiling / 0.6
        size += s * s; off += (s - mine) * (s - mine)
    }
    check("the layers lie exactly on each other", sqrt(off / size) < 0.12, "%.4f".format(sqrt(off / size)))
    check("costs little", cost < 0.05, "%.4f of the time".format(cost))

    // A pure tone through the resampler has to come out as that tone.
    val tone = SoundDesk()
    tone.play(ShortArray(44100 * 4) { (sin(2 * PI * 1000 * (it / 2) / 44100) * 16000).toInt().toShort() }, 1.0, 0.0)
    val wide = FloatArray(48000 * 2)
    val sampler = Resampler(tone, 48000)
    for (i in 0 until 200) { val part = FloatArray(240 * 2); sampler.render(part, 240); part.copyInto(wide, i * 480) }
    var re = 0.0; var im = 0.0; var all = 0.0
    for (i in 4800 until 43200) { val v = wide[i * 2].toDouble(); re += v * cos(2 * PI * 1000 * i / 48000); im += v * sin(2 * PI * 1000 * i / 48000); all += v * v }
    val pure = (re * re + im * im) * 2 / 38400 / all
    check("a tone stays a tone at 48 kHz", pure > 0.9999, "%.6f".format(pure))
    if (out != null) {
        val bytes = java.nio.ByteBuffer.allocate(sound.size * 4).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        sound.forEach(bytes::putFloat); File(out).writeBytes(bytes.array())
    }
    return good
}

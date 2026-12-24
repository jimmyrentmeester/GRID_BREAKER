package nl.gridbreaker.platform

import android.content.Context
import android.content.res.AssetManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioPlaybackConfiguration
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import nl.gridbreaker.core.MusicLayer
import nl.gridbreaker.core.MusicScore
import nl.gridbreaker.core.MusicSector
import nl.gridbreaker.sound.LoopDeck
import nl.gridbreaker.sound.LoopMixer
import nl.gridbreaker.sound.LoopPulse
import nl.gridbreaker.sound.Resampler
import nl.gridbreaker.sound.SoundDesk
import nl.gridbreaker.ui.AudioEngine
import nl.gridbreaker.ui.Sfx
import nl.gridbreaker.ui.SoundOutput
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.min

/// The sound of the game on a phone: reads the files, and keeps the speaker fed from its own
/// thread. If any of it fails the game plays on in silence.
class PhoneSound(context: Context) : SoundOutput {
    private val assets: AssetManager = context.assets
    private val audio = context.getSystemService(AudioManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    /// Reads files, one after the other.
    private val reader = Executors.newSingleThreadExecutor { work ->
        // Behind the game, but not on the slow road Android has for real background work.
        Thread({ Process.setThreadPriority(5); work.run() }, "Sound files")
    }
    private val desk = SoundDesk()
    @Volatile private var effects: Map<Sfx, List<ShortArray?>> = emptyMap()
    private var player: Player? = null
    /// Per track: where the drums hit.
    private val pulses = try {
        LoopPulse.read(assets.open("beats.json").use { it.readBytes().decodeToString() })
    } catch (e: Exception) { Log.w(TAG, "no beats", e); emptyMap() }

    // Music: what is asked, and where the reading stands. Main thread only.
    private var score = MusicScore.menu
    private var volume = 0.0
    private var slow = 0.0
    /// Another app is playing something the player chose: stay silent.
    private var yields = false
    private var loading = false
    private var queued: MusicSector? = null
    private val unreadable = sortedSetOf<String>()
    /// The danger loop belongs to every track, so it is read once.
    private var danger: ShortArray? = null
    private var awake = false

    init {
        reader.execute {
            val began = System.nanoTime()
            for (sound in Sfx.entries) {
                effects = effects + (sound to List(sound.variants) { read("${sound.fileName(it)}.flac") })
            }
            Log.i(TAG, "effects ready: ${effects.values.sumOf { family -> family.count { it != null } }} in ${(System.nanoTime() - began) / 1_000_000} ms")
        }
    }

    // MARK: What the game asks

    override fun play(sound: Sfx, variant: Int, pan: Double, volume: Double) {
        if (!awake) return
        val samples = effects[sound]?.getOrNull(variant) ?: return
        desk.play(samples, volume, pan)
    }

    override fun duck(depth: Double, release: Double) = desk.music.duck(depth, release)

    override fun music(score: MusicScore, volume: Double, slow: Double) {
        this.score = score; this.volume = volume; this.slow = slow
        push()
        look()
    }

    override fun beat(ahead: Double): Double = LoopPulse.beat(pulses, desk.music.clock, System.nanoTime() / 1e9 + ahead)

    // MARK: In front and away

    fun wake() {
        if (awake) return
        awake = true
        desk.clear()
        player = Player(desk, audio)
        audio.registerAudioPlaybackCallback(others, main)
        makeRoom(audio.activePlaybackConfigurations)
        look()
    }

    fun sleep() {
        if (!awake) return
        awake = false
        audio.unregisterAudioPlaybackCallback(others)
        player?.stop()
        player = null
    }

    /// Someone who is already listening to music or a video keeps it: ours stays silent, the
    /// effects play on top.
    private val others = object : AudioManager.AudioPlaybackCallback() {
        override fun onPlaybackConfigChanged(configs: MutableList<AudioPlaybackConfiguration>) = makeRoom(configs)
    }

    private fun makeRoom(playing: List<AudioPlaybackConfiguration>) {
        yields = playing.any { it.audioAttributes.usage == AudioAttributes.USAGE_MEDIA }
        note()
        push()
        look()
    }

    private fun note() {
        AudioEngine.musicNote = when {
            yields -> "Silent while another app is playing"
            unreadable.isEmpty() -> null
            else -> "Music files could not be read: " + unreadable.joinToString(", ")
        }
    }

    private fun push() = desk.music.set(score, if (yields) 0.0 else volume * 0.72, slow)

    /// Is the right track playing? If not, fetch it; the mixer brings it in on the bar.
    private fun look() {
        val sector = score.sector
        if (!awake || volume == 0.0 || yields || loading || desk.music.playing == sector || queued == sector) return
        loading = true
        reader.execute {
            val began = System.nanoTime()
            val missing = mutableListOf<String>()
            val deck = try { load(sector, missing) } catch (e: OutOfMemoryError) { Log.w(TAG, "no room for $sector"); null }
            deck?.let(desk.music::queue)
            Log.i(TAG, "music ready: ${sector.name} in ${(System.nanoTime() - began) / 1_000_000} ms, missing $missing")
            main.post {
                if (deck != null) { queued = sector }
                if (unreadable.addAll(missing)) { note() }
            }
            // Leave room for the bar line to pass before looking again. A file that cannot be
            // read is not worth trying ten times a second either.
            main.postDelayed({ loading = false; settle() }, if (deck == null) 30_000 else 4_200)
        }
    }

    /// Asks again until the track that was read is the one that plays: while the sound is off or
    /// the game is away that can take forever, and reading it again would not help.
    private fun settle() {
        if (desk.music.playing == queued) { queued = null }
        look()
    }

    /// A loop that cannot be read stays silent; the rest of the track plays on.
    private fun load(sector: MusicSector, missing: MutableList<String>): LoopDeck? {
        val layers = MusicLayer.entries.map { layer ->
            val frames = layer.bars * LoopMixer.barFrames
            val shared = layer == MusicLayer.danger
            val name = if (shared) "common_danger" else "${sector.name}_${layer.name}"
            val known = if (shared) danger else null
            known ?: read("$name.mp3", MARGIN, frames)?.also { if (shared) { danger = it } }
                ?: ShortArray(frames * 2).also { missing.add(name) }
        }
        return if (missing.size == layers.size) null else LoopDeck(sector, layers)
    }

    // MARK: Files

    /// Sixteen-bit stereo samples of a sound file. With `frames`: exactly that many, after
    /// leaving out `skip`; every layer goes through the same decoder, so they stay together.
    private fun read(name: String, skip: Int = 0, frames: Int? = null): ShortArray? = try {
        assets.openFd(name).use { file ->
            val extractor = MediaExtractor()
            var codec: MediaCodec? = null
            try {
                extractor.setDataSource(file.fileDescriptor, file.startOffset, file.length)
                val format = extractor.getTrackFormat(0)
                check(format.getInteger(MediaFormat.KEY_SAMPLE_RATE) == LoopMixer.sampleRate.toInt() && format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) == 2)
                extractor.selectTrack(0)
                val sink = Sink(skip * 2, frames?.let { it * 2 }, ((format.getLong(MediaFormat.KEY_DURATION) * LoopMixer.sampleRate / 1e6).toInt() + 64) * 2)
                codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
                codec.configure(format, null, null, 0)
                codec.start()
                decode(extractor, codec, sink)
                sink.result()
            } finally {
                codec?.release()
                extractor.release()
            }
        }
    } catch (e: Exception) {
        Log.w(TAG, "cannot read $name", e)
        null
    }

    private fun decode(extractor: MediaExtractor, codec: MediaCodec, sink: Sink) {
        val info = MediaCodec.BufferInfo()
        var fed = false; var idle = 0
        while (!sink.full) {
            if (!fed) {
                val i = codec.dequeueInputBuffer(0)
                if (i >= 0) {
                    val n = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                    fed = n < 0
                    codec.queueInputBuffer(i, 0, max(0, n), max(0, extractor.sampleTime), if (fed) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                    if (!fed) { extractor.advance() }
                }
            }
            val o = codec.dequeueOutputBuffer(info, 5_000)
            if (o < 0) { check(++idle < 1_000) { "the decoder hangs" }; continue }
            idle = 0
            val buffer = codec.getOutputBuffer(o)!!
            buffer.position(info.offset).limit(info.offset + info.size)
            sink.add(buffer.order(ByteOrder.nativeOrder()).asShortBuffer())
            codec.releaseOutputBuffer(o, false)
            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
        }
    }

    private class Sink(private var skip: Int, private val wanted: Int?, guess: Int) {
        private var data = ShortArray(wanted ?: guess)
        private var size = 0
        val full get() = wanted != null && size == wanted

        fun add(samples: java.nio.ShortBuffer) {
            val over = min(skip, samples.remaining())
            samples.position(samples.position() + over)
            skip -= over
            var n = samples.remaining()
            if (wanted != null) { n = min(n, wanted - size) } else if (size + n > data.size) { data = data.copyOf(max(size + n, data.size * 2)) }
            samples.get(data, size, n)
            size += n
        }

        fun result(): ShortArray {
            check(size > 0 && (wanted == null || size == wanted)) { "only $size samples" }
            return if (size == data.size) data else data.copyOf(size)
        }
    }

    /// Feeds the speaker. Starts with a short queue, and makes it longer on a phone that cannot
    /// keep up, so that a hit is heard as soon as this phone allows.
    private class Player(private val desk: SoundDesk, private val audio: AudioManager) {
        @Volatile private var going = true
        private val work = thread(name = "Sound") {
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
            while (going) {
                try { run() } catch (e: Exception) { Log.w(TAG, "speaker lost", e) }
                if (going) { try { Thread.sleep(500) } catch (_: InterruptedException) { } }      // headphones in or out: open it again
            }
        }

        /// Waits for the last few milliseconds, so that two threads never render at once.
        fun stop() { going = false; work.interrupt(); work.join(500) }

        private fun run() {
            val rate = audio.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)?.toIntOrNull()?.takeIf { it in 22_050..96_000 } ?: 48_000
            val burst = audio.getProperty(AudioManager.PROPERTY_OUTPUT_FRAMES_PER_BUFFER)?.toIntOrNull()?.takeIf { it in 48..2_048 } ?: 240
            val least = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_FLOAT) / 8
            val track = AudioTrack.Builder()
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setEncoding(AudioFormat.ENCODING_PCM_FLOAT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
                .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                .setBufferSizeInBytes(max(least * 2, burst * 8) * 8)
                .build()
            try {
                var queue = track.setBufferSizeInFrames(max(burst * 3, rate / 50))
                val source = Resampler(desk, rate)
                val out = FloatArray(burst * 2)
                track.play()
                var late = 0; var turns = 0
                // When a frame that is written now will be heard: the phone tells now and then which
                // one is at the speaker, over Bluetooth too.
                val stamp = AudioTimestamp(); var written = 0L; var known = false
                Log.i(TAG, "speaker open: $rate Hz, burst $burst, queue $queue of ${track.bufferCapacityInFrames}, mode ${track.performanceMode}")
                while (going) {
                    if (turns % 64 == 0) { known = track.getTimestamp(stamp) }
                    val heard = if (known) stamp.nanoTime / 1e9 + (written - stamp.framePosition) / rate.toDouble()
                        else System.nanoTime() / 1e9 + queue / rate.toDouble()
                    desk.music.mark(heard)
                    source.render(out, burst)
                    written += burst
                    val n = track.write(out, 0, out.size, AudioTrack.WRITE_BLOCKING)
                    check(n >= 0) { "error $n" }
                    if (++turns % 16 == 0 && track.underrunCount > late) {
                        late = track.underrunCount
                        queue = track.setBufferSizeInFrames(min(queue + burst, track.bufferCapacityInFrames))
                    }
                }
                track.pause()
            } finally {
                track.release()
            }
        }
    }

    companion object {
        const val TAG = "GridSound"
        /// The music files repeat themselves this many frames past both ends. See `scripts/sound/pack.py`.
        private const val MARGIN = 8_192
    }
}

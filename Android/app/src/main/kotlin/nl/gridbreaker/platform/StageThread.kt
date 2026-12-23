package nl.gridbreaker.platform

import android.content.res.AssetManager
import android.opengl.EGL14.*
import android.opengl.EGLConfig
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES30
import android.util.Log
import android.view.Surface
import nl.gridbreaker.ui.StageFrame
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
import kotlin.math.sqrt

/// The graphics chip works on a thread of its own, so a heavy picture never holds up a finger.
/// The game hands over pictures; if they come faster than they can be drawn, only the newest
/// counts. The last one is kept, for when the phone takes the surface away and gives it back.
class StageThread(private val assets: AssetManager) {
    private val lock = ReentrantLock()
    private val changed = lock.newCondition()

    // Guarded by the lock.
    private var surface: Surface? = null
    /// Goes up when a surface comes or goes: the phone may hand out the same object again.
    private var turn = 0
    private val farewells = mutableListOf<() -> Unit>()
    private var width = 0
    private var height = 0
    private var incoming = StageFrame()
    private var fresh = false
    private var known = false
    private var held = false        // the thread has an EGL surface on `surface`
    private var closing = false
    private var gone = false        // the thread has said its last farewell

    /// How many pictures a second the screen can show, and which share of them is asked for.
    @Volatile var refresh = 60f
    @Volatile var every = 1
        private set
    @Volatile var drawn = 0L
        private set

    private val work = Thread(::run, "Stage").apply { start() }

    // MARK: Main thread

    fun submit(frame: StageFrame) = lock.withLock {
        frame.copyTo(incoming)
        fresh = true; known = true
        changed.signalAll()
    }

    fun attach(surface: Surface, width: Int, height: Int) = lock.withLock {
        if (this.surface !== surface) { turn++ }
        this.surface = surface; this.width = width; this.height = height
        fresh = known
        changed.signalAll()
    }

    /// The phone takes the surface back when this returns. So it waits for the picture being drawn,
    /// but not for long: a late one is thrown away, a waiting finger is not.
    fun detach() = lock.withLock {
        turn++
        surface = null
        changed.signalAll()
        var left = 500_000_000L
        while (held && left > 0) { left = changed.awaitNanos(left) }
    }

    /// Lets go of the surface without waiting; `then` runs once nothing is drawn on it any more.
    fun detach(then: () -> Unit) = lock.withLock {
        turn++
        surface = null
        if (gone) { then() } else { farewells.add(then); changed.signalAll() }
    }

    fun close() = lock.withLock {
        closing = true
        turn++
        surface = null
        changed.signalAll()
    }

    // MARK: Graphics thread

    private var quality = lastQuality
    private var warm = false        // the first picture on a surface also loads things, so it does not count
    private var load = 0.0
    private var samples = 0

    private fun run() {
        try { draw() } catch (e: Exception) {
            Log.e(TAG, "no picture", e)
            // The game itself goes on; do not leave the main thread waiting.
        }
        letGo(last = true)
    }

    private fun letGo(last: Boolean = false) {
        lock.withLock {
            gone = last
            held = false
            changed.signalAll()
            farewells.toList().also { farewells.clear() }
        }.forEach { it() }
    }

    private fun draw() {
        val display = eglGetDisplay(EGL_DEFAULT_DISPLAY)
        check(eglInitialize(display, IntArray(1), 0, IntArray(1), 0)) { "eglInitialize ${eglGetError()}" }
        val found = arrayOfNulls<EGLConfig>(1); val count = IntArray(1)
        eglChooseConfig(display, intArrayOf(EGL_RENDERABLE_TYPE, EGLExt.EGL_OPENGL_ES3_BIT_KHR, EGL_SURFACE_TYPE, EGL_WINDOW_BIT or EGL_PBUFFER_BIT,
            EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_NONE), 0, found, 0, 1, count, 0)
        val config = checkNotNull(found[0]) { "no config" }
        val context = eglCreateContext(display, config, EGL_NO_CONTEXT, intArrayOf(EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE), 0)
        check(context != EGL_NO_CONTEXT) { "eglCreateContext ${eglGetError()}" }
        // Somewhere to stand while there is no surface, so that everything loaded stays loaded.
        val nowhere = eglCreatePbufferSurface(display, config, intArrayOf(EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE), 0)
        var window: EGLSurface = EGL_NO_SURFACE
        try {
            check(eglMakeCurrent(display, nowhere, nowhere, context)) { "eglMakeCurrent ${eglGetError()}" }
            val began = System.nanoTime()
            val renderer = StageRenderer(assets)
            Log.i(TAG, "${GLES30.glGetString(GLES30.GL_RENDERER)}, ${GLES30.glGetString(GLES30.GL_VERSION)}, shaders in ${(System.nanoTime() - began) / 1_000_000} ms")

            val frame = StageFrame()
            var on: Surface? = null
            var seen = 0
            var w = 0; var h = 0
            while (true) {
                val leave: Boolean
                lock.withLock {
                    while (!closing && turn == seen && !(fresh && on != null)) { changed.awaitUninterruptibly() }
                    leave = closing || turn != seen
                    if (!leave) {
                        incoming.copyTo(frame)
                        fresh = false
                        w = width; h = height
                    }
                }
                if (leave) {
                    eglMakeCurrent(display, nowhere, nowhere, context)
                    if (window != EGL_NO_SURFACE) { eglDestroySurface(display, window); window = EGL_NO_SURFACE }
                    letGo()
                    if (lock.withLock { closing }) break
                    // Taken and held in one go, so that it cannot be given up in between.
                    lock.withLock {
                        on = surface
                        seen = turn
                        on?.let {
                            window = try { eglCreateWindowSurface(display, config, it, intArrayOf(EGL_NONE), 0) } catch (e: IllegalArgumentException) { EGL_NO_SURFACE }
                            held = window != EGL_NO_SURFACE
                        }
                    }
                    if (window != EGL_NO_SURFACE) { eglMakeCurrent(display, window, window, context) }
                    samples = 0; load = 0.0; warm = false
                    continue
                }
                if (window == EGL_NO_SURFACE) continue

                val start = System.nanoTime()
                renderer.draw(frame, w, h, quality)
                val fence = GLES30.glFenceSync(GLES30.GL_SYNC_GPU_COMMANDS_COMPLETE, 0)
                GLES30.glClientWaitSync(fence, GLES30.GL_SYNC_FLUSH_COMMANDS_BIT, 200_000_000)
                GLES30.glDeleteSync(fence)
                val took = (System.nanoTime() - start) / 1e9
                if (drawn == 0L) { Log.i(TAG, "first picture: ${w}x$h, ${renderer.format}, error ${GLES30.glGetError()}") }
                if (!eglSwapBuffers(display, window)) { Log.w(TAG, "eglSwapBuffers ${eglGetError()}") }
                drawn++
                if (warm) { measure(took) }
                warm = true
                if (took > 0.1) { rest(took, seen) }
            }
        } finally {
            eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT)
            if (window != EGL_NO_SURFACE) { eglDestroySurface(display, window) }
            eglDestroySurface(display, nowhere)
            eglDestroyContext(display, context)
            eglReleaseThread()
        }
    }

    /// The phone draws its own screens with the same chip. One that is this slow gets as long
    /// for those as the picture took, or a tap would wait behind a row of our pictures.
    private fun rest(seconds: Double, seen: Int) = lock.withLock {
        var left = (minOf(seconds, 1.0) * 1e9).toLong()
        while (left > 0 && !closing && turn == seen) { left = changed.awaitNanos(left) }
    }

    /// A phone that cannot keep up first gets a softer picture, then half as many: a steady
    /// sixty beats a stuttering hundred and twenty.
    private fun measure(took: Double) {
        load += took
        // Thirty pictures give a fair number, but a very slow phone should not wait for all of them.
        if (++samples < 30 && load < (if (samples < 3) 1.0 else 0.5)) return
        val share = load / samples * refresh / every
        val before = quality
        if (share > 0.8) {
            if (quality <= 0.72f && refresh / every > 80) { every *= 2; quality = 1f } else {
                // The work goes with the square of the quality, so this lands near the goal at once.
                quality = maxOf(0.25f, quality * minOf(0.85f, sqrt(0.65 / share).toFloat()))
            }
        } else if (share < 0.4 && quality < 1f) { quality = minOf(1f, quality * sqrt(0.6 / share).toFloat().coerceAtMost(1.4f)) }
        if (quality != before) { Log.i(TAG, "quality %.2f, %.1f ms a picture, every %d".format(quality, load / samples * 1000, every)) }
        lastQuality = quality
        load = 0.0; samples = 0
    }

    companion object {
        const val TAG = "GridStage"
        /// Where the next stage starts, so that not every screen has to find out again.
        @Volatile private var lastQuality = 1f
    }
}

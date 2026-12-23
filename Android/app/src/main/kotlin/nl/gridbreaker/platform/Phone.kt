package nl.gridbreaker.platform

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.SurfaceTexture
import android.util.Log
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.TextureView
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.viewinterop.AndroidView
import nl.gridbreaker.BuildConfig
import nl.gridbreaker.ui.Platform
import nl.gridbreaker.ui.StageFrame
import java.io.IOException
import kotlin.math.min

/// What the screens need from an Android phone.
class Phone(private val activity: Activity) : Platform {
    override val version = "v${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})"

    override fun share(text: String) {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        try { activity.startActivity(Intent.createChooser(send, null)) } catch (_: ActivityNotFoundException) { }
    }

    override fun picture(path: String): ImageBitmap? =
        try { activity.assets.open(path).use { BitmapFactory.decodeStream(it) }?.asImageBitmap() } catch (_: IOException) { null }

    /// Without this a line drawn from the edge would be the phone's own gesture for going back.
    override fun board(modifier: Modifier) = modifier.systemGestureExclusion()

    @Composable
    override fun OnBack(enabled: Boolean, action: () -> Unit) = BackHandler(enabled, action)

    @Composable
    override fun Stage(modifier: Modifier, running: Boolean, inPage: Boolean, frame: (Double) -> StageFrame?) {
        val stage = remember { StageThread(activity.assets) }
        DisposableEffect(stage) { onDispose { stage.close() } }
        val latest by rememberUpdatedState(frame)
        LaunchedEffect(stage, running) {
            @Suppress("DEPRECATION")
            stage.refresh = activity.windowManager.defaultDisplay.refreshRate
            var last = 0L; var turn = 0
            var spent = 0L; var pictures = 0
            while (running) {
                withFrameNanos { now ->
                    if (++turn % stage.every != 0) return@withFrameNanos
                    // After a hiccup the game goes on where it was, instead of jumping ahead.
                    val elapsed = if (last == 0L) 0.0 else min(0.05, (now - last) / 1e9)
                    last = now
                    val began = System.nanoTime()
                    latest(elapsed)?.let(stage::submit)
                    spent += System.nanoTime() - began
                    if (++pictures == 600) {
                        Log.i(StageThread.TAG, "the game itself takes %.2f ms a picture".format(spent / 600e6))
                        spent = 0; pictures = 0
                    }
                }
            }
        }
        AndroidView({ context -> if (inPage) texture(TextureView(context), stage) else window(SurfaceView(context), stage) }, modifier)
    }

    /// Behind the window: the quickest road to the glass.
    private fun window(view: SurfaceView, stage: StageThread) = view.apply {
        holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) = Unit
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
                // Sharper than this the eye does not see it, but the battery feels it.
                val most = 1_200
                if (min(view.width, view.height) > most && min(width, height) > most) {
                    val k = most / min(view.width, view.height).toDouble()
                    holder.setFixedSize((view.width * k).toInt(), (view.height * k).toInt())
                } else {
                    stage.attach(holder.surface, width, height)
                }
            }
            override fun surfaceDestroyed(holder: SurfaceHolder) = stage.detach()
        })
    }

    /// Part of the page, so that it scrolls and fades along.
    private fun texture(view: TextureView, stage: StageThread) = view.apply {
        isOpaque = true
        surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            private var surface: Surface? = null
            override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
                surface = Surface(texture).also { stage.attach(it, width, height) }
            }
            override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) {
                surface?.let { stage.attach(it, width, height) }
            }
            override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
                val old = surface
                surface = null
                stage.detach { old?.release(); texture.release() }
                return false        // given back later, by the line above
            }
            override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = Unit
        }
    }
}

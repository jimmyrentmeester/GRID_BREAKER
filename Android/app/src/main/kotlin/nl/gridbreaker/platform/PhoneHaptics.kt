package nl.gridbreaker.platform

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationEffect
import android.os.VibrationEffect.Composition
import android.os.Vibrator
import android.util.Log
import nl.gridbreaker.ui.Haptics
import java.util.concurrent.Executors

/// Taps on the hand. Every phone has another motor, so this takes the finest thing it can do:
/// ready-made taps with a strength, else a short buzz with a strength, else a short buzz.
class PhoneHaptics(context: Context) : Haptics.Output {
    @Suppress("DEPRECATION")
    private val motor = context.getSystemService(Vibrator::class.java)?.takeIf { it.hasVibrator() }
    /// Asking the motor takes a moment, and that must not cost the game a picture.
    private val hand = Executors.newSingleThreadExecutor { Thread(it, "Haptics") }
    private val fine = Build.VERSION.SDK_INT >= 30 &&
        motor?.areAllPrimitivesSupported(Composition.PRIMITIVE_CLICK, Composition.PRIMITIVE_TICK) == true
    private val graded = motor?.hasAmplitudeControl() == true
    private val use = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()

    override fun tap(kind: Haptics.Tap, strength: Double) = play {
        if (fine && Build.VERSION.SDK_INT >= 30) {
            val sort = if (kind == Haptics.Tap.light || kind == Haptics.Tap.soft) Composition.PRIMITIVE_TICK else Composition.PRIMITIVE_CLICK
            VibrationEffect.startComposition().addPrimitive(sort, strength.toFloat().coerceIn(0.05f, 1f)).compose()
        } else {
            val (time, force) = when (kind) {
                Haptics.Tap.light -> 10L to 110; Haptics.Tap.soft -> 14L to 80
                Haptics.Tap.medium -> 16L to 180; Haptics.Tap.rigid -> 12L to 255
            }
            VibrationEffect.createOneShot(time, if (graded) (force * strength).toInt().coerceIn(1, 255) else VibrationEffect.DEFAULT_AMPLITUDE)
        }
    }

    override fun success() = play { pattern(longArrayOf(0, 18, 90, 28), intArrayOf(0, 150, 0, 255)) }
    override fun error() = play { pattern(longArrayOf(0, 24, 60, 24, 60, 40), intArrayOf(0, 200, 0, 200, 0, 255)) }

    private fun pattern(times: LongArray, forces: IntArray) =
        if (graded) VibrationEffect.createWaveform(times, forces, -1) else VibrationEffect.createWaveform(times, -1)

    @Suppress("DEPRECATION")
    private fun play(effect: () -> VibrationEffect) {
        val motor = motor ?: return
        hand.execute { try { motor.vibrate(effect(), use) } catch (e: Exception) { Log.w("GridHaptics", "no tap", e) } }
    }
}

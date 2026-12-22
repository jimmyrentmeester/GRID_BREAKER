package nl.gridbreaker

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.systemBarsIgnoringVisibility
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.union
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import nl.gridbreaker.core.TakedownDemo
import nl.gridbreaker.platform.Phone
import nl.gridbreaker.platform.PhoneHaptics
import nl.gridbreaker.platform.PhoneSound
import nl.gridbreaker.ui.*
import kotlin.math.max

class MainActivity : ComponentActivity() {
    private var active by mutableStateOf(false)
    private var calm by mutableStateOf(false)
    private lateinit var sound: PhoneSound

    @OptIn(ExperimentalLayoutApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(SystemBarStyle.dark(0), SystemBarStyle.dark(0))
        window.attributes = window.attributes.apply {
            if (Build.VERSION.SDK_INT >= 28) { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES }
        }

        neonFonts = fonts()
        if (TakedownDemo.all.isEmpty()) {
            TakedownDemo.all = TakedownDemo.read(assets.open("takedown_demos.json").use { it.readBytes().decodeToString() })
        }
        val store = GameStore(Prefs(this))
        sound = loaded ?: PhoneSound(applicationContext).also { loaded = it }
        AudioEngine.output = sound
        Haptics.output = PhoneHaptics(this)
        store.begin()

        val phone = Phone(this)
        // Before Android 11 a hidden bar takes no room, but the strip where it lies does not always
        // pass on a touch. So there the bars are measured by hand.
        val old = Build.VERSION.SDK_INT < 30
        val oldTop = if (old) system("status_bar_height") else 0
        val oldBottom = if (old && system("config_showNavigationBar", "bool") != 0) system("navigation_bar_height") else 0
        setContent {
            // Also when the bars are hidden: the same screen, whether or not they slide in.
            val insets = WindowInsets.systemBarsIgnoringVisibility.union(WindowInsets.displayCutout)
            val density = LocalDensity.current
            Root(store, phone, calm, active, Safe(max(insets.getTop(density), oldTop).toFloat(), max(insets.getBottom(density), oldBottom).toFloat()))
        }
    }

    /// The board needs the whole screen, and a swipe over it must not open anything. The bars come
    /// back with every dialog of the phone, so they are sent away again each time.
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) return
        WindowCompat.getInsetsController(window, window.decorView).run {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
    }

    override fun onResume() {
        super.onResume()
        calm = Settings.Global.getFloat(contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
        active = true
        sound.wake()
    }

    override fun onPause() {
        active = false
        sound.sleep()
        super.onPause()
    }

    /// A measure (or a yes or no) from the phone's own settings; 0 if it has none by that name.
    @SuppressLint("DiscouragedApi", "InternalInsetResource")
    private fun system(name: String, kind: String = "dimen"): Int {
        val id = resources.getIdentifier(name, kind, "android")
        return when {
            id == 0 -> 0
            kind == "bool" -> if (resources.getBoolean(id)) 1 else 0
            else -> resources.getDimensionPixelSize(id)
        }
    }

    private fun fonts() = FontFamily(
        font("500Medium", FontWeight.Medium), font("600SemiBold", FontWeight.SemiBold), font("700Bold", FontWeight.Bold),
        font("800ExtraBold", FontWeight.ExtraBold), font("800ExtraBold_Italic", FontWeight.ExtraBold, FontStyle.Italic))

    private fun font(name: String, weight: FontWeight, style: FontStyle = FontStyle.Normal) =
        Font("fonts/JetBrainsMono_$name.ttf", assets, weight, style)

    private companion object {
        /// Outlives the screen, so the sounds are read only once.
        @SuppressLint("StaticFieldLeak") var loaded: PhoneSound? = null
    }

    /// The save, kept by the phone, and by Google's backup if the player has that on.
    private class Prefs(context: Context) : GameStore.Disk {
        private val file = context.getSharedPreferences("save", MODE_PRIVATE)
        override fun read(key: String): String? = file.getString(key, null)
        override fun write(key: String, text: String) = file.edit().putString(key, text).apply()
    }
}

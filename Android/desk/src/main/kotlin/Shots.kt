import androidx.compose.foundation.layout.Spacer
import androidx.compose.runtime.*
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.platform.Font
import androidx.compose.ui.unit.Density
import nl.gridbreaker.core.*
import nl.gridbreaker.ui.*
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image
import java.io.File

/// A phone without a phone: the screens are really there and can be touched, only the stage is
/// left open. For every picture the numbers of the stage are written beside it, for a browser to draw.
private class PaperPhone(private val repo: String) : Platform {
    class Shown(val frame: StageFrame, val x: Float, val y: Float, val w: Float, val h: Float)
    val stages = mutableMapOf<Any, Shown>()
    override val version = "v2.0 (1)"
    override fun share(text: String) = println(text)
    override fun picture(path: String): ImageBitmap? {
        val file = File(repo, "App/GRID_BREAKER/Assets.xcassets/Charges/${path.substringAfterLast('/').removeSuffix(".jpg")}.imageset/art.jpg")
        return if (file.exists()) Image.makeFromEncoded(file.readBytes()).toComposeImageBitmap() else null
    }
    var back: (() -> Unit)? = null

    @Composable
    override fun OnBack(enabled: Boolean, action: () -> Unit) {
        val latest by rememberUpdatedState(action)
        DisposableEffect(enabled) {
            val old = back; val mine = { latest() }
            if (enabled) { back = mine }
            onDispose { if (back === mine) { back = old } }
        }
    }

    @Composable
    override fun Stage(modifier: Modifier, running: Boolean, inPage: Boolean, frame: (Double) -> StageFrame?) {
        val key = remember { Any() }; val latest by rememberUpdatedState(frame)
        var place by remember { mutableStateOf(floatArrayOf(0f, 0f, 1f, 1f)) }
        LaunchedEffect(running) {
            var last = 0L
            while (running) {
                withFrameNanos { now ->
                    val picture = latest(if (last == 0L) 0.0 else minOf(0.05, (now - last) / 1e9))
                    last = now
                    if (picture != null) { stages[key] = Shown(picture, place[0], place[1], place[2], place[3]) }
                }
            }
        }
        DisposableEffect(key) { onDispose { stages.remove(key) } }
        Spacer(modifier.onGloballyPositioned {
            val p = it.positionInRoot()
            place = floatArrayOf(p.x, p.y, it.size.width.toFloat(), it.size.height.toFloat())
        }.drawBehind { drawRect(Color.Transparent, blendMode = BlendMode.Src) })
    }
}

class Memory(vararg start: Pair<String, String>) : GameStore.Disk {
    val texts = mutableMapOf(*start)
    override fun read(key: String) = texts[key]
    override fun write(key: String, text: String) { texts[key] = text }
}

@OptIn(ExperimentalComposeUiApi::class)
private class Shoot(repo: String, val out: File, val name: String, val width: Int, val height: Int, val density: Float, store: GameStore, first: Screen,
    boot: Boolean = false, top: Float = 47f, bottom: Float = 34f) {
    private val phone = PaperPhone(repo)
    private var now = 1L
    private val scene = ImageComposeScene((width * density).toInt(), (height * density).toInt(), Density(density)) {
        Root(store, phone, false, true, Safe(top * density, bottom * density), first, boot)
    }
    private var count = 0

    fun pass(seconds: Double, step: Double = 1.0 / 30) {
        repeat((seconds / step).toInt().coerceAtLeast(1)) {
            now += (step * 1e9).toLong()
            scene.render(now).close()
        }
    }
    fun down(x: Number, y: Number) = scene.sendPointerEvent(PointerEventType.Press, at(x, y), timeMillis = now / 1000000)
    fun move(x: Number, y: Number) = scene.sendPointerEvent(PointerEventType.Move, at(x, y), timeMillis = now / 1000000)
    fun up(x: Number, y: Number) = scene.sendPointerEvent(PointerEventType.Release, at(x, y), timeMillis = now / 1000000)
    private fun at(x: Number, y: Number) = Offset(x.toFloat() * density, y.toFloat() * density)
    fun tap(x: Number, y: Number) {
        down(x, y)
        pass(0.05)
        up(x, y)
        pass(0.6)
    }
    fun back() {
        phone.back?.invoke()
        pass(0.6)
    }
    fun shot(what: String = "") {
        val file = "$name${if (what.isEmpty()) "" else "-$what"}"
        now += 16_000_000
        val image = scene.render(now)
        File(out, "$file.png").writeBytes(image.encodeToData(EncodedImageFormat.PNG)!!.bytes)
        val list = phone.stages.values.toList()
        File(out, "$file.stages").writeText(list.joinToString("\n") { s ->
            "${s.x} ${s.y} ${s.w} ${s.h} " + (s.frame.uniforms.toList() + s.frame.quads.take(s.frame.count * 16)).joinToString(" ")
        })
        count++
    }
    fun end() = scene.close()
}

/// A save with a bit of everything, as of a player who has been at it for a while.
fun playedStore(): GameStore = GameStore(Memory()).apply {
    begin()
    repeat(3) { recordSession(20000 + it * 7000, 1766400000000) }
    recordBreach(84210, 6)
    for (id in 1..4) { recordJob(JobResult(TakedownJob.job(id)!!, false, true, if (id == 2) 1 else 0, 20.0, 1.0)) }
    recordJob(JobResult(TakedownJob.job(5)!!, false, true, 0, 20.0, 1.0))
    keepLoot(BreachExploit.entries[0], Corp.halcyon)
    updateSheet()
}

fun takeShots(repo: String, folder: String, only: String?) {
    TakedownDemo.all = TakedownDemo.read(File(repo, "App/GRID_BREAKER/takedown_demos.json").readText())
    val fonts = File(repo, "Android/app/src/main/assets/fonts")
    fun font(name: String, weight: FontWeight, style: FontStyle = FontStyle.Normal) = Font(File(fonts, "JetBrainsMono_$name.ttf"), weight, style)
    neonFonts = FontFamily(font("500Medium", FontWeight.Medium), font("600SemiBold", FontWeight.SemiBold), font("700Bold", FontWeight.Bold),
        font("800ExtraBold", FontWeight.ExtraBold), font("800ExtraBold_Italic", FontWeight.ExtraBold, FontStyle.Italic))
    val out = File(folder).apply { mkdirs() }
    fun shoot(name: String, first: Screen, store: GameStore = playedStore(), w: Int = 390, h: Int = 844, boot: Boolean = false, script: Shoot.() -> Unit) {
        if (only != null && !name.startsWith(only)) { return }
        val s = Shoot(repo, out, name, w, h, 2f, store, first, boot)
        try { s.script() } finally { s.end() }
    }
    fun Shoot.settled() {
        pass(1.2)
        shot()
    }

    shoot("menu", Screen.menu) { settled() }
    shoot("menu-new", Screen.menu, GameStore(Memory()).apply { begin() }) { settled() }
    shoot("menu-small", Screen.menu, w = 360, h = 640) { settled() }
    shoot("menu-tablet", Screen.menu, w = 800, h = 1280) { settled() }
    shoot("boot", Screen.menu, boot = true) {
        pass(0.4)
        shot()
    }
    // The very first start: straight into the lesson, and from there to the menu with a next step.
    for ((name, w, h) in listOf(Triple("newcomer", 390, 844), Triple("small-newcomer", 360, 640))) {
        shoot(name, Screen.menu, GameStore(Memory()).apply { begin() }, w, h, true) {
            pass(6.0)
            shot()
            pass(90.0, 0.1)
            shot("later")
            back()
            shot("pause")
        }
    }
    val pages = Screen.entries - setOf(Screen.menu, Screen.breach, Screen.classic, Screen.daily, Screen.protocol)
    for (screen in pages) {
        shoot("$screen", screen) { settled() }
        shoot("small-$screen", screen, w = 360, h = 640) { settled() }
        shoot("tablet-$screen", screen, w = 800, h = 1280) { settled() }
    }
    for (screen in listOf(Screen.cyberdeck, Screen.scores, Screen.codex, Screen.rapSheet, Screen.loadout)) {
        shoot("long-$screen", screen, w = 390, h = 3000) { settled() }
    }
    shoot("charge", Screen.rapSheet) {
        pass(0.3)
        Thread.sleep(600)       // the page itself waits by the real clock
        pass(1.5)
        shot("counted")
        tap(150, 335)
        pass(0.6)
        shot()
    }
    // Everything bought: the choice of a start exploit.
    shoot("maxed", Screen.cyberdeck, playedStore().apply {
        for (upgrade in CyberdeckUpgrade.entries) { repeat(upgrade.maxLevel) { purchase(upgrade) } }
        startRuns(CyberdeckUpgrade.ram)
    }, h = 1100) { settled() }
    shoot("looks", Screen.loadout) {
        pass(0.8)
        // Every shelf, and the third look on it.
        for ((i, x) in listOf(60, 150, 240, 330).withIndex()) {
            tap(x, 513)
            pass(1.5)
            shot("$i")
            tap(310, 600)
            pass(4.0)
            shot("$i-try")
        }
    }
    shoot("breach", Screen.breach) {
        pass(3.0)
        shot()
        // A line through whatever comes by, a few times.
        for (round in 1..4) {
            down(60, 500)
            for (i in 0..60) {
                move(60 + (i % 20) * 14, 500 + i * 4)
                pass(0.03)
                if (round == 1 && i == 30) { shot("line") }
            }
            up(340, 740)
            pass(0.15)
            if (round == 1) { shot("blast") }
            pass(1.0)
        }
        back()
        shot("pause")
        back()
        pass(75.0, 0.1)
        shot("over")
    }
    for ((name, w, h) in listOf(Triple("", 390, 844), Triple("small-", 360, 640), Triple("tablet-", 800, 1280))) {
        for (mode in listOf(Screen.breach, Screen.daily, Screen.protocol)) {
            shoot("${name}run-$mode", mode, w = w, h = h) {
                pass(3.0)
                shot()
                back()
                shot("pause")
                back()
                pass(75.0, 0.1)
                shot("over")
            }
        }
    }
    shoot("classic", Screen.classic) {
        pass(0.4)
        shot("count")
        Thread.sleep(2600)
        pass(4.0)
        shot()
        for (i in 0 until 9) { tap(85 + i % 3 * 110, 490 + i / 3 * 110) }
        shot("tapped")
        pass(40.0, 0.1)
        shot("over")
    }
    shoot("campaign", Screen.campaign) {
        pass(0.8)
        tap(180, 330)
        pass(0.8)
        shot("corp")
        tap(180, 480)
        pass(2.5)
        shot("briefing")
        back()
        tap(190, 720)
        pass(2.5)
        shot("boss")
        tap(190, 725)
        pass(3.0)
        shot("fight")
        back()
        shot("fight-pause")
        back()
        pass(60.0, 0.1)
        shot("lost")
    }
    shoot("quarantine", Screen.campaign) {
        pass(0.8)
        tap(180, 330)
        pass(0.8)
        tap(180, 458)
        pass(2.5)
        shot("briefing")
        tap(190, 725)
        pass(3.0)
        shot("start")
        pass(2.0)
        shot("few")
        pass(3.5)
        shot("many")
    }
}

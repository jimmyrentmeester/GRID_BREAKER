package nl.gridbreaker.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.*
import androidx.compose.ui.unit.Density
import nl.gridbreaker.core.*
import kotlin.math.max
import kotlin.math.min

/// The one surface behind every screen. The screen on show says what is on it, so moving from
/// the menu into a run never tears the picture down.
class StageHost {
    class Source(val frame: (Double) -> StageFrame?)

    private val sources = mutableStateListOf<Source>()
    var running by mutableStateOf(true)

    fun frame(elapsed: Double): StageFrame? = sources.lastOrNull()?.frame?.invoke(elapsed)
    fun show(source: Source) { sources.add(source) }
    fun hide(source: Source) { sources.remove(source) }
}

val LocalStage = staticCompositionLocalOf<StageHost> { error("No stage") }
/// What the notch and the system bars take, in pixels.
data class Safe(val top: Float, val bottom: Float) {
    fun top(density: Density) = top / density.density
    fun bottom(density: Density) = bottom / density.density
}
val LocalSafe = staticCompositionLocalOf { Safe(0f, 0f) }
/// False while the app is not in front.
val LocalActive = compositionLocalOf { true }

/// Shows `frame` on the stage for as long as this is on screen.
@Composable
private fun OnStage(running: Boolean, key: Any, frame: (Double) -> StageFrame?) {
    val host = LocalStage.current
    val latest by rememberUpdatedState(frame)
    DisposableEffect(host, key) {
        val source = StageHost.Source { latest(it) }
        host.show(source)
        onDispose { host.hide(source) }
    }
    SideEffect { host.running = running }
}

/// The playing field of a run: the picture, the words that lie on it, and the finger.
@Composable
fun BreachStage(model: BreachModel, layout: BreachLayout, paused: Boolean) {
    val calm = LocalCalm.current
    var tick by remember { mutableIntStateOf(0) }
    SideEffect {
        model.scene.layout = layout
        model.scene.calm = calm
    }
    OnStage(!paused, model) { elapsed -> model.frame(elapsed).also { tick++ } }
    BoardWords(model, { tick }, 0.0, LocalPlatform.current.board(Modifier.fillMaxSize()).semantics { contentDescription = "Game board" }.boardTouches(model))
}

/// Follows one finger, with every sample the glass took, so that a fast flick never skips a node.
@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
private fun Modifier.boardTouches(model: BreachModel): Modifier = pointerInput(model) {
    fun Offset.point() = Vec(x / density, y / density)
    awaitEachGesture {
        val first = awaitFirstDown(requireUnconsumed = false)
        first.consume()
        model.touchBegan(first.position.point())
        var ended = false
        try {
            while (!ended) {
                val change = awaitPointerEvent().changes.firstOrNull { it.id == first.id }
                if (change == null) { break }
                for (sample in change.historical) { model.touchMoved(sample.position.point()) }
                model.touchMoved(change.position.point())
                // A gesture of the system takes the finger over: the change arrives consumed.
                if (change.changedToUpIgnoreConsumed()) {
                    ended = true
                    if (change.isConsumed) { model.dropLine() } else { model.touchEnded() }
                }
                change.consume()
            }
        } finally {
            if (!ended) { model.dropLine() }
        }
    }
}

/// Numbers that belong to things on the board, and the length of the chain above the finger,
/// where you are looking anyway. Drawn again with every frame of the stage.
@Composable
fun BoardWords(model: BreachModel, tick: () -> Int, smallest: Double, modifier: Modifier) {
    val measurer = rememberTextMeasurer(0)
    val known = remember { mutableMapOf<String, TextLayoutResult>() }
    val pop = remember { Animatable(1f) }
    var shown by remember { mutableStateOf("") }
    LaunchedEffect(shown) {
        if (shown.isEmpty()) { return@LaunchedEffect }
        pop.snapTo(1.35f)
        pop.animateTo(1f, spring(0.5f, 815f))
    }
    val face = remember { title(40).copy(slanted = false) }

    Spacer(modifier.drawBehind {
        tick()
        fun write(text: String, x: Double, y: Double, size: Double, color: Color, glow: Color) {
            if (known.size > 200) { known.clear() }
            // The colour is given while drawing, so one measured word serves every colour.
            val words = known.getOrPut(text) { measurer.measure(AnnotatedString(text), face.style(Color.White), softWrap = false) }
            word(words, x, y, size / 40, color, glow)
        }
        val scene = model.scene
        for (mark in scene.marks) {
            write(mark.text, mark.at.x, mark.at.y, max(mark.size, smallest), Color(mark.tint), Color(mark.glow))
        }

        val state = model.snapshot; val count = state.chain.size
        val want = state.rule?.want ?: 0
        val finger = scene.finger
        if (count <= (if (want > 0) 0 else 1) || !state.holding || finger == null) {
            shown = ""
            return@drawBehind
        }
        val text = if (want > 0) "$count/$want" else "$count"
        shown = text
        val x = min(max(46.0, finger.x), this.size.width / density - 46.0)
        val y = max(scene.layout.board.minY - 6, finger.y - 104)
        val color = if (want == 0) Color.White else if (count == want) NeonTheme.gold else if (count > want) NeonTheme.danger else Color.White
        write(text, x, y, 44 * (0.62 + min(0.6, count * 0.07)) * pop.value, color, NeonTheme.cyan)
        if (want == 0 && state.rule?.job?.countsDamage != false) {
            val small = max(14.0, smallest)
            write("×" + "%.1f".format(java.util.Locale.US, state.multiplier), x, y + 24 + 10 * small / 14, small, NeonTheme.gold, Color.Black)
        }
    })
}

private fun DrawScope.word(words: TextLayoutResult, x: Double, y: Double, scale: Double, color: Color, glow: Color) {
    val w = words.size.width; val h = words.size.height
    val left = (x * density).toFloat() - w / 2f; val top = (y * density).toFloat() - h / 2f
    withTransform({
        translate(left, top)
        scale(scale.toFloat(), scale.toFloat(), Offset(w / 2f, h / 2f))
    }) {
        drawText(words, color, shadow = Shadow(glow, Offset.Zero, 16 * density))
        drawText(words, color)
    }
}

/// The same field for Endless, Daily and Protocol. The cells lie on top; this draws what is in them.
@Composable
fun ClassicStage(model: GameModel, layout: BreachLayout) {
    val calm = LocalCalm.current
    SideEffect {
        model.scene.layout = layout
        model.scene.calm = calm
    }
    OnStage(true, model) { elapsed -> model.frame(elapsed) }
}

/// The same world without a run: the tunnel, and on the main menu an idling core.
/// `coreHeight` is the centre of the core as a fraction of the height; the menu keeps its text
/// clear of it. `place` changes with every screen: moving through the menus is a short dive.
@Composable
fun NeonBackdrop(coreHeight: Double, showsCore: Boolean, place: Any, corp: Corp? = null, props: (() -> List<StageProp>)? = null) {
    val calm = LocalCalm.current
    val scene = remember { BreachScene(BreachScene.Colors.equipped()) }
    val palette = NeonTheme.current; val trail = TrailSkins.equipped
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val width = maxWidth.value.toDouble(); val height = maxHeight.value.toDouble()
        LaunchedEffect(place) { if (scene.idle != null) { scene.surge(0.4) } }
        SideEffect {
            @Suppress("UNUSED_EXPRESSION") palette; trail
            scene.colors = BreachScene.Colors.equipped()
            scene.calm = calm
            scene.corp = corp
            if (width > 0) {
                val target = Vec(width / 2, height * coreHeight)
                if (scene.idle == null || scene.layout.size != Extent(width, height)) {
                    scene.layout = BreachLayout(Extent(width, height), 0.0, 0.0).apply { core = target }
                }
                scene.idle = BreachScene.Idle(target, showsCore)
            }
        }
        OnStage(true, scene) { elapsed ->
            if (props != null) { scene.props = props() }
            if (scene.idle == null) null else scene.frame(elapsed, null)
        }
    }
}

/// The full screen in dp, and what the system bars take of it.
@Composable
fun FullScreen(content: @Composable (Extent, Double, Double) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val density = LocalDensity.current; val safe = LocalSafe.current
        content(Extent(maxWidth.value.toDouble(), maxHeight.value.toDouble()), safe.top(density).toDouble(), safe.bottom(density).toDouble())
    }
}

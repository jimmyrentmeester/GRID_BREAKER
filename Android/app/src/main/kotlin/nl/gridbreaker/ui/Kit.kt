package nl.gridbreaker.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import kotlin.math.min

// The shared look of every screen: chamfered glass over the live tunnel, slanted
// headings, one bright action per screen. BREACH and the menus use the same parts.

/// A rectangle with its top-left and bottom-right corners cut off. The silhouette of
/// everything you can press.
class CutCorner(private val cut: Double = 12.0) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density) =
        Outline.Generic(path(size, (cut * density.density).toFloat()))

    companion object {
        fun path(size: Size, cut: Float) = Path().apply {
            val c = min(cut, min(size.width, size.height) / 2)
            moveTo(c, 0f)
            lineTo(size.width, 0f)
            lineTo(size.width, size.height - c)
            lineTo(size.width - c, size.height)
            lineTo(0f, size.height)
            lineTo(0f, c)
            close()
        }
    }
}

/// A bar with slanted ends, for RAM, heat and progress.
fun slantPath(size: Size, fraction: Double): Path = Path().apply {
    if (fraction <= 0.002) { return@apply }
    val lean = size.height * 0.45f
    val end = lean + (size.width - lean) * fraction.coerceIn(0.0, 1.0).toFloat()
    moveTo(lean, 0f)
    lineTo(end, 0f)
    lineTo(end - lean, size.height)
    lineTo(0f, size.height)
    close()
}

@Composable
fun SlantBar(color: Color, modifier: Modifier, fraction: () -> Double = { 1.0 }, track: Color = Color.Transparent, glow: Double = 0.0) {
    Spacer(modifier.drawBehind {
        if (track != Color.Transparent) { drawPath(slantPath(size, 1.0), track) }
        val bar = slantPath(size, fraction())
        if (glow > 0) { glowAround(bar, color, glow * density) }
        drawPath(bar, color)
    })
}

/// Light around a shape: a few wide, faint strokes, the same on every phone.
fun DrawScope.glowAround(path: Path, color: Color, radius: Double) {
    for (i in 1..12) {
        drawPath(path, color.copy(alpha = color.alpha * 0.045f), style = Stroke((radius * 2 * i / 12).toFloat(), join = StrokeJoin.Round))
    }
}

// MARK: - Words

/// Heavy, slanted and monospaced for headings, numbers and actions; upright for the rest.
data class Face(val size: Double, val weight: FontWeight, val slanted: Boolean = false)

fun title(size: Number) = Face(size.toDouble(), FontWeight.ExtraBold, true)
fun body(size: Number, weight: FontWeight = FontWeight.Medium) = Face(size.toDouble(), weight)

/// JetBrains Mono, set by the platform: a font file is opened differently on a phone.
var neonFonts: FontFamily = FontFamily.Monospace

data class Glow(val color: Color, val radius: Double)

fun Face.style(color: Color, align: TextAlign = TextAlign.Start, scale: Double = 1.0) = TextStyle(
    color = color, fontSize = (size * scale).sp, fontWeight = weight, fontFamily = neonFonts,
    fontStyle = if (slanted) FontStyle.Italic else FontStyle.Normal, textAlign = align,
    lineHeight = 1.2.em, lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None))

/// Text that gets smaller, down to `shrink`, before it is cut off. `glows` lie behind it.
@Composable
fun Words(text: String, face: Face, color: Color, modifier: Modifier = Modifier, lines: Int = Int.MAX_VALUE,
    shrink: Double = 1.0, align: TextAlign = TextAlign.Start, glows: List<Glow> = emptyList(), struck: Boolean = false) {
    val measurer = rememberTextMeasurer(2)
    var result by remember { mutableStateOf<TextLayoutResult?>(null, neverEqualPolicy()) }
    Spacer(modifier
        .semantics { this.text = AnnotatedString(text) }
        .drawBehind {
            val words = result ?: return@drawBehind
            val room = size.width - words.size.width
            val x = when (align) { TextAlign.Center -> room / 2; TextAlign.End -> room; else -> 0f }
            for (glow in glows) {
                drawText(words, color, Offset(x, 0f), shadow = Shadow(glow.color, Offset.Zero, (glow.radius * density).toFloat()))
            }
            drawText(words, color, Offset(x, 0f))
            if (struck) {
                val y = words.size.height * 0.54f
                drawLine(color, Offset(x, y), Offset(x + words.size.width, y), density)
            }
        }
        .layout { spacer, limits ->
            fun at(scale: Double) = measurer.measure(AnnotatedString(text), face.style(color, align, scale), maxLines = lines,
                softWrap = lines > 1, overflow = if (lines > 1) TextOverflow.Ellipsis else TextOverflow.Clip,
                constraints = Constraints(maxWidth = if (lines > 1) limits.maxWidth else Constraints.Infinity))
            var scale = 1.0
            var found = at(1.0)
            if (lines == 1) {
                if (limits.hasBoundedWidth && found.size.width > limits.maxWidth) {
                    scale = maxOf(shrink, limits.maxWidth.toDouble() / found.size.width * 0.995)
                    found = at(scale)
                }
            } else {
                while (found.didOverflowHeight && scale - 0.05 >= shrink) { scale -= 0.05; found = at(scale) }
            }
            result = found
            val width = found.size.width.coerceIn(limits.minWidth, limits.maxWidth)
            val height = found.size.height.coerceIn(limits.minHeight, limits.maxHeight)
            val place = spacer.measure(Constraints.fixed(width, height))
            layout(width, height, mapOf(androidx.compose.ui.layout.FirstBaseline to found.firstBaseline.toInt(),
                androidx.compose.ui.layout.LastBaseline to found.lastBaseline.toInt())) { place.place(0, 0) }
        })
}

/// Two soft lights in the item's own colour, as around the headings of the shops.
fun neonGlow(color: Color, radius: Double) = listOf(Glow(color.copy(alpha = 0.5f), radius * 2), Glow(color.copy(alpha = 0.9f), radius))

@Composable
fun IconWords(text: String, icon: String, face: Face, color: Color, modifier: Modifier = Modifier, iconColor: Color = color,
    shrink: Double = 1.0, glows: List<Glow> = emptyList()) {
    Row(modifier, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Icon(icon, face.size, iconColor)
        Words(text, face, color, Modifier.weight(1f, fill = false), lines = 1, shrink = shrink, glows = glows)
    }
}

// MARK: - Panels and buttons

fun Modifier.neonPanel(tint: Color = NeonTheme.cyan, lit: Boolean = false, cut: Double = 12.0): Modifier = drawBehind {
    val shape = CutCorner.path(size, (cut * density).toFloat())
    // Dark glass: opaque enough to read on, thin enough to feel the tunnel move behind it.
    val dark = NeonTheme.background
    clipPath(shape) {
        drawRect(Brush.linearGradient(listOf(blend(dark, NeonTheme.cyan, 0.16).copy(alpha = 0.90f), dark.copy(alpha = 0.88f)),
            Offset.Zero, Offset(size.width, size.height)))
        if (lit) { drawRect(tint.copy(alpha = 0.14f)) }
        drawRect(tint.copy(alpha = if (lit) 1f else 0.65f), size = Size(3 * density, size.height))
        // Half of the stroke falls outside the clip.
        drawPath(shape, tint.copy(alpha = if (lit) 0.9f else 0.22f), style = Stroke((if (lit) 1.5f else 1f) * density))
    }
}

fun blend(a: Color, b: Color, t: Double): Color {
    val f = t.coerceIn(0.0, 1.0).toFloat()
    return Color(a.red + (b.red - a.red) * f, a.green + (b.green - a.green) * f, a.blue + (b.blue - a.blue) * f)
}

fun Modifier.cutFill(color: Color, cut: Double) = drawBehind { drawPath(CutCorner.path(size, (cut * density).toFloat()), color) }
fun Modifier.cutStroke(color: Color, cut: Double, width: Double) = drawBehind {
    drawPath(CutCorner.path(size, (cut * density).toFloat()), color, style = Stroke((width * density).toFloat()))
}

/// A small dip under the finger. `label` is what TalkBack reads when the content itself has no words.
@Composable
fun Pressable(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, label: String? = null,
    content: @Composable BoxScope.() -> Unit) {
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.95f else 1f, spring(0.55f, 815f))
    Box(modifier
        .graphicsLayer { scaleX = scale; scaleY = scale }
        .clickable(touches, null, enabled, role = Role.Button, onClick = onClick)
        .then(if (label == null) Modifier else Modifier.semantics { contentDescription = label }),
        propagateMinConstraints = true, content = content)
}

/// Title row of every menu screen, with an optional fact on the right.
@Composable
fun ScreenHeader(title: String, tint: Color = NeonTheme.cyan, trailing: @Composable () -> Unit = {}) {
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Words(title, title(30), NeonTheme.textPrimary, Modifier.weight(1f).semantics { heading() }, lines = 1, shrink = 0.7,
            glows = listOf(Glow(tint, 12.0)))
        trailing()
    }
}

private val ink = Color(0.01f, 0.02f, 0.05f)

/// The one thing to do on a screen: a solid neon slab.
@Composable
fun NeonCTA(title: String, modifier: Modifier = Modifier, detail: String? = null, tint: Color = NeonTheme.cyan, onClick: () -> Unit) {
    Pressable(onClick, modifier.fillMaxWidth()) {
        Row(Modifier
            .drawBehind {
                val slab = CutCorner.path(size, 16 * density)
                glowAround(slab, tint.copy(alpha = 0.55f), 18.0 * density)
                drawPath(slab, tint)
            }
            .padding(horizontal = 22.dp, vertical = 20.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Words(title, title(25), ink, Modifier.weight(1f), lines = 1, shrink = 0.7)
            if (detail != null) { Words(detail, body(13, FontWeight.Bold), ink.copy(alpha = 0.75f), lines = 1) }
        }
    }
}

/// Secondary actions: dark glass with a coloured edge.
@Composable
fun TerminalButton(title: String, color: Color, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Pressable(onClick, modifier) {
        Words(title, body(15, FontWeight.Bold), if (color == NeonTheme.textDim) NeonTheme.textPrimary else color,
            Modifier.neonPanel(color, cut = 10.0).padding(14.dp), lines = 1, shrink = 0.75, align = TextAlign.Center)
    }
}

/// Small outlined label at the end of a row: a price, an action, a state.
@Composable
fun NeonTag(text: String, tint: Color, modifier: Modifier = Modifier, filled: Boolean = false) {
    Words(text, body(13, FontWeight.Bold), if (filled) NeonTheme.background else tint, modifier
        .cutFill(if (filled) tint else tint.copy(alpha = 0.08f), 7.0)
        .then(if (filled) Modifier else Modifier.cutStroke(tint, 7.0, 1.5))
        .padding(horizontal = 12.dp, vertical = 8.dp), lines = 1)
}

@Composable
fun CreditsLabel(credits: Int, modifier: Modifier = Modifier) {
    IconWords("${credits.grouped} CR", "bitcoinsign.circle.fill", body(16, FontWeight.Bold), NeonTheme.gold, modifier)
}

/// Darkens the lower part of the stage so words read, and leaves the core visible.
fun Modifier.scrim(): Modifier = drawBehind {
    val more = 80 * density
    val dark = NeonTheme.background
    drawRect(Brush.verticalGradient(0f to dark.copy(alpha = 0f), 0.55f to dark.copy(alpha = 0.92f), 1f to dark.copy(alpha = 0.92f),
        startY = -more, endY = size.height + more), Offset(-more, -more), Size(size.width + 2 * more, size.height + 2 * more))
}

/// A dark sheet over the whole stage, also past the edges of the column that carries it.
fun Modifier.sheet(alpha: Double): Modifier = drawBehind {
    val more = 2000 * density
    drawRect(NeonTheme.background.copy(alpha = alpha.toFloat()), Offset(-more, -more), Size(size.width + 2 * more, size.height + 2 * more))
}

/// The last row of a scrolling text fades out: there is more below.
fun Modifier.fadesOut(): Modifier = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
    drawContent()
    val h = 34 * density
    drawRect(Brush.verticalGradient(listOf(Color.Black, Color.Transparent), startY = size.height - h, endY = size.height),
        Offset(0f, size.height - h), Size(size.width, h), blendMode = BlendMode.DstIn)
}

/// Scrolls when it does not fit, and then fades at the end while there is more to see.
@Composable
fun Scrolling(modifier: Modifier = Modifier, spacing: Double = 12.0, state: ScrollState = rememberScrollState(),
    content: @Composable ColumnScope.() -> Unit) {
    Column((if (state.canScrollForward) modifier.fadesOut() else modifier).clipToSides().verticalScroll(state),
        Arrangement.spacedBy(spacing.dp), content = content)
}

/// Clips above and below only, so a glow may pass the sides.
private fun Modifier.clipToSides() = clip(object : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density) =
        Outline.Rectangle(androidx.compose.ui.geometry.Rect(-100f, 0f, size.width + 100f, size.height))
})

@Composable
fun RowScope.RunStat(label: String, value: Int) {
    Column(Modifier.weight(1f).semantics(true) {}, Arrangement.spacedBy(2.dp)) {
        Words("$value", title(25), NeonTheme.textPrimary, lines = 1, shrink = 0.6)
        Words(label, body(12), NeonTheme.textDim, lines = 1, shrink = 0.8)
    }
}

/// The column every menu lives in. On a tablet the whole canvas is drawn larger,
/// so type, icons and spacing grow together.
@Composable
fun PlayColumn(content: @Composable () -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize(), Alignment.TopCenter) {
        val density = LocalDensity.current
        val scale = if (LocalEnlarged.current) 1f else columnScale(maxWidth, maxHeight)
        CompositionLocalProvider(LocalDensity provides Density(density.density * scale, 1f)) {
            Box(Modifier.widthIn(max = 480.dp).fillMaxHeight()) { content() }
        }
    }
}

private fun columnScale(width: Dp, height: Dp) =
    if (width < 600.dp) 1f else maxOf(1.15f, minOf(1.7f, height.value / 900, width.value * 0.82f / 480))

/// The screens over a run (draft, pause, recap): the whole screen as one canvas, so on a tablet they
/// grow by the same factor as the menus while their backgrounds still reach the edges.
@Composable
fun PlayCanvas(modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val scale = columnScale(maxWidth, maxHeight)
        CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density * scale, 1f), LocalEnlarged provides true) {
            Box(modifier.fillMaxSize(), content = content)
        }
    }
}

/// Already enlarged: a column inside must not do it again.
private val LocalEnlarged = staticCompositionLocalOf { false }

/// How much larger the words of a run are, see `BreachLayout.textScale`.
val LocalRunText = staticCompositionLocalOf { 1.0 }

/// Words shown during a run, at the size `BreachLayout` has made room for.
@Composable
fun RunText(content: @Composable () -> Unit) {
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density((density.density * LocalRunText.current).toFloat(), 1f), content = content)
}

/// Takes the first of `options` whose content fits the height; the last one scrolls when even
/// that one does not. `content` is also measured without being shown, see `LocalProbe`.
@Composable
fun <T> FirstThatFits(options: List<T>, modifier: Modifier, align: Alignment.Vertical, content: @Composable (T) -> Unit) {
    androidx.compose.ui.layout.SubcomposeLayout(modifier) { limits ->
        val loose = Constraints(maxWidth = limits.maxWidth)
        val choice = options.indexOfFirst { option ->
            val probe = subcompose("probe" to option) { CompositionLocalProvider(LocalProbe provides true) { Box { content(option) } } }
            probe.first().measure(loose).height <= limits.maxHeight
        }
        val shown = subcompose("shown") {
            if (choice >= 0) { Box { content(options[choice]) } }
            else { Scrolling(spacing = 0.0) {
                content(options.last())
                Spacer(Modifier.height(30.dp))
            } }
        }.first().measure(limits.copy(minWidth = 0, minHeight = 0))
        layout(limits.maxWidth, limits.maxHeight) { shown.place(0, align.align(shown.height, limits.maxHeight)) }
    }
}

/// True where something is only measured: leave out what costs time or draws elsewhere.
val LocalProbe = staticCompositionLocalOf { false }

// MARK: - Dialogs

/// Asked before spending Credits, and before anything that cannot be undone.
@Composable
fun ConfirmDialog(title: String, message: String, confirm: String = "Buy", tint: Color = NeonTheme.gold,
    onConfirm: () -> Unit, onCancel: () -> Unit) {
    OnBack { onCancel() }
    Box(Modifier.fillMaxSize()
        .drawBehind {
            val more = 2000 * density
            drawRect(Color.Black.copy(alpha = 0.8f), Offset(-more, -more), Size(size.width + 2 * more, size.height + 2 * more))
        }
        .clickable(remember { MutableInteractionSource() }, null, onClickLabel = "Cancel", onClick = onCancel), Alignment.Center) {
        Column(Modifier.padding(32.dp).neonPanel(tint, lit = true, cut = 20.0)
            .clickable(remember { MutableInteractionSource() }, null) {}.padding(24.dp),
            Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
            Words(title, body(13, FontWeight.SemiBold), NeonTheme.textDim, lines = 1)
            Words(message, title(18), NeonTheme.textPrimary, align = TextAlign.Center)
            Row(Modifier.padding(top = 6.dp), Arrangement.spacedBy(14.dp)) {
                TerminalButton(confirm, tint, onClick = onConfirm)
                TerminalButton("Cancel", NeonTheme.textDim, onClick = onCancel)
            }
        }
    }
}

// MARK: - What the platform brings

/// The phone's back button or gesture. The platform sets the handler; the last one shown wins.
@Composable
fun OnBack(enabled: Boolean = true, action: () -> Unit) = LocalPlatform.current.OnBack(enabled, action)

/// What a screen needs from the machine it runs on.
interface Platform {
    /// The surface the tunnel, the core and the board are drawn on. `frame` is asked for a
    /// picture on every refresh of the display, with the seconds since the last one. `inPage`:
    /// a small stage that is part of a page, instead of the one behind everything.
    @Composable fun Stage(modifier: Modifier, running: Boolean, inPage: Boolean, frame: (Double) -> StageFrame?)
    @Composable fun OnBack(enabled: Boolean, action: () -> Unit)
    /// A finger on the board plays the game, also at the very edge of the glass.
    fun board(modifier: Modifier): Modifier = modifier
    fun share(text: String)
    /// A picture that came along with the game; null when it cannot be read. Takes a moment.
    fun picture(path: String): ImageBitmap?
    val version: String
}

val LocalPlatform = staticCompositionLocalOf<Platform> { error("No platform") }
/// The player asked the phone for less motion.
val LocalCalm = staticCompositionLocalOf { false }

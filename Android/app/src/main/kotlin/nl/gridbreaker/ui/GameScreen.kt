package nl.gridbreaker.ui

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.*
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import nl.gridbreaker.core.*
import kotlin.math.ceil
import kotlin.math.max

enum class TapMode(val title: String) { endless("ENDLESS"), daily("DAILY HACK"), orders("PROTOCOL") }

/// Endless, the Daily hack and Protocol. `seed` fixes the board (Daily: today's, for everyone);
/// without one every run is new. `best` is the score to beat, 0 when there is none yet.
/// `record` keeps the finished run, exactly once, and says what it yielded.
@Composable
fun GameScreen(mode: TapMode, deck: Cyberdeck, modifiers: List<RunModifier>, seed: ULong?, best: Int, onExit: () -> Unit,
    record: (SessionSnapshot) -> SessionOutcome) {
    fun fresh() = seed ?: System.currentTimeMillis().toULong()
    val active = LocalActive.current
    val model = remember {
        // Modifiers only count in Endless.
        val config = if (mode == TapMode.orders) GameConfig.protocolMode() else
            GameConfig.endless().also { if (mode == TapMode.endless) { RunModifier.apply(modifiers, it) } }
        GameModel(config, deck, fresh()).apply { paused = true }
    }
    val pays = remember { if (mode == TapMode.endless) RunModifier.creditMultiplier(modifiers) else 1.0 }
    var outcome by remember { mutableStateOf<SessionOutcome?>(null) }
    var showCodex by remember { mutableStateOf(false) }
    /// 3, 2, 1, 0 (go); null when nothing counts.
    var count by remember { mutableStateOf<Int?>(null) }
    /// Best of the runs since this screen opened, so a replay must beat the new record.
    var toBeat by remember { mutableIntStateOf(best) }
    var celebrated by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    var counting by remember { mutableStateOf<Job?>(null) }

    fun countDown() {
        counting?.cancel()
        model.paused = true
        counting = scope.launch {
            for (n in 3 downTo 1) {
                count = n
                AudioEngine.play(Sfx.count)
                Haptics.impact(Haptics.Tap.light)
                delay(560)
            }
            count = 0
            AudioEngine.play(Sfx.start)
            Haptics.success()
            model.paused = false
            delay(450)
            count = null
        }
    }
    /// An interrupted countdown stops too, or it would start the run behind the pause menu.
    fun hold() {
        if (model.snapshot.isGameOver) { return }
        counting?.cancel()
        count = null
        model.paused = true
    }
    /// A run that never got going counts down again; the rest picks up where it was.
    fun resume() { if (model.snapshot.elapsed == 0.0) countDown() else model.paused = false }
    fun replay() {
        outcome = null
        celebrated = false
        AudioEngine.nextRun()
        model.restart(fresh())
        countDown()
    }

    DisposableEffect(Unit) {
        AudioEngine.nextRun()
        countDown()
        onDispose { AudioEngine.enterMenu() }
    }
    LaunchedEffect(active) { if (!active) { hold() } }
    LaunchedEffect(model) {
        snapshotFlow { model.snapshot }.collect { s ->
            // Passing your own record is a moment, once per run and while it happens.
            if (!celebrated && toBeat > 0 && s.score > toBeat) {
                celebrated = true
                model.celebrateBest(mode == TapMode.daily)
            }
            if (s.isGameOver && outcome == null) {
                outcome = record(s)
                toBeat = max(toBeat, s.score)
            }
        }
    }
    val over by remember { derivedStateOf { model.snapshot.isGameOver } }
    OnBack {
        when {
            showCodex -> showCodex = false
            over -> onExit()
            count == null && model.paused -> resume()
            else -> hold()
        }
    }

    FullScreen { size, safeTop, safeBottom ->
        val layout = remember(size, safeTop, safeBottom) { BreachLayout(size, safeTop, safeBottom) }
        val trail = remember { Trail() }
        ClassicStage(model, layout)
        Field(model, mode, layout, trail, ::hold)
        TrailLayer(trail, TrailSkins.equipped)
        FloatingTexts(model.texts, size.width, model::drop)
        val beat = count
        if (beat != null && !over) { Countdown(beat, layout) }
        val what = if (beat != null && !over) null else if (showCodex) "codex" else if (over) "over" else if (model.paused) "pause" else null
        Crossfade(what, Modifier.fillMaxSize().padding(top = max(20.0, safeTop).dp, bottom = max(20.0, safeBottom).dp), tween(220)) { shown ->
            when (shown) {
                "codex" -> Box(Modifier.sheet(0.94)) { PlayColumn { CodexScreen { showCodex = false } } }
                "over" -> GameOver(model, mode, outcome, pays, ::replay, onExit)
                "pause" -> RunPause(::resume, ::replay, { showCodex = true }, onExit)
            }
        }
    }
}

@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable
private fun Field(model: GameModel, mode: TapMode, layout: BreachLayout, trail: Trail, onPause: () -> Unit) {
    val s = model.snapshot
    val pause by rememberUpdatedState(onPause)
    val stop = remember { { pause() } }
    if (!s.isGameOver) {
        RunHeader(mode.title, status(s, mode), if (s.feverActive) NeonTheme.gold else NeonTheme.cyan, s.score, stop, layout.headerPlace()) {
            if (s.shieldCharges > 0) {
                IconWords("${s.shieldCharges}", "shield.fill", body(14, FontWeight.Bold), NeonTheme.gold,
                    Modifier.clearAndSetSemantics { contentDescription = "${s.shieldCharges} shield charges" })
            }
        }
        val ram = remember { { model.snapshot.ramFraction } }
        val heat = remember { { model.snapshot.let { if (it.feverActive) it.feverFraction else it.comboProgress } } }
        RunMeters(ram, ceil(max(0.0, s.ramRemaining)).toInt(), heat, s.feverActive, "", layout.meterPlace())
    }
    val columns = s.gridSize.columns; val side = layout.cellSize(columns)
    val nodes = s.nodes.associateBy { it.cellIndex }
    val open = !s.isGameOver && !model.paused
    // One listener for all fingers, over the whole screen. It acts when a finger lands:
    // a reflex game must not wait for it to leave again. It lies behind the buttons.
    Box(LocalPlatform.current.board(Modifier.fillMaxSize()).then(if (!open) Modifier else Modifier.pointerInput(layout) {
        awaitEachGesture {
            do {
                val event = awaitPointerEvent()
                for (change in event.changes) {
                    val at = Vec(change.position.x / density, change.position.y / density)
                    for (sample in change.historical) { trail.add(Vec(sample.position.x / density, sample.position.y / density)) }
                    if (change.pressed) { trail.add(at) }
                    if (!change.changedToDownIgnoreConsumed() || change.isConsumed) { continue }
                    val width = model.snapshot.gridSize.columns
                    val spot = layout.grid(at, width)
                    if (spot.x >= 0 && spot.y >= 0 && spot.x < width && spot.y < width) { model.tap(spot.y.toInt() * width + spot.x.toInt()) }
                }
            } while (event.changes.any { it.pressed })
        }
    }))
    Box(Modifier.offset(layout.board.minX.dp, layout.board.minY.dp).size(layout.board.width.dp)) {
        for (cell in 0 until columns * columns) {
            key(cell) {
                Cell(nodes[cell], side, s.feverActive, cell in s.dmzZone,
                    Modifier.offset((cell % columns * side).dp, (cell / columns * side).dp), open) { model.tap(cell) }
            }
        }
        val frost by animateFloatAsState(if (s.freezeActive) 1f else 0f, tween(300))
        if (frost > 0) { FrostedBoard(Modifier.fillMaxSize().alpha(frost)) }
    }
}

/// What is going on right now, or else what to aim for.
private fun status(s: SessionSnapshot, mode: TapMode): String {
    val next = s.nextMilestone
    return when {
        s.freezeActive -> "FREEZE"
        s.scoreMultiplier > max(1, s.streakMultiplier) -> if (s.feverActive) "FEVER ×${s.scoreMultiplier}" else "OVERCLOCK ×${s.scoreMultiplier}"
        s.streakMultiplier > 1 -> "STREAK ×${s.streakMultiplier}"
        next != null -> "NEXT ${next.grouped}"
        else -> if (mode == TapMode.orders) "HOLD THE GRID" else "GO"
    }
}

// MARK: - The trail behind the finger

/// The last places the finger was. Two taps after each other are joined as well, so a game of
/// taps still leaves a trail that jumps between the cells.
class Trail {
    class Point(val at: Vec, val born: Long)
    val points = ArrayDeque<Point>()
    var version by mutableIntStateOf(0)

    fun add(at: Vec) {
        if (TrailSkins.equipped.isOff || points.lastOrNull()?.at == at) { return }
        points.addLast(Point(at, System.nanoTime()))
        while (points.size > 48) { points.removeFirst() }
        version++
    }
}

private const val trailLife = 0.6

@Composable
private fun TrailLayer(trail: Trail, skin: TrailSkin) {
    if (skin.isOff) { return }
    var now by remember { mutableLongStateOf(0L) }
    val busy by remember { derivedStateOf { trail.version; now; trail.points.isNotEmpty() } }
    LaunchedEffect(busy) {
        while (trail.points.isNotEmpty()) {
            withFrameNanos {}
            now = System.nanoTime()
            while (trail.points.isNotEmpty() && (now - trail.points.first().born) / 1e9 > trailLife) { trail.points.removeFirst() }
        }
    }
    Spacer(Modifier.fillMaxSize().drawBehind {
        trail.version
        val points = trail.points.toList(); val time = max(now, points.lastOrNull()?.born ?: 0)
        val fades = points.map { (1 - (time - it.born) / 1e9 / trailLife).coerceIn(0.0, 1.0) }
        drawTrail(skin, points.map { it.at }, fades, 0.35, 0.4)
    })
}

/// A beam through every place, with a node at each. `thin` and `small` are what is left of
/// the beam and the nodes where the trail is about to go out.
fun DrawScope.drawTrail(skin: TrailSkin, points: List<Vec>, fades: List<Double>, thin: Double, small: Double) {
    val color = skin.color
    fun pass(widen: Double, grow: Double, strength: Double) {
        for (i in points.indices) {
            val fade = fades[i]
            if (fade < 0.01) { continue }
            val at = Offset((points[i].x * density).toFloat(), (points[i].y * density).toFloat())
            if (i > 0) {
                val width = (skin.lineWidth * (thin + (1 - thin) * fade) * widen * density).toFloat()
                val dash = if (skin.dashed) PathEffect.dashPathEffect(floatArrayOf(max(0.5f, width * 0.15f), width * 1.5f)) else null
                drawLine(color.copy(alpha = (0.85 * fade * strength).toFloat()),
                    Offset((points[i - 1].x * density).toFloat(), (points[i - 1].y * density).toFloat()), at, width, StrokeCap.Round, dash)
            }
            val half = (skin.size * (small + (1 - small) * fade) * grow / 2 * density).toFloat()
            val tint = color.copy(alpha = (0.9 * fade * strength).toFloat())
            when (skin.dot) {
                Dot.circle -> drawCircle(tint, half, at)
                Dot.square -> drawRect(tint, at - Offset(half, half), androidx.compose.ui.geometry.Size(half * 2, half * 2))
                Dot.diamond -> drawPath(Path().apply {
                    moveTo(at.x, at.y - half)
                    lineTo(at.x + half, at.y)
                    lineTo(at.x, at.y + half)
                    lineTo(at.x - half, at.y)
                    close()
                }, tint)
            }
        }
    }
    // The glow is the same drawing, wider and fainter.
    pass(3.4, 2.2, 0.12)
    pass(2.2, 1.6, 0.22)
    pass(1.0, 1.0, 1.0)
}

// MARK: - Cells

/// The sign on top of what the stage draws in this cell, and the words TalkBack reads.
@Composable
private fun Cell(node: GridNode?, side: Double, fever: Boolean, zone: Boolean, modifier: Modifier, open: Boolean, onTap: () -> Unit) {
    Box(modifier.size(side.dp)
        .then(if (!open) Modifier else Modifier.semantics {
            contentDescription = node.spoken(fever)
            if (node != null) {
                role = Role.Button
                onClick { onTap(); true }
            }
        })
        .drawBehind {
            // Stays when the cell has been cleared, so the zone shows how far the purge is.
            if (zone) {
                val inset = 5 * density
                translate(inset, inset) {
                    drawPath(CutCorner.path(androidx.compose.ui.geometry.Size(size.width - 2 * inset, size.height - 2 * inset), (side * 0.14 * density).toFloat()),
                        NeonTheme.danger, style = Stroke(2 * density, pathEffect = PathEffect.dashPathEffect(floatArrayOf(6 * density, 4 * density))))
                }
            }
        }, Alignment.Center) {
        if (node != null) { NodeSign(node, side) }
    }
}

private inline fun DrawScope.translate(x: Float, y: Float, block: DrawScope.() -> Unit) {
    drawContext.transform.translate(x, y)
    block()
    drawContext.transform.translate(-x, -y)
}

private fun GridNode?.spoken(fever: Boolean): String = when {
    this == null -> "Empty cell"
    setOrder != null -> "Daemon set, tap position $setOrder of $setSize"
    fever && type != NodeType.firewallBomb -> "Bonus node"
    else -> when (type) {
        NodeType.standardDaemon -> "Daemon"
        NodeType.armoredDaemon -> if (isBreached) "Armored daemon, breached" else "Armored daemon"
        NodeType.firewallBomb -> "Firewall, do not tap"
        NodeType.dataCache -> "Data cache, bonus"
        NodeType.wormDaemon -> "Worm daemon"
        NodeType.powerUp -> "Power-up pickup"
        NodeType.intrusion -> "Intrusion, tap to clear"
    }
}

/// What a crystal can't say by its shape alone: the order of a set, the kind of a
/// power-up, or the symbols of a glyph set the player bought.
@Composable
private fun NodeSign(node: GridNode, side: Double) {
    val order = node.setOrder; val count = node.setSize
    if (order != null && count != null) {
        Column(verticalArrangement = Arrangement.spacedBy((side * 0.03).dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Words("$order", title(side * 0.34), Color.White, lines = 1, glows = listOf(Glow(Color.Black, 6.0), Glow(Color.Black, 3.0)))
            Row(Modifier, Arrangement.spacedBy((side * 0.03).dp)) {
                for (i in 0 until count) {
                    Spacer(Modifier.size((side * 0.05).dp).drawBehind { drawCircle(Color.White.copy(alpha = if (i < order) 1f else 0.3f)) })
                }
            }
        }
        return
    }
    val set = GlyphSets.equipped
    val mark = when (node.type) {
        NodeType.powerUp -> Glyph.Symbol(when (node.powerKind) {
            PowerUpKind.timeFreeze -> "snowflake"
            PowerUpKind.overclock -> "bolt.fill"
            PowerUpKind.purge -> "wind"
            null -> "sparkles"
        })
        NodeType.intrusion -> set.intrusion
        else -> if (set.id == GlyphSets.classic.id) null else when (node.type) {      // the crystal is the sign
            NodeType.standardDaemon -> set.standard
            NodeType.armoredDaemon -> if (node.isBreached) set.breached else set.armored
            NodeType.firewallBomb -> set.firewall
            NodeType.dataCache -> set.cache
            else -> set.worm
        }
    } ?: return
    GlyphMark(mark, side * 0.24, Color.White, dark = true)
}

/// One sign from a glyph set: an icon, or a character at the same visual size.
@Composable
fun GlyphMark(mark: Glyph, size: Double, color: Color, dark: Boolean = false) {
    val glow = if (dark) Color.Black else color
    when (mark) {
        is Glyph.Symbol -> Box {
            if (dark) { Icon(mark.name, size, Color.Black, glow = 5.0) }
            Icon(mark.name, size, color, glow = if (dark) 0.0 else 4.0)
        }
        is Glyph.Text -> Words(mark.text, body(size * 1.2, FontWeight.Bold), color, lines = 1, glows = listOf(Glow(glow, 8.0), Glow(glow, 4.0)))
    }
}

/// Freeze: the board under ice while the clock stands still.
@Composable
private fun FrostedBoard(modifier: Modifier) {
    val ice = Color(0.6f, 0.92f, 1f)
    Spacer(modifier.drawBehind {
        val sheet = CutCorner.path(size, 18 * density)
        drawPath(sheet, Brush.verticalGradient(listOf(ice.copy(alpha = 0.24f), ice.copy(alpha = 0.08f))))
        drawPath(sheet, ice.copy(alpha = 0.8f), style = Stroke(2 * density))
    })
}

// MARK: - Countdown and game over

/// 3, 2, 1, go, over the core while the clock still waits.
@Composable
private fun Countdown(value: Int, layout: BreachLayout) {
    val calm = LocalCalm.current
    val landed = remember { Animatable(0f) }
    LaunchedEffect(value) {
        landed.snapTo(if (calm) 1f else 0f)
        landed.animateTo(1f, spring(0.6f, 503f))
    }
    val go = value <= 0; val tint = if (go) NeonTheme.gold else NeonTheme.cyan
    Box(Modifier.offset(0.dp, (layout.core.y - 80).dp).fillMaxWidth().height(160.dp).clearAndSetSemantics {}, Alignment.Center) {
        Words(if (go) "BREACH" else "$value", title(if (go) 52 else 104), if (go) tint else NeonTheme.textPrimary,
            Modifier.graphicsLayer {
                clip = false
                scaleX = 1.6f - 0.6f * landed.value; scaleY = scaleX
                alpha = landed.value.coerceIn(0f, 1f)
            }, lines = 1, glows = neonGlow(tint, 18.0))
    }
}

@Composable
private fun GameOver(model: GameModel, mode: TapMode, latest: SessionOutcome?, pays: Double, onReplay: () -> Unit, onExit: () -> Unit) {
    val platform = LocalPlatform.current; val daily = mode == TapMode.daily
    // What it shows must not change while it fades out and the next run begins.
    val run = remember { model.snapshot }
    var kept by remember { mutableStateOf(latest) }
    if (latest != null) { kept = latest }
    val outcome = kept
    Closing(6.0) {
        Words(when (run.gameOverReason) {
            GameOverReason.firewallHit -> "Firewall triggered"
            GameOverReason.ramDepleted -> "Out of RAM"
            GameOverReason.dmzOverrun -> "DMZ overrun"
            else -> "Connection lost"
        }, title(28), NeonTheme.danger, lines = 1, shrink = 0.7)
        FinalScore(run.score)
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            val best = if (outcome?.isHighScore != true) "" else if (daily) "New daily best" else "New high score"
            Words(best, body(16, FontWeight.Bold), NeonTheme.gold, Modifier.weight(1f), lines = 1)
            if (outcome != null && outcome.creditsEarned > 0) {
                IconWords("+${outcome.creditsEarned.grouped} CR", "bitcoinsign.circle.fill", body(16, FontWeight.Bold), NeonTheme.gold)
            }
        }
        if (pays > 1.001) { Words("Modifiers pay ×" + "%.2f".format(java.util.Locale.US, pays), body(13, FontWeight.Bold), NeonTheme.magenta) }
        Row(Modifier.padding(vertical = 16.dp)) {
            RunStat("Seconds", run.elapsed.toInt())
            RunStat("Streak", run.bestCleanStreak)
            RunStat("Fevers", run.feversTriggered)
            val days = outcome?.dailyStreak ?: 0
            if (daily && days > 0) { RunStat("Days", days) }
        }
        NeonCTA("Jack back in", onClick = onReplay)
        Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(10.dp)) {
            val share = outcome?.shareText
            if (daily && share != null) { TerminalButton("Share", NeonTheme.gold, Modifier.weight(1f)) { platform.share(share) } }
            TerminalButton("Menu", NeonTheme.textDim, Modifier.weight(1f), onExit)
        }
    }
}

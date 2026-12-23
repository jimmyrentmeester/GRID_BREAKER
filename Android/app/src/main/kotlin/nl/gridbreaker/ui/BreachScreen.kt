package nl.gridbreaker.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.*
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import nl.gridbreaker.core.*
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private val layerNames = listOf("OUTER MESH", "COLD STORAGE", "ORACLE", "WARDEN")

/// Where the buttons of a training's closing screen lead.
class AfterTraining(val play: () -> Unit, val cyberdeck: () -> Unit, val loadout: () -> Unit)

/// The BREACH screen: the stage with a thin layer of words on top. A run, the training
/// or a campaign job, whatever the model was made for. `onGuide`: the tip on the recap was
/// followed. `onEquip`: the player puts on a look that the run just earned.
@Composable
fun BreachScreen(model: BreachModel, onExit: () -> Unit, afterTraining: AfterTraining? = null, onGuide: (GuideStep) -> Unit = {},
    onEquip: (LoadoutItem) -> Unit = {}) {
    val active = LocalActive.current
    var showCodex by remember { mutableStateOf(false) }

    DisposableEffect(model) {
        AudioEngine.nextRun()
        AudioEngine.play(Sfx.start)
        onDispose { AudioEngine.enterMenu() }
    }
    LaunchedEffect(active) { if (!active && model.stage == BreachModel.Stage.playing) { model.paused = true } }
    OnBack {
        when {
            showCodex -> showCodex = false
            model.paused -> model.paused = false
            model.stage == BreachModel.Stage.over || model.stage == BreachModel.Stage.trained -> onExit()
            else -> model.paused = true
        }
    }

    FullScreen { size, safeTop, safeBottom ->
        // The lesson text needs room above the core.
        val teaching = model.lesson != null
        val layout = remember(size, safeTop, safeBottom, teaching) {
            BreachLayout(size, safeTop + if (teaching) 78 * BreachLayout.textScale(size) else 0.0, safeBottom)
        }
        BreachStage(model, layout, model.paused || !active)
        FloatingTexts(model.texts, size.width, model::drop)
        if (model.stage == BreachModel.Stage.playing) {
            CompositionLocalProvider(LocalRunText provides layout.textScale) { Hud(model, layout, safeTop, onExit) }
        }
        Box(Modifier.padding(top = max(20.0, safeTop).dp, bottom = max(20.0, safeBottom).dp)) {
            PlayCanvas {
                Overlays(model, showCodex, { showCodex = it }, onExit, afterTraining, onGuide, {
                    onEquip(it)
                    model.dress()
                }, Modifier.fillMaxSize())
            }
        }
    }
}

@Composable
private fun Hud(model: BreachModel, layout: BreachLayout, safeTop: Double, onExit: () -> Unit) {
    val lesson = model.lesson; val job = model.job; val daily = model.daily
    if (lesson != null) {
        Box(Modifier.fillMaxWidth().padding(top = max(12.0, safeTop + 2).dp, start = 16.dp, end = 16.dp), Alignment.TopCenter) {
            LessonBanner(model, lesson, if (model.isOpening) model::skipOpening else onExit, Modifier.widthIn(max = 520.dp))
        }
    } else {
        val layer = "LAYER ${model.layer}"
        RunHeader(when {
            job != null -> if (model.isProtocol) "$layer, ${job.corp.label}" else job.corp.label
            daily != null -> "DAILY, $layer"
            else -> layer
        }, job?.name ?: daily?.twist?.title ?: layerNames[(model.layer - 1) % layerNames.size],
            job?.corp?.color ?: if (model.isBoss) NeonTheme.danger else if (daily == null) NeonTheme.cyan else NeonTheme.magenta,
            model.score, { model.paused = true }, layout.headerPlace(),
            // What the job asks for. In PROTOCOL the big number is the score of the run. Short, or a
            // small phone has no room left for the name of the job.
            job?.let { (if (model.isProtocol) "${model.progress.grouped}/" else "of ") + "${it.goal.grouped} ${it.unit}" }) {
            ExploitRow(model.exploits)
        }
    }
    RunMeters({ model.ram }, model.ramSeconds, { model.heat }, model.feverOn, model.tip, layout.meterPlace(), model.spores,
        model.runTip == RunTip.ram || model.runTip == RunTip.low)
}

fun BreachLayout.headerPlace() = Modifier.padding(start = (headerInset + 4).dp, end = headerInset.dp, top = top.dp)
fun BreachLayout.meterPlace() = Modifier.offset((board.minX + 4).dp, (barY - 24 * textScale).dp).width((board.width - 8).dp)

@Composable
private fun Overlays(model: BreachModel, showCodex: Boolean, setCodex: (Boolean) -> Unit, onExit: () -> Unit,
    afterTraining: AfterTraining?, onGuide: (GuideStep) -> Unit, onEquip: (LoadoutItem) -> Unit, modifier: Modifier) {
    val what: Any? = when {
        model.paused -> if (showCodex) "codex" else "pause"
        model.stage == BreachModel.Stage.playing -> null
        else -> model.stage
    }
    Crossfade(what, modifier, tween(if (LocalCalm.current) 0 else 220)) { shown ->
        when (shown) {
            "codex" -> Box(Modifier.sheet(0.94)) { PlayColumn { CodexScreen { setCodex(false) } } }
            "pause" -> RunPause({ model.paused = false }, {
                model.paused = false
                model.restart()
            }.takeIf { model.lesson == null }, { setCodex(true) }, onExit) { PauseDetails(model) }
            BreachModel.Stage.draft -> BreachDraft(model)
            BreachModel.Stage.over -> if (model.job == null || model.isProtocol) { BreachRecap(model, onGuide, onEquip, onExit) }
            BreachModel.Stage.trained -> afterTraining?.let { TrainingDone(it, onExit) }
            else -> {}
        }
    }
}

@Composable
private fun PauseDetails(model: BreachModel) {
    val job = model.job
    if (job != null) { JobSteps(job.steps(model.loadout.defences), job.corp.color) }
    model.daily?.let { JobSteps(it.twist.steps, NeonTheme.magenta) }
    if (model.modifiers.isNotEmpty()) {
        Words("Modifiers: " + model.modifiers.joinToString(", ") { it.label }, body(14, FontWeight.Bold), NeonTheme.magenta)
    }
    for ((exploit, level) in model.exploits) {
        Row(Modifier, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            ExploitChip(exploit, level)
            Fact(exploit.title, if (job == null || model.isProtocol) exploit.detail else exploit.jobDetail, NeonTheme.textPrimary)
        }
    }
    model.weapon?.let { Fact(it.title, it.detail, NeonTheme.gold) }
}

@Composable
private fun Fact(name: String, about: String, color: Color) {
    Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
        Words(name, body(14, FontWeight.Bold), color)
        Words(about, body(13), NeonTheme.textPrimary.copy(alpha = 0.75f))
    }
}

// MARK: - While playing

/// Keeps the words readable when a bright rail of the tunnel passes behind them.
private val shade: List<Glow> get() = listOf(Glow(NeonTheme.background, 10.0), Glow(NeonTheme.background, 4.0))

/// Title, score and pause, the same in every mode. `extra` sits under the title. In the
/// campaign `goal` says what the number counts toward.
@Composable
fun RunHeader(overline: String, title: String, tint: Color, score: Int, onPause: () -> Unit, modifier: Modifier,
    goal: String? = null, extra: @Composable () -> Unit = {}) = Box(modifier) { RunText {
    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp)) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                Words(overline, body(13, FontWeight.SemiBold), NeonTheme.textDim, lines = 1, shrink = 0.6, glows = shade)
                Words(title, title(18), tint, lines = 1, shrink = 0.6, glows = shade)
            }
            Column(Modifier.clearAndSetSemantics { contentDescription = "Score $score ${goal.orEmpty()}" }, horizontalAlignment = Alignment.End) {
                Words(score.grouped, title(31), NeonTheme.textPrimary, lines = 1, glows = shade)
                if (goal != null) { Words(goal, body(13, FontWeight.SemiBold), NeonTheme.textDim, lines = 1, glows = shade) }
            }
            // The pressed area is larger than the button that is seen.
            Pressable(onPause, Modifier.size(40.dp).larger(4.0), label = "Pause") {
                Box(Modifier.padding(4.dp).cutFill(NeonTheme.background.copy(alpha = 0.6f), 8.0), Alignment.Center) {
                    Icon("pause.fill", 15.0, NeonTheme.textPrimary)
                }
            }
        }
        extra()
    }
} }

/// Grows past its place on every side, without pushing anything away.
fun Modifier.larger(by: Double) = layout { measurable, limits ->
    val more = (by * density).roundToInt()
    val inside = measurable.measure(androidx.compose.ui.unit.Constraints.fixed(limits.maxWidth + 2 * more, limits.maxHeight + 2 * more))
    layout(limits.maxWidth, limits.maxHeight) { inside.place(-more, -more) }
}

@Composable
private fun ExploitRow(exploits: List<Pair<BreachExploit, Int>>) {
    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
        for (row in exploits.chunked(3)) {
            Row(Modifier, Arrangement.spacedBy(5.dp)) { for ((exploit, level) in row) { ExploitChip(exploit, level) } }
        }
    }
}

@Composable
private fun ExploitChip(exploit: BreachExploit, level: Int) {
    Box(Modifier.size(27.dp).cutFill(NeonTheme.cyan.copy(alpha = 0.14f), 6.0)
        .clearAndSetSemantics { contentDescription = "${exploit.title}, level $level" }, Alignment.Center) {
        Icon(exploit.symbol, 12.0, NeonTheme.cyan)
        if (level > 1) {
            Words("$level", body(10, FontWeight.ExtraBold), NeonTheme.gold, Modifier.align(Alignment.BottomEnd).padding(end = 2.dp))
        }
    }
}

/// RAM and heat, right above the grid where the eye already is. While Fever runs (`hot`),
/// the thin bar counts down instead of up. QUARANTINE has no Fever: its thin bar counts `spores`,
/// and must not look like the other one. `spot`: the tip is about the RAM bar, so draw the eye to it.
@Composable
fun RunMeters(ram: () -> Double, seconds: Int, heat: () -> Double, hot: Boolean, tip: String, modifier: Modifier, spores: Int? = null,
    spot: Boolean = false) = Box(modifier) { RunText {
    val level by remember(ram) { derivedStateOf { ram().let { if (it < 0.25) 0 else if (it < 0.5) 1 else 2 } } }
    val tint = when (level) { 0 -> NeonTheme.danger; 1 -> NeonTheme.gold; else -> NeonTheme.cyan }
    // Once two thirds of the spores are there, their number matters more than any tip.
    val count = spores?.takeIf { tip.isEmpty() || it * 3 >= JobRule.sporeLimit * 2 }?.let { "Infected: $it of ${JobRule.sporeLimit}" }
    Column(Modifier.clearAndSetSemantics {
        contentDescription = "RAM $seconds seconds. $tip ${spores?.let { "$it of ${JobRule.sporeLimit} spores" }.orEmpty()}".trim()
    }, Arrangement.spacedBy(4.dp)) {
        Row(Modifier.fillMaxWidth().height(18.dp), Arrangement.spacedBy(8.dp), Alignment.Bottom) {
            Words(count ?: tip, body(13, if (count == null) FontWeight.SemiBold else FontWeight.Bold),
                if (count == null) NeonTheme.textPrimary else blend(NeonTheme.danger, Color.White, 0.4), Modifier.weight(1f), lines = 1,
                shrink = 0.8, glows = shade)
            Words("${seconds}s", title(16), tint, lines = 1, glows = shade)
        }
        Box {
            SlantBar(tint, Modifier.fillMaxWidth().height(10.dp), ram, Color.White.copy(alpha = 0.09f), 7.0)
            if (spot) { SpotFrame(Modifier.matchParentSize().larger(5.0)) }
        }
        if (spores == null) {
            SlantBar(NeonTheme.gold, Modifier.fillMaxWidth().height(4.dp), heat, Color.White.copy(alpha = 0.07f), if (hot) 6.0 else 0.0)
        } else {
            val glow = if (spores * 4 >= JobRule.sporeLimit * 3) 6.0 else 0.0
            Row(Modifier.fillMaxWidth().height(4.dp), Arrangement.spacedBy(3.dp)) {
                for (i in 0 until JobRule.sporeLimit) {
                    SlantBar(NeonTheme.danger, Modifier.weight(1f).height(4.dp), { if (i < spores) 1.0 else 0.0 },
                        Color.White.copy(alpha = 0.12f), glow)
                }
            }
        }
    }
} }

/// A frame that breathes around what a tip is about.
@Composable
private fun SpotFrame(modifier: Modifier) {
    val light = remember { Animatable(1f) }; val calm = LocalCalm.current
    LaunchedEffect(calm) {
        if (!calm) { light.animateTo(0.3f, infiniteRepeatable(tween(450, easing = FastOutSlowInEasing), RepeatMode.Reverse)) }
    }
    Spacer(modifier.graphicsLayer {
        clip = false
        alpha = light.value
    }.drawBehind {
        val frame = CutCorner.path(size, 6 * density)
        glowAround(frame, NeonTheme.gold.copy(alpha = 0.6f), 6.0 * density)
        drawPath(frame, NeonTheme.gold, style = androidx.compose.ui.graphics.drawscope.Stroke(2 * density))
    })
}

/// Words that burst out of the action. Each animates once on its own and is dropped.
@Composable
fun FloatingTexts(texts: List<FloatingText>, width: Double, drop: (FloatingText) -> Unit) {
    for (text in texts) { key(text.id) { FloatingWord(text, width, drop) } }
}

@Composable
private fun FloatingWord(text: FloatingText, width: Double, drop: (FloatingText) -> Unit) {
    val calm = LocalCalm.current
    val landing = remember { Animatable(if (calm) 1f else text.landing.toFloat()) }
    val gone = remember { Animatable(0f) }
    LaunchedEffect(Unit) { landing.animateTo(1f, spring(0.55f, 815f)) }
    LaunchedEffect(Unit) {
        gone.animateTo(1f, tween((text.life * 550).toInt(), (text.life * 420).toInt(), CubicBezierEasing(0.42f, 0f, 1f, 1f)))
        drop(text)
    }
    // Half its width (the font is monospaced) and a margin, so a long word stays on screen.
    // The extra room is for the moment it lands, when it is drawn larger.
    val half = min(width / 2, max(70.0, text.text.length * text.size * 0.31 * text.landing + 8))
    val x = min(max(half, text.x), width - half)
    Words(text.text, title(text.size), blend(text.color, Color.White, 0.4), Modifier
        .layout { measurable, _ ->
            val word = measurable.measure(androidx.compose.ui.unit.Constraints())
            layout(0, 0) { word.place((x * density).toInt() - word.width / 2, (text.y * density).toInt() - word.height / 2) }
        }
        .graphicsLayer {
            clip = false
            scaleX = landing.value; scaleY = landing.value
            alpha = 1 - gone.value
            translationY = if (calm) 0f else (-gone.value * text.rise * density).toFloat()
        }
        .clearAndSetSemantics {}, lines = 1,
        glows = listOf(Glow(text.color, 14.0), Glow(Color.Black.copy(alpha = 0.8f), 6.0), Glow(Color.Black, 2.0)))
}

// MARK: - Training

@Composable
private fun LessonBanner(model: BreachModel, lesson: Int, onSkip: () -> Unit, modifier: Modifier) = Box(modifier) { RunText {
    val info = model.lessons[lesson]; val done = model.lessonDone
    val note = model.lessonNote
    Column(Modifier.neonPanel(if (done) NeonTheme.gold else NeonTheme.cyan, lit = done).padding(16.dp, 12.dp), Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Words(if (done) "Got it" else info.title, title(22), if (done) NeonTheme.gold else NeonTheme.textPrimary,
                Modifier.weight(1f), lines = 1, shrink = 0.7)
            Pressable(onSkip, Modifier.widthIn(min = 44.dp).heightIn(min = 32.dp)) {
                Words("Skip", body(14, FontWeight.SemiBold), NeonTheme.textDim, Modifier.wrapContentSize(), lines = 1)
            }
        }
        Words(note.ifEmpty { info.prompt }, body(14), if (note.isEmpty()) NeonTheme.textPrimary else NeonTheme.gold, lines = 3, shrink = 0.85)
        Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "Lesson ${lesson + 1} of ${model.lessons.size}" },
            Arrangement.spacedBy(5.dp)) {
            for (i in model.lessons.indices) {
                val tint = if (i < lesson || i == lesson && done) NeonTheme.gold else if (i == lesson) NeonTheme.cyan else Color.White.copy(alpha = 0.14f)
                SlantBar(tint, Modifier.weight(1f).height(5.dp))
            }
        }
    }
} }

/// A closing screen: its words stand at the bottom, over a darkened stage.
@Composable
fun Closing(spacing: Double, content: @Composable ColumnScope.() -> Unit) {
    Box(Modifier.fillMaxSize().scrim(), Alignment.BottomCenter) {
        Column(Modifier.widthIn(max = 520.dp).padding(horizontal = 24.dp), Arrangement.spacedBy(spacing.dp), content = content)
    }
}

@Composable
private fun TrainingDone(after: AfterTraining, onExit: () -> Unit) = Closing(14.0) {
    Words("You're in", title(44), NeonTheme.textPrimary, lines = 1, glows = listOf(Glow(NeonTheme.cyan, 18.0)))
    Words("Every core you breach gives you a new exploit. Runs pay Credits, which buy permanent upgrades.", body(15),
        NeonTheme.textPrimary.copy(alpha = 0.85f), Modifier.padding(bottom = 6.dp))
    NeonCTA("Jack in", onClick = after.play)
    Row(Modifier, Arrangement.spacedBy(10.dp)) {
        TerminalButton("Cyberdeck", NeonTheme.gold, Modifier.weight(1f), after.cyberdeck)
        TerminalButton("Loadout", NeonTheme.gold, Modifier.weight(1f), after.loadout)
    }
    TerminalButton("Menu", NeonTheme.textDim, Modifier.fillMaxWidth(), onExit)
}

// MARK: - Draft

@Composable
private fun BreachDraft(model: BreachModel) {
    // Kept while the screen fades out, when the model has already moved on.
    val layer = remember { model.layer }; val draft = remember { model.draft }
    val job = remember { model.job.takeIf { model.isProtocol } }; val next = remember { model.upcoming }
    /// The draft that ends the opening.
    val first = remember { model.isOpening && model.lesson != null }
    Closing(10.0) {
        Words(when {
            first -> "Core broken"
            job == null -> "Layer $layer breached"
            job.isBoss -> "${job.name} is down"
            else -> "${job.name} done"
        }, title(30), NeonTheme.textPrimary, lines = 1, shrink = 0.7)
        if (job?.isBoss == true) {
            Words("You took ${job.corp.weapon.title}. ${job.corp.weapon.detail}", body(14, FontWeight.Bold), NeonTheme.gold)
        }
        Words(if (first) "Every core gives you an exploit: an upgrade for the rest of the run. Pick one, then the real run starts."
            else if (draft.isEmpty()) "Every exploit is maxed out" else "Install one exploit", body(15),
            if (first) NeonTheme.textPrimary.copy(alpha = 0.85f) else NeonTheme.textDim, Modifier.padding(bottom = 6.dp))
        draft.forEachIndexed { index, exploit ->
            val rise = remember { Animatable(1f) }
            LaunchedEffect(Unit) {
                kotlinx.coroutines.delay(index * 70L)
                rise.animateTo(0f, spring(0.72f, 273f))
            }
            val owned = remember { model.level(exploit) }
            Pressable({ model.pick(index) }, Modifier.graphicsLayer {
                translationY = rise.value * 46 * density
                alpha = 1 - rise.value.coerceIn(0f, 1f)
            }) { ExploitCard(exploit, owned) }
        }
        if (draft.isEmpty()) { NeonCTA("Dive deeper") { model.pick(0) } }
        if (next != null) { NextJob(next) }
    }
}

/// PROTOCOL: what the exploit you are about to pick has to be good for.
@Composable
private fun NextJob(turn: ProtocolRun.Turn) {
    val job = turn.job
    Column(Modifier.fillMaxWidth().padding(top = 8.dp).semantics(true) {}, Arrangement.spacedBy(3.dp)) {
        Words(if (job.isBoss) "Next: ${job.name}, boss of ${job.corp.label}" else "Next: ${job.name}", body(15, FontWeight.Bold), job.corp.color)
        Words("${job.verb} ${job.detail}", body(13), NeonTheme.textPrimary.copy(alpha = 0.85f))
        if (turn.defences.isNotEmpty()) {
            Words("Online: " + BossDefence.entries.filter { it in turn.defences }.joinToString(", ") { it.title },
                body(13, FontWeight.SemiBold), NeonTheme.danger)
        }
    }
}

@Composable
fun ExploitCard(exploit: BreachExploit, owned: Int, inJob: Boolean = false) {
    val detail = if (inJob) exploit.jobDetail else exploit.detail
    Row(Modifier.fillMaxWidth().neonPanel(cut = 14.0).padding(16.dp)
        .clearAndSetSemantics { contentDescription = "${exploit.title}. $detail Level ${owned + 1} of ${exploit.maxLevel}." },
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Box(Modifier.width(42.dp), Alignment.Center) { Icon(exploit.symbol, 25.0, NeonTheme.cyan, glow = 8.0) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Words(exploit.title, title(19), NeonTheme.textPrimary)
            Words(detail, body(14), NeonTheme.textPrimary.copy(alpha = 0.75f))
        }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            for (i in 0 until exploit.maxLevel) {
                val tint = if (i < owned) NeonTheme.gold else if (i == owned) NeonTheme.cyan else Color.White.copy(alpha = 0.16f)
                Spacer(Modifier.size(9.dp).drawBehind { drawRect(tint) })
            }
        }
    }
}

// MARK: - Pause and recap

@Composable
fun RunPause(onResume: () -> Unit, onRestart: (() -> Unit)?, onCodex: () -> Unit, onExit: () -> Unit,
    details: @Composable ColumnScope.() -> Unit = {}) {
    Box(Modifier.fillMaxSize().sheet(0.86), Alignment.Center) {
        Column(Modifier.widthIn(max = 520.dp).padding(horizontal = 24.dp), Arrangement.spacedBy(14.dp)) {
            Words("Paused", title(44), NeonTheme.textPrimary, lines = 1, glows = listOf(Glow(NeonTheme.cyan, 16.0)))
            // A long run collects more exploits than a small screen has room for.
            Scrolling(Modifier.weight(1f, fill = false), 14.0, content = details)
            NeonCTA("Resume", Modifier.padding(top = 8.dp), onClick = onResume)
            Row(Modifier, Arrangement.spacedBy(10.dp)) {
                if (onRestart != null) { TerminalButton("Restart", NeonTheme.cyan, Modifier.weight(1f), onRestart) }
                TerminalButton("Codex", NeonTheme.cyan, Modifier.weight(1f), onCodex)
                TerminalButton("Quit", NeonTheme.magenta, Modifier.weight(1f), onExit)
            }
        }
    }
}

/// The score of a finished run, as large as it fits.
@Composable
fun FinalScore(score: Int) = Words(score.grouped, title(74), NeonTheme.textPrimary, lines = 1, shrink = 0.5,
    glows = listOf(Glow(NeonTheme.cyan, 20.0)))

@Composable
private fun BreachRecap(model: BreachModel, onGuide: (GuideStep) -> Unit, onEquip: (LoadoutItem) -> Unit, onExit: () -> Unit) {
    // What it shows must not change while it fades out and the next run begins.
    val layer = remember { model.layer }; val stats = remember { model.stats }; val outcome = remember { model.outcome }
    val score = remember { model.snapshot.score }; val job = remember { model.job }
    val platform = LocalPlatform.current
    Closing(6.0) {
        Words("Out of RAM", title(28), NeonTheme.danger)
        if (job != null) { Words("Stopped at ${job.name}", body(15, FontWeight.SemiBold), job.corp.color) }
        FinalScore(score)
        if (outcome != null) {
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                Words(if (!outcome.isBest) "Best ${outcome.best.grouped}" else if (model.daily == null) "New best run" else "New daily best",
                    body(16, FontWeight.Bold), if (outcome.isBest) NeonTheme.gold else NeonTheme.textDim, lines = 1)
                IconWords("+${outcome.creditsEarned.grouped} CR", "bitcoinsign.circle.fill", body(16, FontWeight.Bold), NeonTheme.gold)
            }
            if (outcome.multiplier > 1) {
                Words("Modifiers pay ×" + "%.2f".format(java.util.Locale.US, outcome.multiplier), body(13, FontWeight.Bold), NeonTheme.magenta)
            }
        }
        Row(Modifier.padding(top = 16.dp, bottom = 10.dp)) {
            RunStat("Layer", layer)
            RunStat("Longest", stats.bestChain)
            val days = outcome?.days
            if (days != null) { RunStat("Days", days) } else { RunStat("Circuits", stats.circuits) }
            RunStat("Clutches", stats.clutches)
        }
        // A run that earns a lot asks for more room than a small phone has. The buttons always stay.
        if (outcome != null) { Scrolling(Modifier.weight(1f, fill = false)) { Earned(outcome, onGuide, onEquip) } }
        NeonCTA("Jack back in") { model.restart() }
        Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(10.dp)) {
            val share = outcome?.share
            if (share != null) { TerminalButton("Share", NeonTheme.gold, Modifier.weight(1f)) { platform.share(share) } }
            TerminalButton("Menu", NeonTheme.textDim, Modifier.weight(1f), onExit)
        }
    }
}

/// What the run earned, or else a newcomer's next step, or else what a deeper run brings.
@Composable
private fun Earned(outcome: BreachOutcome, onGuide: (GuideStep) -> Unit, onEquip: (LoadoutItem) -> Unit) {
    val step = outcome.guide; val next = outcome.next
    Column(Modifier.padding(bottom = 10.dp), Arrangement.spacedBy(6.dp)) {
        if (outcome.charges.isNotEmpty()) { ChargesRow(outcome.charges) }
        if (outcome.unlocked.isNotEmpty()) { UnlockedLooks(outcome.unlocked, onEquip) }
        else if (step != null) { GuideRow(step) { onGuide(step) } }
        else if (next != null && outcome.charges.isEmpty()) { NextLookRow(next) }
    }
}

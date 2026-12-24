package nl.gridbreaker.ui

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import nl.gridbreaker.core.*
import kotlin.math.floor
import kotlin.math.roundToInt

/// Where in the campaign you are.
sealed interface CampaignPage {
    data object Map : CampaignPage
    data class Building(val corp: Corp) : CampaignPage
    data class Briefing(val job: TakedownJob) : CampaignPage
    data class Fight(val job: TakedownJob) : CampaignPage
    data class Result(val result: JobResult, val reward: Reward) : CampaignPage
}

/// What a finished job brought.
data class Reward(val isFirst: Boolean, val credits: Int, val offer: List<BreachExploit>,
    /// What it earned for the Loadout, and what it put on the rap sheet.
    val looks: List<LoadoutItem> = emptyList(), val charges: List<Charge> = emptyList())

/// TAKEDOWN from map to result. Behind every menu page the bosses float on the stage;
/// the pages only leave room for them.
@Composable
fun CampaignScreen(store: GameStore, onBack: () -> Unit, start: CampaignPage = CampaignPage.Map) {
    var page by remember { mutableStateOf(start) }
    var fullAlert by remember { mutableStateOf(false) }
    /// The job whose defence still has to go dark on the corp page.
    var fallen by remember { mutableStateOf<TakedownJob?>(null) }
    val spots = remember { Spots() }
    spots.density = LocalDensity.current.density

    fun tap() = AudioEngine.play(Sfx.uiTap)
    fun brief(job: TakedownJob) {
        fullAlert = false
        page = CampaignPage.Briefing(job)
    }
    fun fight(job: TakedownJob) {
        store.startJob()
        if (job.isBoss) { AudioEngine.play(Sfx.warden) }
        page = CampaignPage.Fight(job)
    }
    fun finish(job: TakedownJob, run: BreachSnapshot, seconds: Double) {
        if (page != CampaignPage.Fight(job)) { return }
        val won = run.phase == BreachPhase.won
        val result = JobResult(job, fullAlert && job.isBoss, won, run.stats.cuts, seconds, if (won) 1.0 else 1 - run.coreFraction)
        val paid = store.recordJob(result); val charges = RapDesk.close()
        val fresh = paid.first && !job.isBoss
        if (fresh) { fallen = job }
        if (paid.first && job.isBoss) { AudioEngine.play(Sfx.record) }
        page = CampaignPage.Result(result, Reward(paid.first, paid.credits, if (fresh) store.campaign.offer(job) else emptyList(),
            grantPrestige(store), charges))
    }

    val here = page
    val corp = when (here) {
        CampaignPage.Map -> null
        is CampaignPage.Building -> here.corp
        is CampaignPage.Briefing -> here.job.corp
        is CampaignPage.Fight -> here.job.corp
        is CampaignPage.Result -> here.result.job.corp
    }
    if (here !is CampaignPage.Fight) {
        NeonBackdrop(0.31, false, here, corp) { spots.on(page) }
        OnBack {
            tap()
            when (here) {
                is CampaignPage.Building -> page = CampaignPage.Map
                is CampaignPage.Briefing -> page = CampaignPage.Building(here.job.corp)
                // The exploit on offer is only given once.
                is CampaignPage.Result -> if (here.reward.offer.isEmpty()) { page = CampaignPage.Building(here.result.job.corp) }
                else -> onBack()
            }
        }
        // Behind the text pages, and over the full width: the column of text is narrower on a tablet.
        if (here is CampaignPage.Briefing || here is CampaignPage.Result) { Spacer(Modifier.fillMaxSize().scrim()) }
    }
    Crossfade(here, Modifier.fillMaxSize(), tween(if (LocalCalm.current) 0 else 250)) { shown ->
        CompositionLocalProvider(LocalPage provides SpotsOnPage(spots, shown)) {
            when (shown) {
                CampaignPage.Map -> MenuColumn { CampaignMap(store.campaign, {
                    tap()
                    page = CampaignPage.Building(it)
                }, onBack) }
                is CampaignPage.Building -> MenuColumn { CorpPage(shown.corp, store.campaign, fallen, { fallen = null }, {
                    tap()
                    brief(it)
                }) {
                    tap()
                    page = CampaignPage.Map
                } }
                is CampaignPage.Briefing -> MenuColumn { BriefingPage(shown.job, store.campaign, fullAlert, { fullAlert = it }, {
                    tap()
                    store.carry(it)
                }, { fight(shown.job) }) {
                    tap()
                    page = CampaignPage.Building(shown.job.corp)
                } }
                is CampaignPage.Fight -> {
                    val job = shown.job
                    val model = remember {
                        BreachModel.job(job, store.campaign.loadout(job, fullAlert), store.breachSeenKinds, store::meetBreachKind,
                            store.campaign.taught, store::teach) { run, seconds -> finish(job, run, seconds) }
                    }
                    BreachScreen(model, { page = CampaignPage.Briefing(job) })
                }
                is CampaignPage.Result -> MenuColumn {
                    val job = shown.result.job; val won = shown.result.won
                    ResultPage(shown.result, shown.reward, store.campaign, { it.equip(store) }, {
                        AudioEngine.play(Sfx.install)
                        store.keepLoot(it, job.corp)
                        page = CampaignPage.Building(job.corp)
                    }, {
                        tap()
                        if (!won) { fight(job) } else { page = if (job.isBoss) CampaignPage.Map else CampaignPage.Building(job.corp) }
                    }) {
                        tap()
                        if (won) { brief(job) } else { page = CampaignPage.Building(job.corp) }
                    }
                }
            }
        }
    }
}

/// A page of the campaign between the notch and the bottom of the screen.
@Composable
private fun MenuColumn(content: @Composable ColumnScope.() -> Unit) = SafeColumn {
    Column(Modifier.fillMaxSize().padding(20.dp, 12.dp), Arrangement.spacedBy(10.dp), content = content)
}

// MARK: - The stage behind the pages

/// Which bosses, pieces and looks the pages want on the stage, and where.
class Spots {
    var density = 1f
    private val places = mutableMapOf<Any, Pair<Any, StageProp>>()

    fun put(key: Any, page: Any, prop: StageProp) { places[key] = page to prop }
    fun drop(key: Any) { places.remove(key) }
    /// Only the page you are going to: its bosses appear by themselves.
    fun on(page: Any): List<StageProp> = places.values.filter { it.first == page }.map { it.second }
}

class SpotsOnPage(val spots: Spots, val page: Any)
val LocalPage = compositionLocalOf<SpotsOnPage> { error("No spots here") }

/// An empty square the stage fills with a boss, a piece or a look.
@Composable
fun Spot(id: String, kind: StageProp.Kind, side: Double, modifier: Modifier = Modifier, alpha: Double = 1.0) {
    if (LocalProbe.current) {
        Spacer(modifier.size(side.dp))
        return
    }
    val place = LocalPage.current; val key = remember { Any() }
    var at by remember { mutableStateOf<Area?>(null) }
    at?.let { frame -> SideEffect { place.spots.put(key, place.page, StageProp(id, kind, frame, alpha)) } }
    DisposableEffect(key) { onDispose { place.spots.drop(key) } }
    Spacer(modifier.size(side.dp).onGloballyPositioned {
        val corner = it.positionInRoot(); val unit = place.spots.density.toDouble()
        at = Area(corner.x / unit, corner.y / unit, it.size.width / unit, it.size.height / unit)
    })
}

/// The piece that stands for the rule.
private val TakedownJob.icon: StageProp.Kind get() {
    val colors = BreachScene.Colors.equipped()
    fun piece(kind: BreachKind, tint: Tint) = StageProp.Kind.Piece(kind, tint)
    return when (rule) {
        TakedownJob.Rule.courier -> piece(BreachKind.cache, BreachScene.Colors.packet)
        TakedownJob.Rule.tumbler -> piece(BreachKind.armored, colors.armored)
        TakedownJob.Rule.lights -> piece(BreachKind.daemon, colors.primary)
        TakedownJob.Rule.infection, TakedownJob.Rule.tripwire -> piece(BreachKind.firewall, BreachScene.Colors.danger)
        TakedownJob.Rule.dark -> piece(BreachKind.daemon, Tint(0.35, 0.45, 0.60))
        TakedownJob.Rule.brood -> piece(BreachKind.worm, colors.worm)
        TakedownJob.Rule.pattern -> piece(BreachKind.key, Corp.aurum.tint)
        TakedownJob.Rule.interest -> piece(BreachKind.bar, Corp.aurum.tint)
        TakedownJob.Rule.thaw -> piece(BreachKind.ice, Corp.kryos.tint)
        TakedownJob.Rule.drift -> piece(BreachKind.daemon, Corp.kryos.tint)
        TakedownJob.Rule.snap -> piece(BreachKind.cache, Corp.kryos.tint)
        else -> StageProp.Kind.Boss(corp, 0.0, emptyList())
    }
}

/// A card that is glass on the right and open on the left, where its boss or piece floats.
private fun Modifier.openPanel(tint: Color, open: Double, cut: Double = 14.0) = drawBehind {
    val card = CutCorner.path(size, (cut * density).toFloat()); val dark = NeonTheme.background; val gap = (open * density).toFloat()
    clipPath(card) {
        drawRect(Brush.horizontalGradient(listOf(dark.copy(alpha = 0f), dark.copy(alpha = 0.8f)), 0f, gap), size = Size(gap, size.height))
        drawRect(dark.copy(alpha = 0.8f), Offset(gap, 0f), Size(size.width - gap, size.height))
        drawRect(tint.copy(alpha = 0.8f), size = Size(3 * density, size.height))
        drawPath(card, tint.copy(alpha = 0.35f), style = Stroke(density))
    }
}

private val shade: List<Glow> get() = listOf(Glow(NeonTheme.background, 8.0), Glow(NeonTheme.background, 4.0))

@Composable
private fun Stars(count: Int, size: Double = 14.0) {
    Row(Modifier.clearAndSetSemantics { contentDescription = "$count of 3 stars" }, Arrangement.spacedBy(2.dp)) {
        for (i in 0 until 3) { Icon("star.fill", size, if (i < count) NeonTheme.gold else Color.White.copy(alpha = 0.18f)) }
    }
}

// MARK: - Map

@Composable
private fun ColumnScope.CampaignMap(save: TakedownSave, onPick: (Corp) -> Unit, onBack: () -> Unit) {
    val most = TakedownJob.all.size * 3
    ScreenHeader("Campaign") {
        IconWords("${save.totalStars}/$most", "star.fill", body(16, FontWeight.Bold), NeonTheme.gold,
            Modifier.clearAndSetSemantics { contentDescription = "${save.totalStars} of $most stars" })
    }
    Scrolling(Modifier.weight(1f), 10.0) {
        Words(if (Corp.entries.all { save.isDone(it.boss) }) "All four are down. The grid is yours. They will be on full alert if you go back."
            else "Four megacorps own the grid. Break them in any order and keep what you steal.", body(14),
            NeonTheme.textPrimary.copy(alpha = 0.85f), Modifier.padding(bottom = 4.dp), glows = shade)
        for (corp in Corp.entries) { Pressable({ onPick(corp) }) { CorpRow(corp, save) } }
        if (save.weapons.isNotEmpty()) {
            Words("Stolen: " + save.weapons.joinToString(", ") { it.title }, body(13, FontWeight.SemiBold), NeonTheme.gold, glows = shade)
        }
    }
    TerminalButton("Back", NeonTheme.textDim, Modifier.fillMaxWidth(), onBack)
}

@Composable
private fun CorpRow(corp: Corp, save: TakedownSave) {
    val down = save.isDone(corp.boss); val stars = TakedownJob.all.filter { it.corp == corp }.sumOf(save::stars)
    val state = if (down) "${corp.boss.name} is down" else "Guarded by ${corp.boss.name}"
    Row(Modifier.fillMaxWidth().openPanel(corp.color, 110.0, 16.0).padding(start = 10.dp, end = 14.dp, top = 10.dp, bottom = 10.dp)
        .clearAndSetSemantics { contentDescription = "${corp.label}, ${corp.trade}. $state. $stars of 12 stars." },
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Spot(corp.id, StageProp.Kind.Boss(corp, if (down) 0.9 else 0.0, emptyList()), 88.0, alpha = if (down) 0.75 else 1.0)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Words(corp.trade, body(13, FontWeight.SemiBold), corp.color, lines = 1, shrink = 0.7)
            Words(corp.label, title(24), NeonTheme.textPrimary, lines = 1, shrink = 0.7)
            Words(state, body(13), NeonTheme.textPrimary.copy(alpha = 0.75f), lines = 1, shrink = 0.7)
        }
        IconWords("$stars/12", "star.fill", body(13, FontWeight.Bold), if (stars > 0) NeonTheme.gold else NeonTheme.textDim)
    }
}

// MARK: - One corp

/// `fallen` has just been finished: its defence is still up when the page opens, and then goes out.
@Composable
private fun ColumnScope.CorpPage(corp: Corp, save: TakedownSave, fallen: TakedownJob?, onFallen: () -> Unit, onPick: (TakedownJob) -> Unit,
    onBack: () -> Unit) {
    val boss = corp.boss; val down = save.isDone(boss); val up = save.defences(corp).size
    LaunchedEffect(corp) {
        if (fallen?.corp != corp) { return@LaunchedEffect }
        delay(900)
        AudioEngine.play(Sfx.crack)
        AudioEngine.play(Sfx.coreHit)
        Haptics.success()
        onFallen()
    }
    FirstThatFits(listOf(190.0, 130.0, 110.0), Modifier.weight(1f), Alignment.CenterVertically) { spot ->
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            Spot("boss", StageProp.Kind.Boss(corp, if (down) 0.8 else 0.28 * (3 - up) / 3, corp.jobs.map { !save.isDone(it) || it == fallen }),
                spot, Modifier.padding(vertical = (spot * 0.12).dp))
            Words(boss.name, title(38), NeonTheme.textPrimary, Modifier.semantics { heading() }, lines = 1, shrink = 0.7, glows = listOf(Glow(corp.color, 16.0)))
            Words(if (down) "Beaten. Come back for the stars you missed." else corp.line, body(14), NeonTheme.textPrimary.copy(alpha = 0.85f),
                Modifier.padding(bottom = 6.dp), align = TextAlign.Center, glows = shade)
            for (job in corp.jobs) { Pressable({ onPick(job) }) { JobRow(job, save) } }
        }
    }
    NeonCTA("Attack ${boss.name}", detail = if (up == 0) "Defences down" else "$up defence${if (up == 1) "" else "s"} up", tint = corp.color) { onPick(boss) }
    TerminalButton("All corps", NeonTheme.textDim, Modifier.fillMaxWidth(), onBack)
}

@Composable
private fun JobRow(job: TakedownJob, save: TakedownSave) {
    val done = save.isDone(job); val defence = job.defence?.title.orEmpty()
    Row(Modifier.fillMaxWidth().openPanel(job.corp.color, 56.0).padding(start = 8.dp, end = 14.dp, top = 7.dp, bottom = 7.dp)
        .clearAndSetSemantics { contentDescription = "${job.name}. ${if (done) "Done" else "Takes away: $defence"}. ${save.stars(job)} of 3 stars." },
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Spot("job${job.id}", job.icon, 46.0, alpha = if (done) 0.4 else 1.0)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Words(job.name, title(18), NeonTheme.textPrimary, lines = 1, shrink = 0.7)
            Words(defence, body(13, FontWeight.SemiBold), if (done) NeonTheme.textDim else NeonTheme.danger, lines = 1, shrink = 0.7, struck = done)
        }
        Stars(save.stars(job))
    }
}

// MARK: - Briefing

/// A boss has too much to tell for one page, so it is told in parts.
private enum class Part(val title: String) { how("How to"), defences("Defences"), weapon("Weapon") }

/// `alone` makes room for the chosen part only, for when the longest one does not fit.
private data class Room(val example: Double, val alone: Boolean = false)
private val rooms = listOf(Room(330.0), Room(270.0), Room(215.0), Room(165.0), Room(165.0, true), Room(130.0, true))

@Composable
private fun ColumnScope.BriefingPage(job: TakedownJob, save: TakedownSave, fullAlert: Boolean, setAlert: (Boolean) -> Unit,
    onCarry: (StolenWeapon?) -> Unit, onStart: () -> Unit, onBack: () -> Unit) {
    var part by remember { mutableStateOf(Part.how) }
    val up = save.loadout(job, fullAlert).defences
    val parts = Part.entries.filter { it == Part.how || it == Part.defences && job.isBoss || it == Part.weapon && save.weapons.isNotEmpty() }
    // One example for whatever room the page finds, so that it does not start over.
    val example = remember(job) { BreachModel.example(job) }

    FirstThatFits(rooms, Modifier.weight(1f), Alignment.Bottom) { room ->
        val got = save.stars(job)
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
            JobExample(example, up.isNotEmpty(), job.corp.color, Modifier.padding(bottom = 4.dp).height(room.example.dp))
            Row(Modifier, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) {
                    Words("${job.corp.label} ${if (job.isBoss) "boss" else "job"}", body(14, FontWeight.SemiBold), job.corp.color)
                    Words(job.name, title(32), NeonTheme.textPrimary, Modifier.semantics { heading() }, lines = 1, shrink = 0.6, glows = listOf(Glow(job.corp.color, 16.0)))
                }
                // For a boss you have beaten: every defence back online.
                if (job.isBoss && save.isDone(job)) {
                    Pressable({
                        AudioEngine.play(Sfx.uiTap)
                        setAlert(!fullAlert)
                    }, Modifier.semantics { selected = fullAlert }, label = "Full alert: every defence back online") {
                        NeonTag(if (job.id in save.fullAlert) "Full alert, beaten" else "Full alert", NeonTheme.danger, filled = fullAlert)
                    }
                }
            }
            Words(job.verb, title(18), NeonTheme.textPrimary)
            Row(Modifier.clearAndSetSemantics { contentDescription = "Stars for: finishing, no cuts, and under ${job.par} seconds. You have $got." },
                Arrangement.spacedBy(14.dp)) {
                listOf("Finish", "No cuts", "Under ${job.par}s").forEachIndexed { i, goal ->
                    IconWords(goal, "star.fill", body(13, FontWeight.SemiBold), if (got > i) NeonTheme.gold else NeonTheme.textDim)
                }
            }
            if (parts.size > 1) {
                Row(Modifier, Arrangement.spacedBy(8.dp)) {
                    for (item in parts) {
                        val warns = item == Part.defences && up.isNotEmpty()
                        Pressable({
                            AudioEngine.play(Sfx.uiTap)
                            part = item
                        }, Modifier.semantics { selected = item == part }) {
                            NeonTag(if (warns) "${item.title} ${up.size}" else item.title, if (warns) NeonTheme.danger else job.corp.color, filled = item == part)
                        }
                    }
                }
            }
            // Laid out on top of each other where that fits, so the example keeps its size when you look around.
            Layered(if (room.alone) listOf(part) else parts, part) { item ->
                when (item) {
                    Part.how -> JobSteps(job.steps(up), job.corp.color)
                    Part.defences -> Defences(job, up)
                    Part.weapon -> Weapons(save, onCarry)
                }
            }
        }
    }
    NeonCTA("Jack in", tint = job.corp.color, onClick = onStart)
    TerminalButton("Back", NeonTheme.textDim, Modifier.fillMaxWidth(), onBack)
}

/// As large as the largest of the items, but only the chosen one is there.
@Composable
private fun <T> Layered(items: List<T>, chosen: T, content: @Composable (T) -> Unit) {
    Layout({ for (item in items) { key(item) { Box { content(item) } } } }) { parts, limits ->
        val placed = parts.map { it.measure(limits.copy(minWidth = 0, minHeight = 0)) }
        layout(limits.maxWidth, placed.maxOfOrNull { it.height } ?: 0) { placed.getOrNull(items.indexOf(chosen))?.place(0, 0) }
    }
}

@Composable
private fun Defences(job: TakedownJob, up: Set<BossDefence>) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        for (source in job.corp.jobs) {
            val defence = source.defence ?: continue
            val on = defence in up; val tint = if (on) NeonTheme.danger else NeonTheme.textDim
            Row(Modifier.semantics(true) {}, Arrangement.spacedBy(8.dp)) {
                Box(Modifier.width(20.dp).padding(top = 1.dp)) { Icon(if (on) "shield.fill" else "shield.slash", 12.0, tint) }
                Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                    Words(defence.title, body(13, FontWeight.Bold), tint, lines = 1, struck = !on)
                    Words(if (on) defence.effect else defence.offline(job.name), body(13), NeonTheme.textPrimary.copy(alpha = if (on) 0.85f else 0.6f))
                }
            }
        }
    }
}

@Composable
private fun Weapons(save: TakedownSave, onCarry: (StolenWeapon?) -> Unit) {
    val carried = save.weapon?.takeIf { it in save.weapons }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Words(carried?.let { "${it.title}: ${it.detail}" } ?: "Pick a stolen weapon to bring along.", body(13), NeonTheme.textPrimary.copy(alpha = 0.8f))
        for (pair in save.weapons.chunked(2)) {
            Row(Modifier, Arrangement.spacedBy(8.dp)) {
                for (weapon in pair) {
                    Pressable({ onCarry(if (weapon == carried) null else weapon) }, Modifier.padding(vertical = 2.dp).semantics { selected = weapon == carried },
                        label = "${weapon.title}. ${weapon.detail}") { NeonTag(weapon.title, NeonTheme.gold, filled = weapon == carried) }
                }
            }
        }
    }
}

/// The job as it is played: a recorded finger on the real board, over and over. The stage is
/// laid out as wide as a phone and then drawn smaller, so everything keeps its proportions.
@Composable
fun JobExample(model: BreachModel?, isEasier: Boolean, tint: Color, modifier: Modifier) {
    if (LocalProbe.current || model == null) {
        Spacer(modifier)
        return
    }
    val calm = LocalCalm.current; val active = LocalActive.current; val platform = LocalPlatform.current
    BoxWithConstraints(modifier.fillMaxWidth().clip(CutCorner(16.0)).cutFill(NeonTheme.background, 16.0).clearAndSetSemantics {}) {
        val width = maxWidth.value.toDouble(); val height = maxHeight.value.toDouble()
        val scale = BreachLayout.example(Extent(width, height)).board.width / 350
        val full = Extent(width / scale, height / scale)
        val layout = remember(full) { BreachLayout.example(full) }
        SideEffect {
            model.scene.layout = layout
            model.scene.calm = calm
        }
        var tick by remember { mutableIntStateOf(0) }
        platform.Stage(Modifier.fillMaxSize(), active, true) { elapsed -> model.frame(elapsed).also { tick++ } }
        val density = LocalDensity.current
        CompositionLocalProvider(LocalDensity provides Density((density.density * scale).toFloat(), 1f)) {
            BoardWords(model, { tick }, 12 / scale, Modifier.fillMaxSize())
            FloatingTexts(model.texts, full.width, model::drop)
        }
        Spacer(Modifier.fillMaxSize().cutStroke(tint.copy(alpha = 0.6f), 16.0, 1.5))
        Words(if (isEasier) "Example, defences down" else "Example", body(12, FontWeight.Bold), tint, Modifier.align(Alignment.BottomStart)
            .padding(start = 9.dp, bottom = 6.dp).drawBehind { drawRect(NeonTheme.background.copy(alpha = 0.8f)) }.padding(7.dp, 3.dp), lines = 1)
    }
}

/// What to do, one two three. The pause menu shows them too.
@Composable
fun JobSteps(steps: List<String>, tint: Color) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        steps.forEachIndexed { index, step ->
            Row(Modifier.semantics(true) {}, Arrangement.spacedBy(8.dp)) {
                Words("${index + 1}", title(15), tint, Modifier.width(20.dp), align = TextAlign.Center)
                Words(step, body(14), NeonTheme.textPrimary.copy(alpha = 0.9f))
            }
        }
    }
}

// MARK: - Result

/// The one thing worth telling: what you took, what changed, or what might help.
private fun news(result: JobResult, reward: Reward, save: TakedownSave): String {
    val job = result.job; val boss = job.corp.boss.name
    val other = Corp.entries.firstOrNull { it != job.corp && it.weapon !in save.weapons }
    return when {
        result.won && job.isBoss -> if (reward.isFirst) "You took ${job.corp.weapon.title}. ${job.corp.weapon.detail}"
            else if (result.fullAlert) "Beaten on full alert. Nothing left to prove here." else ""
        result.won -> if (reward.isFirst) job.defence?.offline(boss).orEmpty() else ""
        result.progress > 0.75 -> "So close."
        job.isBoss && save.defences(job.corp).isNotEmpty() -> "Every job you finish switches off one of $boss's defences."
        job.isBoss && other != null -> "${other.label} holds a weapon you can bring to this fight."
        else -> job.detail
    }
}

@Composable
private fun ColumnScope.ResultPage(result: JobResult, reward: Reward, save: TakedownSave, onEquip: (LoadoutItem) -> Unit, onKeep: (BreachExploit) -> Unit, onNext: () -> Unit,
    onOther: () -> Unit) {
    val job = result.job; val won = result.won
    // Fixed when the page opens: what you keep must not change the page while it fades.
    val told = remember { news(result, reward, save) }
    val owned = remember { save.exploits(job.corp).toMap() }
    val landed = remember { List(3) { Animatable(0f) } }; val risen = remember { List(3) { Animatable(0f) } }
    LaunchedEffect(Unit) {
        landed.forEachIndexed { i, star ->
            launch {
                delay(200 + i * 220L)
                star.animateTo(1f, spring(0.55f, 438f))
            }
        }
        risen.forEachIndexed { i, card ->
            launch {
                delay(500 + i * 70L)
                card.animateTo(1f, spring(0.72f, 273f))
            }
        }
        for (i in 0 until result.stars) {
            delay(if (i == 0) 250 else 220)
            AudioEngine.play(Sfx.count, step = i)
        }
    }
    FirstThatFits(listOf(180.0, 100.0, 80.0), Modifier.weight(1f), Alignment.Bottom) { spot ->
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
            Spot("result", if (job.isBoss) StageProp.Kind.Boss(job.corp, if (won) 1.0 else result.progress * 0.8, emptyList()) else job.icon, spot,
                Modifier.align(Alignment.CenterHorizontally).padding(vertical = (spot * 0.12).dp), if (won) 1.0 else 0.6)
            Words(if (!won) "Out of RAM" else if (job.isBoss) "${job.corp.label} has fallen" else "Job done", body(14, FontWeight.SemiBold),
                if (won) job.corp.color else NeonTheme.danger)
            Words(if (won) job.name else "${floor(result.progress * 100).toInt()}% done", title(42), NeonTheme.textPrimary, lines = 1, shrink = 0.6,
                glows = listOf(Glow(job.corp.color, 16.0)))
            if (won) {
                Row(Modifier.padding(vertical = 6.dp)) {
                    ResultStar("Finished", true, landed[0]::value)
                    ResultStar("Never cut", result.cuts == 0, landed[1]::value)
                    ResultStar("${result.seconds.roundToInt()} of ${job.par}s", result.seconds <= job.par, landed[2]::value)
                }
            }
            if (told.isNotEmpty()) { Words(told, body(15), NeonTheme.textPrimary.copy(alpha = 0.9f)) }
            IconWords("+${reward.credits.grouped} CR", "bitcoinsign.circle.fill", body(16, FontWeight.Bold), NeonTheme.gold)
            if (reward.charges.isNotEmpty()) { ChargesRow(reward.charges, Modifier.padding(top = 4.dp)) }
            if (reward.looks.isNotEmpty()) { UnlockedLooks(reward.looks, onEquip, Modifier.padding(top = 4.dp)) }
            if (reward.offer.isNotEmpty()) {
                Words("Keep one exploit for ${job.corp.label}", title(18), NeonTheme.textPrimary, Modifier.padding(top = 6.dp), lines = 1, shrink = 0.7)
                reward.offer.forEachIndexed { index, exploit ->
                    Pressable({ onKeep(exploit) }, Modifier.graphicsLayer {
                        val shown = risen[index].value
                        translationY = (1 - shown) * 40 * density
                        alpha = shown.coerceIn(0f, 1f)
                    }) { ExploitCard(exploit, owned[exploit] ?: 0, inJob = true) }
                }
            }
        }
    }
    if (reward.offer.isEmpty()) {
        NeonCTA(if (!won) "Try again" else if (job.isBoss) "Next target" else "Continue", tint = job.corp.color, onClick = onNext)
        TerminalButton(if (won) "Play it again" else "Back to ${job.corp.label}", NeonTheme.textDim, Modifier.fillMaxWidth(), onOther)
    }
}

@Composable
private fun RowScope.ResultStar(text: String, on: Boolean, landed: () -> Float) {
    Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = "$text: ${if (on) "star earned" else "no star"}" },
        Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
        Icon("star.fill", 40.0, if (on) NeonTheme.gold else Color.White.copy(alpha = 0.14f), Modifier.graphicsLayer {
            clip = false
            scaleX = 2.4f - 1.4f * landed(); scaleY = scaleX
            alpha = landed().coerceIn(0f, 1f)
        }, glow = if (on) 14.0 else 0.0)
        Words(text, body(13, FontWeight.SemiBold), if (on) NeonTheme.textPrimary else NeonTheme.textDim, lines = 1, shrink = 0.7)
    }
}

package nl.gridbreaker.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.*
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import nl.gridbreaker.core.*
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

/// The achievements: what the corps have on you, what they pay for you, and what is still open.
@Composable
fun RapSheetScreen(store: GameStore, onBack: () -> Unit) {
    val sheet = store.rapSheet; val platform = LocalPlatform.current; val calm = LocalCalm.current
    /// The sheet as it was when the page opened, so that what is new can be pointed out.
    val unread = remember { sheet.unread.toSet() }
    /// The new charges are counted while you watch.
    val bounty = remember { Animatable(Charge.all.filter { sheet.isFiled(it) && it.id !in unread }.sumOf { it.bounty }.toFloat()) }
    var open by remember { mutableStateOf<Charge?>(null) }
    fun show(charge: Charge) {
        AudioEngine.play(Sfx.uiTap)
        open = charge
    }
    LaunchedEffect(Unit) {
        RapDesk.markRead()
        if (bounty.value.roundToInt() == sheet.bounty) return@LaunchedEffect
        delay(450)
        AudioEngine.play(Sfx.count, step = 2)
        if (calm) { bounty.snapTo(sheet.bounty.toFloat()) } else { bounty.animateTo(sheet.bounty.toFloat(), tween(900, easing = LinearOutSlowInEasing)) }
    }
    Column(Modifier.fillMaxSize().padding(20.dp), Arrangement.spacedBy(14.dp)) {
        ScreenHeader("Rap sheet", NeonTheme.gold) {
            Words("${sheet.count}/${Charge.all.size}", title(20), NeonTheme.gold,
                Modifier.clearAndSetSemantics { contentDescription = "${sheet.count} of ${Charge.all.size} achievements" }, lines = 1)
        }
        Scrolling(Modifier.weight(1f)) {
            ThreatPanel(sheet, bounty.value.roundToInt())
            Leads(sheet, ::show)
            for (chapter in Charge.Chapter.entries) { ChapterPart(chapter, sheet, unread, ::show) }
            Levels(sheet)
            Spacer(Modifier.height(12.dp))
        }
        Row(Modifier, Arrangement.spacedBy(10.dp)) {
            TerminalButton("Back", NeonTheme.textDim, Modifier.weight(1f), onBack)
            TerminalButton("Share", NeonTheme.gold, Modifier.weight(1f)) {
                platform.share("WANTED: ${sheet.threat.name}\nBounty ${sheet.bounty.grouped}\n" +
                    "${sheet.count} of ${Charge.all.size} charges, deepest layer ${sheet[Tally.layer]}\n${GameStore.shareURL}")
            }
        }
    }
    open?.let { ChargeCard(it, sheet) { open = null } }
}

// MARK: - The top of the file

@Composable
private fun ThreatPanel(sheet: RapSheet, bounty: Int) {
    val now = Threat.at(bounty); val next = now.next
    Column(Modifier.fillMaxWidth().neonPanel(NeonTheme.gold, lit = true, cut = 16.0).padding(16.dp).semantics(true) {}, Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Words("Threat level ${now.level}", body(13, FontWeight.SemiBold), NeonTheme.textDim, lines = 1, shrink = 0.7)
                Words(now.name, title(27), NeonTheme.textPrimary, lines = 1, shrink = 0.6, glows = listOf(Glow(NeonTheme.gold, 12.0)))
            }
            Column(verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.End) {
                Words("Bounty", body(13, FontWeight.SemiBold), NeonTheme.textDim, lines = 1)
                Words(bounty.grouped, title(27), NeonTheme.gold, lines = 1)
            }
        }
        if (next != null) {
            SlantBar(NeonTheme.gold, Modifier.fillMaxWidth().height(9.dp), { (bounty - now.bounty).toDouble() / (next.bounty - now.bounty) },
                Color.White.copy(alpha = 0.1f), 6.0)
        }
        Words(when {
            next != null -> "${(next.bounty - bounty).grouped} more makes you ${if (next == Threat.all.last()) "" else "a "}${next.name.lowercase()}" +
                (look(next)?.let { ". That brings the ${it.fullName}" } ?: "") + "."
            sheet.count < Charge.all.size -> "${Charge.all.size - sheet.count} charges they still can't prove."
            else -> "Every charge in the book. There is nothing left to file."
        }, body(13), NeonTheme.textPrimary.copy(alpha = 0.8f))
    }
}

private fun look(threat: Threat) = LoadoutItem.all.firstOrNull { it.prestige == Prestige.ThreatLevel(threat.level) }

/// What you are closest to, so the page always answers "what now".
@Composable
private fun Leads(sheet: RapSheet, onOpen: (Charge) -> Unit) {
    val near = sheet.nearest(3); val list = near.ifEmpty { listOfNotNull(sheet.suggestion) }
    if (list.isEmpty()) return
    PartTitle(if (near.isEmpty()) "Start here" else "Almost there")
    for (charge in list) {
        Pressable({ onOpen(charge) }) {
            Row(Modifier.fillMaxWidth().neonPanel().padding(10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                ChargeBadge(charge, false, Modifier.size(50.dp), sheet.fraction(charge))
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Words(charge.title, body(15, FontWeight.Bold), NeonTheme.textPrimary, lines = 1, shrink = 0.7)
                    Words(charge.text, body(12), NeonTheme.textPrimary.copy(alpha = 0.75f))
                }
                if (charge.counts) {
                    Words("${sheet.progress(charge).grouped}/${charge.goal.grouped}", body(13, FontWeight.Bold), NeonTheme.cyan, lines = 1)
                }
            }
        }
    }
}

@Composable
private fun PartTitle(text: String, detail: String = "") {
    Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.Bottom) {
        Words(text, title(18), NeonTheme.textPrimary, Modifier.weight(1f).semantics { heading() }, lines = 1, shrink = 0.7)
        Words(detail, body(13, FontWeight.SemiBold), NeonTheme.textDim, lines = 1)
    }
}

// MARK: - The charges

@Composable
private fun ChapterPart(chapter: Charge.Chapter, sheet: RapSheet, unread: Set<String>, onOpen: (Charge) -> Unit) {
    val charges = Charge.all.filter { it.chapter == chapter }
    PartTitle(chapter.title, "${charges.count(sheet::isFiled)}/${charges.size}")
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        for (row in charges.chunked(3)) {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
                for (charge in row) { ChargeCell(charge, sheet, charge.id in unread, Modifier.weight(1f)) { onOpen(charge) } }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun ChargeCell(charge: Charge, sheet: RapSheet, fresh: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val filed = sheet.isFiled(charge)
    val spoken = when {
        filed -> "${charge.title}, earned"
        charge.isSealed -> "Sealed achievement"
        else -> "${charge.title}. ${charge.text}" + if (charge.counts) " ${sheet.progress(charge)} of ${charge.goal}" else ""
    }
    Pressable(onClick, modifier) {
        Column(Modifier.clearAndSetSemantics { contentDescription = spoken }, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
            Box(Modifier.widthIn(max = 88.dp).fillMaxWidth().aspectRatio(1f)) {
                ChargeBadge(charge, filed, Modifier.fillMaxSize(), if (charge.counts && !charge.isSealed) sheet.fraction(charge) else 0.0,
                    if (filed) 10.0 else 0.0)
                if (fresh) {
                    Words("New", body(11, FontWeight.Bold), NeonTheme.background, Modifier.align(Alignment.TopEnd)
                        .cutFill(NeonTheme.gold, 4.0).padding(6.dp, 3.dp), lines = 1)
                }
            }
            Words(if (charge.isSealed && !filed) "Sealed" else charge.title, body(12, FontWeight.SemiBold), if (filed) NeonTheme.textPrimary else NeonTheme.textDim,
                Modifier.fillMaxWidth().height(31.dp), lines = 2, shrink = 0.8, align = TextAlign.Center)
        }
    }
}

/// The ladder.
@Composable
private fun Levels(sheet: RapSheet) {
    PartTitle("Threat levels")
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for (level in Threat.all) {
            val reached = sheet.bounty >= level.bounty; val tint = if (reached) NeonTheme.gold else NeonTheme.textDim
            Row(Modifier.fillMaxWidth().neonPanel(if (reached) NeonTheme.gold else NeonTheme.gridLineDim, lit = level == sheet.threat)
                .padding(12.dp, 9.dp).semantics(true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Words("${level.level}", title(20), tint, Modifier.width(24.dp), lines = 1, align = TextAlign.Center)
                Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                    Words(level.name, body(15, FontWeight.Bold), NeonTheme.textPrimary)
                    look(level)?.let { Words("Brings ${it.fullName}", body(12), NeonTheme.textDim) }
                }
                Words(level.bounty.grouped, body(14, FontWeight.Bold), tint, lines = 1)
            }
        }
    }
}

/// One charge up close. The badge turns a little with your finger.
@Composable
private fun ChargeCard(charge: Charge, sheet: RapSheet, onClose: () -> Unit) {
    val calm = LocalCalm.current; val scope = rememberCoroutineScope()
    val filed = sheet.isFiled(charge); val hidden = charge.isSealed && !filed
    val landed = remember { Animatable(if (calm) 1f else 0f) }
    var drag by remember { mutableStateOf(Offset.Zero) }
    val back = remember { Animatable(1f) }          // 1 while you hold it, then to 0
    LaunchedEffect(Unit) { landed.animateTo(1f, spring(0.6f, 247f)) }
    OnBack { onClose() }
    Box(Modifier.fillMaxSize().graphicsLayer { alpha = landed.value.coerceIn(0f, 1f) }.sheet(0.82)
        .clickable(remember { MutableInteractionSource() }, null, onClickLabel = "Close", onClick = onClose), Alignment.Center) {
        Column(Modifier.padding(24.dp).cutFill(NeonTheme.background, 18.0).neonPanel(if (filed) NeonTheme.gold else NeonTheme.cyan, lit = true, cut = 18.0)
            .clickable(remember { MutableInteractionSource() }, null) {}.padding(20.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
            ChargeBadge(charge, filed, Modifier.size(210.dp)
                .graphicsLayer {
                    clip = false
                    scaleX = 0.7f + 0.3f * landed.value; scaleY = scaleX
                    val reach = 150 * density
                    rotationY = (drag.x * back.value).coerceIn(-reach, reach) / density / 6
                    rotationX = -(drag.y * back.value).coerceIn(-reach, reach) / density / 6
                    cameraDistance = 10f
                }
                .pointerInput(calm) {
                    if (calm) return@pointerInput
                    fun release() { scope.launch { back.animateTo(0f, spring(0.5f, 158f)) } }
                    detectDragGestures({
                        drag = Offset.Zero
                        scope.launch { back.snapTo(1f) }
                    }, ::release, ::release) { change, by ->
                        change.consume()
                        drag += by
                    }
                }, if (charge.counts && !hidden) sheet.fraction(charge) else 0.0, if (filed) 26.0 else 0.0)
            Words(if (hidden) "Sealed" else charge.title, title(25), NeonTheme.textPrimary, lines = 2, shrink = 0.7, align = TextAlign.Center)
            Words(if (hidden) charge.clue.orEmpty() else charge.text, body(15), NeonTheme.textPrimary.copy(alpha = 0.85f), align = TextAlign.Center)
            if (charge.counts && !filed && !hidden) {
                SlantBar(NeonTheme.cyan, Modifier.padding(horizontal = 20.dp).fillMaxWidth().height(9.dp), { sheet.fraction(charge) }, Color.White.copy(alpha = 0.1f))
                Words("${sheet.progress(charge).grouped} of ${charge.goal.grouped}", body(13, FontWeight.Bold), NeonTheme.cyan)
            }
            Row(Modifier.fillMaxWidth().padding(top = 4.dp), Arrangement.SpaceBetween) {
                Words(charge.severity.title, body(14, FontWeight.Bold), NeonTheme.textDim, lines = 1)
                Words("Bounty +${charge.bounty.grouped}", body(14, FontWeight.Bold), NeonTheme.gold, lines = 1)
            }
            sheet.filed[charge.id]?.let { date ->
                val day = remember(date) { SimpleDateFormat("d MMMM yyyy", Locale.US).format(Date(date)) }
                Words("Filed $day", body(13), NeonTheme.textDim)
            }
            TerminalButton("Close", NeonTheme.cyan, Modifier.fillMaxWidth(), onClose)
        }
    }
}

// MARK: - Everywhere else

/// The picture of a charge, from scripts/badges. A dark one is still open, and the ring around
/// it shows how far along it is.
@Composable
fun ChargeBadge(charge: Charge, filed: Boolean, modifier: Modifier, fraction: Double = 0.0, glow: Double = 0.0) {
    val path = "charges/charge-${if (charge.isSealed && !filed) "sealed" else charge.id}.jpg"
    val platform = LocalPlatform.current
    val art by produceState(pictures[path], path) { if (value == null) { value = withContext(Dispatchers.IO) { platform.picture(path) }?.also { pictures[path] = it } } }
    val grey = remember { ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0f) }) }
    Spacer(modifier.drawBehind {
        val round = Path().apply { addOval(androidx.compose.ui.geometry.Rect(Offset.Zero, size)) }
        if (glow > 0) { glowAround(round, NeonTheme.gold.copy(alpha = 0.6f), glow * density) }
        art?.let { picture ->
            clipPath(round) {
                drawImage(picture, dstSize = IntSize(size.width.roundToInt(), size.height.roundToInt()), alpha = if (filed) 1f else 0.42f,
                    colorFilter = if (filed) null else grey, filterQuality = FilterQuality.Medium)
            }
        }
        if (!filed) {
            val line = max(2 * density, size.width * 0.035f)
            drawPath(round, Color.White.copy(alpha = 0.16f), style = Stroke(line))
            if (fraction > 0) {
                drawArc(NeonTheme.cyan, -90f, (360 * fraction).toFloat(), false, Offset.Zero, Size(size.width, size.height), style = Stroke(line, cap = StrokeCap.Round))
            }
        }
    })
}

/// Fifty small pictures, kept once they have been read. Only touched by the screen.
private val pictures = mutableMapOf<String, ImageBitmap>()

/// Slides in at the top left, over the title of the screen or the run. The score and the pause
/// button stay free, and it is never in the way of a tap.
@Composable
fun RapBanner() {
    val calm = LocalCalm.current; val safe = LocalSafe.current; val density = androidx.compose.ui.platform.LocalDensity.current
    LaunchedEffect(Unit) {
        while (true) {
            snapshotFlow { RapDesk.waiting.isNotEmpty() }.first { it }
            val batch = RapDesk.showNext()
            delay(2800)
            RapDesk.takeDown(batch)
            delay(350)
        }
    }
    val batch = RapDesk.banner
    var shown by remember { mutableStateOf(batch) }
    if (batch.isNotEmpty()) { shown = batch }
    AnimatedVisibility(batch.isNotEmpty(), Modifier.padding(start = 10.dp, top = (safe.top(density) + 4).dp),
        if (calm) fadeIn() else fadeIn() + slideInHorizontally(spring(0.8f, 322f)) { -it }, if (calm) fadeOut() else fadeOut() + slideOutHorizontally { -it }) {
        val first = shown.firstOrNull() ?: return@AnimatedVisibility
        val many = shown.size > 1
        Row(Modifier.width(232.dp).cutFill(NeonTheme.background, 10.0).neonPanel(NeonTheme.gold, lit = true, cut = 10.0).padding(8.dp, 6.dp)
            .semantics(true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            ChargeBadge(first, true, Modifier.size(46.dp))
            Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                Words(if (many) "${shown.size} new charges" else "New charge", body(12, FontWeight.SemiBold), NeonTheme.gold, lines = 1)
                Words(if (many) "On your rap sheet" else first.title, body(14, FontWeight.Bold), NeonTheme.textPrimary, lines = 2, shrink = 0.75)
            }
        }
    }
}

/// The end of a run or a job: what it put on your sheet, in one row.
@Composable
fun ChargesRow(charges: List<Charge>, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth().neonPanel(NeonTheme.gold).padding(8.dp).semantics(true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Row(Modifier, Arrangement.spacedBy((-16).dp)) { for (charge in charges.take(3)) { ChargeBadge(charge, true, Modifier.size(48.dp)) } }
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Words(if (charges.size == 1) "New charge" else "${charges.size} new charges", body(12, FontWeight.SemiBold), NeonTheme.gold, lines = 1)
            Words(charges.joinToString(", ") { it.title }, body(14, FontWeight.Bold), NeonTheme.textPrimary, lines = 3)
        }
        Words("+${charges.sumOf { it.bounty }.grouped}", title(16), NeonTheme.gold, lines = 1)
    }
}

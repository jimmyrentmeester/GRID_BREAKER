package nl.gridbreaker.ui

import androidx.compose.animation.core.tween
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import nl.gridbreaker.core.Prestige

private const val cardWidth = 108
private const val cardGap = 10

/// The Loadout: everything you can wear, on a board that plays while you choose. A tap on a
/// card tries it on at once, owned or not; the button under it equips, buys or tells the goal.
/// `onGuided` is set during the tour of the shops and leads on.
@Composable
fun LoadoutScreen(store: GameStore, onGuided: (() -> Unit)?, onBack: () -> Unit) {
    val room = remember { LoadoutRoom() }
    val spots = remember { Spots() }
    spots.density = LocalDensity.current.density
    var slot by remember { mutableStateOf(LoadoutSlot.line) }
    /// What the board wears now. Only what is equipped survives leaving the screen.
    val worn = remember { mutableStateMapOf(*LoadoutSlot.entries.map { it to LoadoutItem.equipped(it, store) }.toTypedArray()) }
    var pending by remember { mutableStateOf<LoadoutItem?>(null) }
    var tried by remember { mutableStateOf(false) }
    val purchase = remember { Purchase() }
    val item = worn.getValue(slot)

    /// Puts everything that is being worn on the board, and the palette on the whole screen.
    fun dress() {
        val palette = (worn[LoadoutSlot.palette] as LoadoutItem.Colours).palette; val line = (worn[LoadoutSlot.line] as LoadoutItem.Line).skin
        NeonTheme.current = palette
        room.wear(Wear(line.style, (worn[LoadoutSlot.daemons] as LoadoutItem.Daemons).set.style, (worn[LoadoutSlot.core] as LoadoutItem.Core).skin.look),
            palette, line)
    }
    fun tryOn(look: LoadoutItem) {
        AudioEngine.play(Sfx.uiTap)
        worn[look.slot] = look
        dress()
        room.greet(look.slot)
        tried = true
    }
    fun equip(look: LoadoutItem) {
        look.equip(store)
        dress()                     // other shelves may still be trying something on
        room.celebrate()
    }
    /// Leaving takes off what was only tried on.
    fun leave(way: () -> Unit) {
        LoadoutItem.applyEquipped(store)
        way()
    }
    DisposableEffect(Unit) {
        dress()
        onDispose { LoadoutItem.applyEquipped(store) }
    }
    OnBack { leave(onBack) }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val full = Extent(maxWidth.value.toDouble(), maxHeight.value.toDouble()); val unit = LocalDensity.current.density
        LoadoutStage(room) { spots.on(room) }
        CompositionLocalProvider(LocalPage provides remember { SpotsOnPage(spots, room) }) {
            SafeColumn {
                Column(Modifier.fillMaxSize().padding(vertical = 12.dp), Arrangement.spacedBy(10.dp)) {
                    val aside = Modifier.padding(horizontal = 20.dp)
                    Box(aside) { ScreenHeader("Loadout") { CreditsLabel(store.cyberdeck.credits) } }
                    if (onGuided != null) {
                        Box(aside) {
                            GuidedHint("hand.tap.fill", if (tried) "Looks never change the rules. Buy them with Credits, or earn them by playing."
                                else "Tap a look to see it on the board.", if (tried) "Done" else null) { leave(onGuided) }
                        }
                    }
                    // The part of the screen that is left for the board. Touches fall through to it.
                    Spacer(Modifier.fillMaxWidth().weight(1f).onGloballyPositioned {
                        val at = it.positionInRoot(); val w = it.size.width / unit.toDouble(); val h = it.size.height / unit.toDouble()
                        if (h > 0) { room.scene.layout = BreachLayout(Area(at.x / unit + 12.0, at.y / unit + 2.0, w - 24, h - 4), full) }
                    })
                    Tabs(slot, aside) { slot = it }
                    key(slot) {
                        Shelf(store, slot, item, Modifier.onGloballyPositioned {
                            val left = it.positionInRoot().x / unit.toDouble()
                            room.scene.propBounds = left..left + it.size.width / unit
                        }, ::tryOn)
                    }
                    Column(aside.fillMaxWidth().semantics(true) {}, Arrangement.spacedBy(3.dp)) {
                        val shade = listOf(Glow(NeonTheme.background, 8.0), Glow(NeonTheme.background, 4.0))
                        Words(item.name, title(20), NeonTheme.textPrimary, lines = 1, shrink = 0.7, glows = shade)
                        // Always as tall as two lines, or the board would jump from one look to the next.
                        Words(item.text, body(13), NeonTheme.textPrimary.copy(alpha = 0.8f), Modifier.height(33.dp), lines = 2, shrink = 0.85, glows = shade)
                    }
                    Row(aside.height(50.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                        TerminalButton("Back", NeonTheme.textDim) { leave(onBack) }
                        Deal(store, item, Modifier.weight(1f).fillMaxHeight(), {
                            AudioEngine.play(Sfx.install)
                            equip(item)
                        }) {
                            AudioEngine.play(Sfx.uiTap)
                            pending = item
                        }
                    }
                }
            }
        }
        PlayColumn {
            pending?.let { look ->
                ConfirmDialog("Confirm purchase", "${look.fullName}\n${look.cost.grouped} CR", "Buy and equip", onConfirm = {
                    pending = null
                    if (look.buy(store)) {
                        equip(look)
                        purchase.celebrate(look.fullName)
                    }
                }, onCancel = { pending = null })
            }
            PurchaseFlash(purchase)
        }
    }
}

@Composable
private fun Tabs(slot: LoadoutSlot, modifier: Modifier, onPick: (LoadoutSlot) -> Unit) {
    Row(modifier, Arrangement.spacedBy(6.dp)) {
        for (item in LoadoutSlot.entries) {
            val on = item == slot
            Pressable({
                AudioEngine.play(Sfx.uiTap)
                onPick(item)
            }, Modifier.weight(1f).semantics { selected = on }) {
                Box(Modifier.height(40.dp).cutFill(if (on) NeonTheme.cyan else NeonTheme.background.copy(alpha = 0.7f), 8.0)
                    .cutStroke(NeonTheme.cyan.copy(alpha = if (on) 1f else 0.35f), 8.0, 1.0).padding(horizontal = 4.dp), Alignment.Center) {
                    Words(item.title, body(13, FontWeight.Bold), if (on) NeonTheme.background else NeonTheme.textPrimary, lines = 1, shrink = 0.7)
                }
            }
        }
    }
}

// MARK: - Shelf

@Composable
private fun Shelf(store: GameStore, slot: LoadoutSlot, chosen: LoadoutItem, modifier: Modifier, onTap: (LoadoutItem) -> Unit) {
    val items = LoadoutItem.items(slot); val calm = LocalCalm.current; val unit = LocalDensity.current.density
    BoxWithConstraints(modifier.fillMaxWidth()) {
        /// Brings the chosen card to the middle.
        val goal = items.indexOf(chosen).let { ((20 + it * (cardWidth + cardGap) + cardWidth / 2 - maxWidth.value / 2) * unit).toInt().coerceAtLeast(0) }
        val scroll = rememberScrollState(goal)
        LaunchedEffect(goal) { if (calm) { scroll.scrollTo(goal) } else { scroll.animateScrollTo(goal, tween(250)) } }
        Row(Modifier.horizontalScroll(scroll).padding(horizontal = 20.dp, vertical = 3.dp), Arrangement.spacedBy(cardGap.dp)) {
            for (look in items) { Pressable({ onTap(look) }, Modifier.semantics { selected = look == chosen }) { Card(store, look, look == chosen) } }
        }
    }
}

@Composable
private fun Card(store: GameStore, look: LoadoutItem, on: Boolean) {
    val owned = look.isOwned(store); val equipped = look.isEquipped(store); val goal = look.prestige
    val state = if (equipped) "Equipped" else if (owned) "Yours" else goal?.progressLabel(store.feats) ?: "${look.cost.grouped} CR"
    val spoken = if (owned) state else if (goal != null) "Locked. ${goal.goal}, $state" else "Costs ${look.cost} credits"
    Box(Modifier.size(cardWidth.dp, 116.dp)
        .drawBehind {
            // Open at the top: the sample floats on the stage behind this card.
            val dark = NeonTheme.background
            clipPath(CutCorner.path(size, 12 * density)) {
                drawRect(Brush.verticalGradient(0.35f to dark.copy(alpha = 0.10f), 0.65f to dark.copy(alpha = 0.85f)))
                if (on) { drawRect(NeonTheme.cyan.copy(alpha = 0.10f)) }
            }
        }
        .cutStroke(NeonTheme.cyan.copy(alpha = if (on) 1f else 0.28f), 12.0, if (on) 2.0 else 1.0)
        .clearAndSetSemantics { contentDescription = "${look.fullName}. $spoken. ${look.text}" }) {
        Column(Modifier.fillMaxSize().padding(6.dp), Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally) {
            Spot(look.id, look.sample, 66.0, alpha = if (owned) 1.0 else 0.8)
            Words(look.name, body(12, FontWeight.Bold), NeonTheme.textPrimary, lines = 1, shrink = 0.7)
            Words(state, body(11, FontWeight.SemiBold), if (equipped) NeonTheme.cyan else if (owned) NeonTheme.textDim else NeonTheme.gold,
                lines = 1, shrink = 0.7)
        }
        if (!owned) { Icon("lock.fill", 10.0, NeonTheme.gold, Modifier.align(Alignment.TopEnd).padding(10.dp)) }
    }
}

// MARK: - The chosen one

/// What you can do with it: equip or buy it, or how things stand where the button would be.
@Composable
private fun Deal(store: GameStore, item: LoadoutItem, modifier: Modifier, onEquip: () -> Unit, onBuy: () -> Unit) {
    val credits = store.cyberdeck.credits; val short = item.cost - credits; val goal: Prestige? = item.prestige
    when {
        item.isEquipped(store) -> Note("Equipped", NeonTheme.cyan, modifier)
        item.isOwned(store) -> Bright("Equip", null, NeonTheme.cyan, modifier, onEquip)
        goal != null -> {
            val (now, most) = goal.progress(store.feats)
            Note(goal.goal, NeonTheme.gold, modifier, if (most > 1) goal.progressLabel(store.feats) else null, now.toDouble() / maxOf(1, most))
        }
        short > 0 -> Note("${short.grouped} CR short", NeonTheme.gold, modifier, fraction = credits.toDouble() / item.cost)
        else -> Bright("Buy", "${item.cost.grouped} CR", NeonTheme.gold, modifier, onBuy)
    }
}

@Composable
private fun Note(text: String, tint: Color, modifier: Modifier, detail: String? = null, fraction: Double? = null) {
    Row(modifier.clip(CutCorner(10.0)).drawBehind {
        drawRect(NeonTheme.background.copy(alpha = 0.8f))
        if (fraction != null) {
            val h = 4 * density
            drawRect(tint, Offset(0f, size.height - h), Size((size.width * fraction.coerceIn(0.0, 1.0)).toFloat(), h))
        }
    }.cutStroke(tint.copy(alpha = 0.4f), 10.0, 1.5).padding(horizontal = 14.dp).semantics(true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        // A goal takes two lines on a small phone.
        Words(text, body(14, FontWeight.Bold), if (fraction == null) tint else NeonTheme.textPrimary, Modifier.weight(1f), lines = 2, shrink = 0.7)
        if (detail != null) { Words(detail, body(14, FontWeight.Bold), tint, lines = 1) }
    }
}

/// The bright action, as tall as the Back button beside it.
@Composable
private fun Bright(title: String, detail: String?, tint: Color, modifier: Modifier, onClick: () -> Unit) {
    val ink = Color(0.01f, 0.02f, 0.05f)
    Pressable(onClick, modifier) {
        Row(Modifier.drawBehind {
            val slab = CutCorner.path(size, 10 * density)
            glowAround(slab, tint.copy(alpha = 0.5f), 12.0 * density)
            drawPath(slab, tint)
        }.padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Words(title, title(19), ink, Modifier.weight(1f), lines = 1, shrink = 0.7)
            if (detail != null) { Words(detail, body(15, FontWeight.Bold), ink, lines = 1) }
        }
    }
}

// MARK: - The end of a run

/// Everything a run or a job earned, alive, with the button to wear it right away. Two fit; the
/// rest waits in the Loadout.
@Composable
fun UnlockedLooks(items: List<LoadoutItem>, onEquip: (LoadoutItem) -> Unit, modifier: Modifier = Modifier) {
    Column(modifier, Arrangement.spacedBy(8.dp)) {
        for (item in items.take(2)) {
            var on by remember(item) { mutableStateOf(false) }
            LookRow(item, "Unlocked", item.text, NeonTheme.gold) {
                Pressable({
                    if (!on) {
                        on = true
                        AudioEngine.play(Sfx.install)
                        Haptics.success()
                        onEquip(item)
                    }
                }, label = if (on) "${item.fullName} equipped" else "Put on ${item.fullName}") {
                    NeonTag(if (on) "On" else "Put it on", NeonTheme.gold, Modifier.padding(vertical = 6.dp), filled = !on)
                }
            }
        }
        if (items.size > 2) { Words("And ${items.size - 2} more in Loadout", body(13), NeonTheme.textDim) }
    }
}

/// What the next depth brings. A goal, not a nag: one quiet line.
@Composable
fun NextLookRow(next: NextLook) =
    LookRow(next.item, "Next look", "Reach layer ${next.layer}. Your best is ${next.best}.", NeonTheme.cyan) {}

@Composable
private fun LookRow(item: LoadoutItem, overline: String, text: String, tint: Color, trailing: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth().neonPanel(tint).padding(8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        LookSample(item, Modifier.size(74.dp, 64.dp).clip(CutCorner(10.0)))
        Column(Modifier.weight(1f).semantics(true) {}, Arrangement.spacedBy(1.dp)) {
            Words(overline, body(12, FontWeight.SemiBold), tint, lines = 1)
            Words(item.fullName, body(15, FontWeight.Bold), NeonTheme.textPrimary, lines = 1, shrink = 0.7)
            Words(text, body(12), NeonTheme.textPrimary.copy(alpha = 0.75f), lines = 3)
        }
        trailing()
    }
}

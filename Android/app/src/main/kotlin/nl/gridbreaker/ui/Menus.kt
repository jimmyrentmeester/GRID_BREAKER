package nl.gridbreaker.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import nl.gridbreaker.core.*
import kotlin.math.roundToInt

/// A menu page between the notch and the bottom of the screen.
@Composable
fun SafeColumn(content: @Composable () -> Unit) {
    val density = androidx.compose.ui.platform.LocalDensity.current; val safe = LocalSafe.current
    Box(Modifier.fillMaxSize().padding(top = safe.top(density).dp, bottom = safe.bottom(density).dp)) { PlayColumn(content) }
}

/// Title, content and Back. Only the content scrolls.
@Composable
private fun MenuPage(title: String, onBack: () -> Unit, spacing: Double = 16.0, trailing: @Composable () -> Unit = {},
    content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().padding(24.dp), Arrangement.spacedBy(spacing.dp)) {
        ScreenHeader(title, trailing = trailing)
        content()
        TerminalButton("Back", NeonTheme.textDim, Modifier.fillMaxWidth(), onBack)
    }
}

private fun tap() = AudioEngine.play(Sfx.uiTap)

// MARK: - Shops: what they share

/// The sound, the tap and the card that celebrate a purchase.
class Purchase {
    var name by mutableStateOf<String?>(null)
        private set

    fun celebrate(what: String) {
        AudioEngine.play(Sfx.install)
        Haptics.success()
        name = what
    }
    fun done() { name = null }
}

@Composable
private fun PurchaseFlash(purchase: Purchase) {
    val name = purchase.name ?: return
    val shown = remember(name) { Animatable(0f) }
    LaunchedEffect(name) {
        shown.animateTo(1f, spring(0.6f, 438f))
        delay(1000)
        shown.animateTo(0f, tween(300))
        purchase.done()
    }
    Box(Modifier.fillMaxSize(), Alignment.Center) {
        Column(Modifier.graphicsLayer {
            alpha = shown.value.coerceIn(0f, 1f)
            scaleX = 0.8f + 0.2f * shown.value; scaleY = scaleX
        }.neonPanel(NeonTheme.gold, lit = true, cut = 20.0).padding(30.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            Icon("checkmark.seal.fill", 46.0, NeonTheme.gold, glow = 16.0)
            Words("Installed", title(24), NeonTheme.gold, glows = neonGlow(NeonTheme.gold, 8.0))
            Words(name, body(14, FontWeight.Bold), NeonTheme.textPrimary, align = TextAlign.Center)
        }
    }
}

/// The first visit to a shop: what to do here, and once it is done a way on.
@Composable
private fun GuidedHint(icon: String, text: String, next: String?, onNext: () -> Unit) {
    val done = next != null; val tint = if (done) NeonTheme.gold else NeonTheme.cyan
    Row(Modifier.fillMaxWidth().neonPanel(tint, lit = true).padding(12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Icon(if (done) "checkmark.circle.fill" else icon, 20.0, tint, glow = 5.0)
        Words(text, body(12), NeonTheme.textPrimary, Modifier.weight(1f))
        if (next != null) { Pressable(onNext) { NeonTag(next, NeonTheme.cyan) } }
    }
}

// MARK: - Cyberdeck

/// Credits for permanent upgrades. `onGuided` is set during the tour of the shops and leads on.
@Composable
fun CyberdeckScreen(store: GameStore, onGuided: (() -> Unit)?, onBack: () -> Unit) {
    var pending by remember { mutableStateOf<CyberdeckUpgrade?>(null) }
    var bought by remember { mutableStateOf(false) }
    val purchase = remember { Purchase() }
    val deck = store.cyberdeck
    MenuPage("Cyberdeck", onBack, trailing = { CreditsLabel(deck.credits) }) {
        if (onGuided != null) {
            GuidedHint("cpu.fill", if (bought) "Upgrade installed! Now pick a look."
                else "Tap a price to buy your first upgrade. RAM Buffer is a great start.", if (bought) "Cosmetics" else null, onGuided)
        }
        Scrolling(Modifier.weight(1f)) {
            for (upgrade in CyberdeckUpgrade.entries) { UpgradeRow(upgrade, deck) { pending = upgrade } }
        }
    }
    pending?.let { upgrade ->
        val level = upgrade.currentLevel(deck)
        ConfirmDialog("Confirm purchase", "${upgrade.title} → Lv ${level + 1}\n${upgrade.cost(level).grouped} CR", onConfirm = {
            pending = null
            if (store.purchase(upgrade)) {
                purchase.celebrate("${upgrade.title} Lv ${level + 1}")
                bought = true
            }
        }, onCancel = { pending = null })
    }
    PurchaseFlash(purchase)
}

@Composable
private fun UpgradeRow(upgrade: CyberdeckUpgrade, deck: Cyberdeck, onBuy: () -> Unit) {
    val level = upgrade.currentLevel(deck); val full = level >= upgrade.maxLevel
    val cost = upgrade.cost(level); val affordable = !full && deck.credits >= cost
    Row(Modifier.fillMaxWidth().neonPanel(if (affordable) NeonTheme.gold else NeonTheme.cyan).padding(14.dp), Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f).semantics(true) {}, Arrangement.spacedBy(6.dp)) {
            Row(Modifier, Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                Words(upgrade.title, body(15, FontWeight.Bold), NeonTheme.textPrimary, Modifier.weight(1f, fill = false), lines = 1, shrink = 0.7)
                Words("Lv $level/${upgrade.maxLevel}", body(12), NeonTheme.textDim, lines = 1)
            }
            Words(upgrade.detail, body(12), NeonTheme.textDim)
            // What the levels you own add up to.
            Words("▸ ${upgrade.cumulativeEffect(level)}", body(12, FontWeight.SemiBold),
                if (level > 0) NeonTheme.cyan else NeonTheme.textDim.copy(alpha = 0.6f))
            Row(Modifier, Arrangement.spacedBy(4.dp)) {
                for (i in 0 until upgrade.maxLevel) {
                    SlantBar(if (i < level) NeonTheme.cyan else Color.White.copy(alpha = 0.15f), Modifier.size(22.dp, 7.dp))
                }
            }
        }
        Pressable(onBuy, Modifier.heightIn(min = 48.dp), enabled = affordable,
            label = if (full) "${upgrade.title} fully upgraded" else "Upgrade ${upgrade.title}, costs $cost credits") {
            Box(contentAlignment = Alignment.TopEnd) {
                NeonTag(if (full) "Max" else "${cost.grouped} CR", if (affordable) NeonTheme.gold else NeonTheme.textDim, filled = affordable)
            }
        }
    }
}

// MARK: - Codex

private class Entry(val icon: String, val color: Color, val name: String, val text: String)

/// Every rule of the game, to look up at any time: from the menu, Settings and the pause menu.
@Composable
fun CodexScreen(onBack: () -> Unit) {
    val cyan = NeonTheme.cyan; val magenta = NeonTheme.magenta; val gold = NeonTheme.gold; val danger = NeonTheme.danger
    val colors = remember(cyan, magenta, gold) { BreachScene.Colors.equipped() }
    OnBack { onBack() }
    MenuPage("Codex", onBack) {
        Box(Modifier.weight(1f).neonPanel(cut = 16.0)) {
            Scrolling(Modifier.padding(horizontal = 18.dp), 26.0) {
                Spacer(Modifier.height(0.dp))
                CodexPart("Breach", listOf(
                    Entry("scribble", cyan, "The line", "Drag through daemons and let go. Every link raises the multiplier, does damage to the core and refills RAM."),
                    Entry("circle.dashed", gold, "Closed circuit", "End a line of four or more on the daemon where you started. It hits harder and burns every firewall."),
                    Entry("scissors", danger, "Cut", "Touch a firewall while you draw and your line is gone. That costs RAM."),
                    Entry("arrow.left.and.right", danger, "Trace", "A red lane lights up, then fires. It cuts any line in its way."),
                    Entry("stopwatch.fill", gold, "Clutch", "Let go in the last instant before a trace hits your line: damage times 1.5."),
                    Entry("slowmo", cyan, "Slow motion", "Time slows down when a trace is about to hit your line, and once per layer when your RAM is nearly gone. Use it."),
                    Entry("arrow.down.to.line", cyan, "Overkill", "Damage left over when a core breaks carries into the next one."),
                    Entry("square.stack.fill", magenta, "Exploits", "After every core you install one of three. They stack for the rest of the run."),
                    Entry("crown.fill", danger, "Warden", "Every fourth layer. A far tougher core."),
                ))
                CodexPart("Exploits", BreachExploit.entries.map { Entry(it.symbol, cyan, it.title, it.detail) })
                CodexPart("On the grid", listOf(
                    Entry("circle.grid.cross.fill", cyan, "Daemon", "A single crystal, the basic target. Gives score and RAM."),
                    Entry("lock.square.fill", Color(colors.armored), "Armored daemon", "A locked cube with two clamps. In Breach each link you hold opens one, in the tap modes each tap does."),
                    Entry("sparkles", Color(colors.cache), "Data cache", "A gem that throws rays, gone in no time. Worth a lot of score and RAM, harmless to miss."),
                    Entry("scribble.variable", Color(colors.worm), "Worm", "Crawls in circles and coils up right before it hops to a cell nearby."),
                    Entry("exclamationmark.triangle.fill", danger, "Firewall", "A red star on striped ground. Never touch it. In the tap modes it ends the run at once."),
                ))
                CodexPart("Clock and score", listOf(
                    Entry("memorychip.fill", cyan, "RAM", "Your clock. It always drains, good hits refill it, mistakes cost you. Empty means the run is over."),
                    Entry("bolt.fill", gold, "Fever", "Clean hits fill the thin bar. When it is full, everything turns gold and scores double for a while."),
                    Entry("flame.fill", magenta, "Clean streak", "In Endless, a long run without mistakes raises your score multiplier. One miss resets it."),
                    Entry("square.grid.4x3.fill", cyan, "Bigger grid", "The grid grows as you get further."),
                    Entry("slider.horizontal.3", magenta, "Modifiers", "Optional rules that make Endless harder and pay more Credits."),
                ))
                CodexPart("Power-ups in the tap modes", listOf(
                    Entry("snowflake", cyan, "Freeze", "Stops the RAM clock and the whole grid for a few seconds."),
                    Entry("bolt.fill", gold, "Overclock", "Doubles your score for a few seconds, on top of Fever."),
                    Entry("wind", magenta, "Purge", "Clears every firewall on the board."),
                ))
                CodexPart("Protocol", listOf(
                    Entry("list.number", gold, "Daemon set", "Numbered daemons. Tap them in order. A finished set multiplies your next hit by 4."),
                    Entry("hexagon.fill", danger, "Intrusion", "Hostile, one tap clears it. It does not charge Fever."),
                    Entry("square.dashed", danger, "DMZ purge", "Clear every cell of the red zone. Until you do, intrusions creep over the rest of the grid. A full grid ends the run."),
                ))
                CodexPart("Cyberdeck", CyberdeckUpgrade.entries.map { Entry("cpu.fill", gold, it.title, it.detail) })
                CodexPart("Modes", listOf(
                    Entry("scribble", cyan, "Breach", "Draw lines, break cores, dive deeper. Every run builds a different set of exploits."),
                    Entry("flag.fill", cyan, "Campaign", "Four corps, three jobs each, and a boss. Every job takes away one of the boss's defences."),
                    Entry("infinity", cyan, "Endless", "Tap for as long as your reflexes hold."),
                    Entry("scope", magenta, "Protocol", "Endless with orders: daemon sets and DMZ purges take turns."),
                    Entry("calendar", magenta, "Daily hack", "One board a day, the same for everyone. Play every day to build a streak."),
                ))
                Spacer(Modifier.height(0.dp))
            }
        }
    }
}

@Composable
private fun CodexPart(title: String, entries: List<Entry>) {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp)) {
        Words(title, title(20), NeonTheme.textPrimary, Modifier.semantics { heading() })
        for (entry in entries) {
            Row(Modifier.semantics(true) {}, Arrangement.spacedBy(14.dp)) {
                Box(Modifier.width(28.dp), Alignment.TopCenter) { Icon(entry.icon, 18.0, entry.color) }
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Words(entry.name, body(15, FontWeight.Bold), NeonTheme.textPrimary)
                    Words(entry.text, body(13), NeonTheme.textPrimary.copy(alpha = 0.72f))
                }
            }
        }
    }
}

// MARK: - Cosmetics

private enum class Shelf(val title: String) { palettes("Palettes"), trails("Trails"), glyphs("Glyphs") }

/// One thing for sale on whatever shelf.
private class Ware(val name: String, val kind: String, val cost: Int, val prestige: Prestige?, val owned: Boolean, val equipped: Boolean,
    val tint: Color, val buy: () -> Boolean, val equip: () -> Unit)

/// Palettes, trails and signs. A palette you do not own can be tried on: the whole screen wears
/// it until you leave. `onGuided` is set during the tour of the shops and leads on.
@Composable
fun CosmeticsScreen(store: GameStore, onGuided: (() -> Unit)?, onBack: () -> Unit) {
    var shelf by remember { mutableStateOf(Shelf.palettes) }
    var pending by remember { mutableStateOf<Ware?>(null) }
    var trying by remember { mutableStateOf<Palette?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var picked by remember { mutableStateOf(false) }
    val purchase = remember { Purchase() }
    val credits = store.cyberdeck.credits
    fun progress(p: Prestige) = p.progressLabel(store.totalStars, store.lastDailyStreak)
    fun takeOff() {
        if (trying == null) { return }
        trying = null
        NeonTheme.current = Palettes.byID(store.equippedPaletteID)
    }
    // Leaving the shop always gives the look you own back.
    DisposableEffect(Unit) { onDispose { NeonTheme.current = Palettes.byID(store.equippedPaletteID) } }
    LaunchedEffect(notice) {
        if (notice == null) { return@LaunchedEffect }
        delay(2800)
        notice = null
    }

    fun ware(p: Palette) = Ware(p.name, "palette", p.cost, p.prestige, store.ownsPalette(p.id), store.equippedPaletteID == p.id, p.primary,
        { store.buyPalette(p.id, p.cost) }) {
        trying = null
        NeonTheme.current = p
        store.equipPalette(p.id)
        picked = true
    }
    fun ware(t: TrailSkin) = Ware(t.name, "trail", t.cost, t.prestige, store.ownsTrail(t.id), store.equippedTrailID == t.id, t.color,
        { store.buyTrail(t.id, t.cost) }) {
        TrailSkins.equipped = t
        store.equipTrail(t.id)
        picked = true
    }
    fun ware(g: GlyphSet) = Ware(g.name, "glyphs", g.cost, null, store.ownsGlyphs(g.id), store.equippedGlyphID == g.id, NeonTheme.cyan,
        { store.buyGlyphs(g.id, g.cost) }) {
        GlyphSets.equipped = g
        store.equipGlyphs(g.id)
    }
    /// What stands between you and it.
    fun gap(w: Ware) = w.prestige?.let { "${w.name}: ${it.goal}, ${progress(it)}" }
        ?: if (w.cost > credits) "${w.name}: ${w.cost - credits} CR short" else "Trying on ${w.name}"
    fun touch(w: Ware, palette: Palette? = null) {
        val buyable = w.prestige == null && credits >= w.cost
        when {
            w.owned -> w.equip()
            palette != null && trying == palette -> takeOff()
            palette != null -> {
                trying = palette
                NeonTheme.current = palette
                if (buyable) { pending = w }
            }
            buyable -> pending = w
            else -> notice = gap(w)
        }
    }

    MenuPage("Cosmetics", onBack, 14.0, { CreditsLabel(credits) }) {
        if (onGuided != null) {
            GuidedHint("paintpalette.fill", if (picked) "Looking sharp. You're all set." else "Tap a palette to recolour the whole game.",
                if (picked) "Done" else null, onGuided)
        }
        val worn = trying; val words = notice
        if (worn != null) { PreviewStrip(gap(ware(worn)), worn.primary, ::takeOff) }
        else if (words != null) { PreviewStrip(words, NeonTheme.gold, null) }
        Row(Modifier, Arrangement.spacedBy(8.dp)) {
            for (item in Shelf.entries) {
                val on = item == shelf
                Pressable({
                    shelf = item
                    tap()
                }, Modifier.weight(1f).semantics { selected = on }) {
                    Words(item.title, body(12, FontWeight.Bold), if (on) NeonTheme.background else NeonTheme.textDim, Modifier
                        .cutFill(if (on) NeonTheme.cyan else Color.White.copy(alpha = 0.05f), 8.0)
                        .cutStroke(if (on) NeonTheme.cyan else Color.White.copy(alpha = 0.12f), 8.0, 1.0)
                        .padding(vertical = 10.dp), lines = 1, align = TextAlign.Center)
                }
            }
        }
        key(shelf) {
            Scrolling(Modifier.weight(1f)) {
                when (shelf) {
                    Shelf.palettes -> for (p in Palettes.all) {
                        val w = ware(p)
                        WareRow(w, credits, ::progress, { touch(w, p) }) {
                            Row(Modifier, Arrangement.spacedBy(4.dp)) {
                                for (color in listOf(p.primary, p.secondary, p.accent)) {
                                    Spacer(Modifier.size(16.dp, 28.dp).drawBehind { drawRoundRect(color, cornerRadius = CornerRadius(4 * density)) })
                                }
                            }
                        }
                    }
                    Shelf.trails -> for (t in TrailSkins.all) {
                        val w = ware(t)
                        WareRow(w, credits, ::progress, { touch(w) }) {
                            Box(Modifier.size(58.dp, 34.dp), Alignment.Center) {
                                if (t.isOff) { Icon("nosign", 18.0, NeonTheme.textDim) } else { TrailSwatch(t) }
                            }
                        }
                    }
                    Shelf.glyphs -> for (g in GlyphSets.all) {
                        val w = ware(g)
                        WareRow(w, credits, ::progress, { touch(w) }) {
                            Row(Modifier.width(74.dp), Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                                GlyphMark(g.standard, 15.0, NeonTheme.cyan)
                                GlyphMark(g.armored, 15.0, NeonTheme.magenta)
                                GlyphMark(g.firewall, 15.0, NeonTheme.danger)
                            }
                        }
                    }
                }
            }
        }
    }
    pending?.let { w ->
        ConfirmDialog("Confirm purchase", "${w.name} ${w.kind}\n${w.cost.grouped} CR", "Buy and equip", onConfirm = {
            pending = null
            if (w.buy()) {
                w.equip()
                purchase.celebrate("${w.name} ${w.kind}")
            }
        }, onCancel = {
            pending = null
            takeOff()
        })
    }
    PurchaseFlash(purchase)
}

@Composable
private fun WareRow(ware: Ware, credits: Int, progress: (Prestige) -> String, onTap: () -> Unit, sample: @Composable () -> Unit) {
    val goal = ware.prestige; val locked = goal != null && !ware.owned
    val state = if (ware.equipped) "Equipped" else if (ware.owned) "Owned" else goal?.goal ?: "${ware.cost.grouped} CR"
    // Locked and too dear rows can be tapped too: they say what is missing.
    Pressable(onTap, enabled = !ware.equipped,
        label = "${ware.name} ${ware.kind}. $state${if (locked) ", progress ${progress(goal!!)}" else ""}") {
        Row(Modifier.fillMaxWidth().neonPanel(if (ware.equipped) ware.tint else NeonTheme.gridLineDim, lit = ware.equipped).padding(14.dp),
            Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
            sample()
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Words(ware.name, body(15, FontWeight.Bold), NeonTheme.textPrimary)
                Words(state, body(12), if (ware.equipped) ware.tint else NeonTheme.textDim)
            }
            when {
                ware.equipped -> Icon("checkmark.circle.fill", 17.0, ware.tint)
                ware.owned -> NeonTag("Equip", NeonTheme.cyan)
                locked -> IconWords(progress(goal!!), "lock.fill", body(12, FontWeight.Bold), NeonTheme.gold.copy(alpha = 0.75f),
                    Modifier.cutStroke(NeonTheme.gold.copy(alpha = 0.35f), 8.0, 1.5).padding(10.dp, 8.dp))
                else -> NeonTag("${ware.cost.grouped} CR", if (credits >= ware.cost) NeonTheme.gold else NeonTheme.textDim)
            }
        }
    }
}

/// What you are trying on, or why something cannot be had yet.
@Composable
private fun PreviewStrip(text: String, tint: Color, onEnd: (() -> Unit)?) {
    Row(Modifier.fillMaxWidth().neonPanel(tint, cut = 8.0).padding(12.dp, 9.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Icon("eye.fill", 11.0, tint)
        Words(text, body(12, FontWeight.SemiBold), NeonTheme.textPrimary, Modifier.weight(1f), lines = 2)
        if (onEnd != null) {
            Pressable(onEnd, label = "End preview") {
                Words("End", body(12, FontWeight.Bold), tint, Modifier.cutStroke(tint.copy(alpha = 0.6f), 6.0, 1.0).padding(10.dp, 7.dp), lines = 1)
            }
        }
    }
}

/// A trail as it looks in the game: a beam through three places, brightest at the finger.
@Composable
private fun TrailSwatch(skin: TrailSkin) {
    Spacer(Modifier.fillMaxSize().drawBehind {
        val w = (size.width / density).toDouble(); val h = (size.height / density).toDouble()
        drawTrail(skin, listOf(Vec(5.0, h * 0.72), Vec(w / 2, h * 0.28), Vec(w - 5, h * 0.6)), listOf(0.5, 0.78, 1.0), 0.5, 0.7)
    })
}

// MARK: - Endless

/// Optional rules for Endless: each makes the run harder and pays more. The score counts the same.
@Composable
fun EndlessScreen(store: GameStore, onPlay: () -> Unit, onBack: () -> Unit) {
    val pays = "%.2f".format(java.util.Locale.US, store.runCreditMultiplier)
    MenuPage("Endless", onBack, trailing = { Words("×$pays CR", body(16, FontWeight.Bold), NeonTheme.gold, lines = 1) }) {
        Words("Tap daemons until your RAM runs out. Modifiers make a run harder and pay more Credits. Your score counts the same.",
            body(13), NeonTheme.textPrimary.copy(alpha = 0.8f))
        Scrolling(Modifier.weight(1f)) {
            for (mod in RunModifier.entries) {
                val on = store.isModifierOn(mod.id); val tint = if (on) NeonTheme.magenta else NeonTheme.textDim
                Pressable({
                    store.toggleModifier(mod.id)
                    tap()
                }, Modifier.semantics { toggleableState = androidx.compose.ui.state.ToggleableState(on) }) {
                    Row(Modifier.fillMaxWidth().neonPanel(tint, lit = on).padding(14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Box(Modifier.width(24.dp), Alignment.Center) { Icon(mod.symbol, 16.0, tint) }
                        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                            Row(Modifier, Arrangement.spacedBy(8.dp)) {
                                Words(mod.label, body(14, FontWeight.Bold), NeonTheme.textPrimary)
                                Words("+${(mod.creditBonus * 100).roundToInt()}%", body(12, FontWeight.ExtraBold), NeonTheme.gold)
                            }
                            Words(mod.detail, body(12), NeonTheme.textDim)
                        }
                        NeonTag(if (on) "On" else "Off", tint, filled = on)
                    }
                }
            }
        }
        NeonCTA("Jack in", detail = store.highScores.firstOrNull()?.let { "Best ${it.score.grouped}" }, onClick = onPlay)
    }
}

// MARK: - Top runs

@Composable
fun ScoresScreen(store: GameStore, today: String, onBack: () -> Unit) {
    val best = store.breachBestScore; val daily = store.dailyBest(today)
    MenuPage("Top runs", onBack) {
        Scrolling(Modifier.weight(1f)) {
            Row(Modifier.fillMaxWidth().neonPanel(lit = true, cut = 16.0).padding(18.dp).semantics(true) {}, verticalAlignment = Alignment.Bottom) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Words("Breach", body(14, FontWeight.SemiBold), NeonTheme.textDim)
                    Words(if (best > 0) best.grouped else "No run yet", title(if (best > 0) 44 else 24), NeonTheme.textPrimary, lines = 1,
                        shrink = 0.6, glows = listOf(Glow(NeonTheme.cyan, 14.0)))
                }
                if (store.breachBestLayer > 0) { Words("Layer ${store.breachBestLayer}", title(20), NeonTheme.gold, lines = 1) }
            }
            Row(Modifier, Arrangement.spacedBy(12.dp)) {
                Fact("Daily hack today", if (daily > 0) daily.grouped else "None", NeonTheme.magenta)
                Fact("Campaign", "${store.campaignProgress}/${TakedownJob.all.size}", NeonTheme.gold)
            }
            Words("Endless", title(18), NeonTheme.textPrimary, Modifier.padding(top = 8.dp))
            if (store.highScores.isEmpty()) { Words("Your five best Endless runs will show up here.", body(14), NeonTheme.textDim) }
            store.highScores.forEachIndexed { index, entry ->
                Row(Modifier.fillMaxWidth().neonPanel(if (index == 0) NeonTheme.gold else NeonTheme.gridLineDim).padding(16.dp, 12.dp)
                    .semantics(true) {}, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    Words("${index + 1}", title(19), NeonTheme.textDim)
                    Words(entry.score.grouped, title(19), if (index == 0) NeonTheme.gold else NeonTheme.textPrimary, Modifier.weight(1f), lines = 1)
                    val date = remember(entry.date) {
                        java.text.SimpleDateFormat("d MMM yyyy", java.util.Locale.US).format(java.util.Date(entry.date))
                    }
                    Words(date, body(13), NeonTheme.textDim, lines = 1)
                }
            }
        }
    }
}

@Composable
private fun RowScope.Fact(label: String, value: String, color: Color) {
    Column(Modifier.weight(1f).neonPanel(color).padding(14.dp).semantics(true) {}, Arrangement.spacedBy(2.dp)) {
        Words(value, title(22), color, lines = 1, shrink = 0.6)
        Words(label, body(12), NeonTheme.textDim, lines = 1, shrink = 0.7)
    }
}

// MARK: - Settings

@Composable
fun SettingsScreen(store: GameStore, onTutorial: () -> Unit, onCodex: () -> Unit, onBack: () -> Unit) {
    var resetting by remember { mutableStateOf(false) }
    var playing by remember { mutableStateOf(AudioEngine.score.sector) }
    var lastTrack by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf(AudioEngine.musicNote) }
    val version = LocalPlatform.current.version; val calm = LocalCalm.current
    LaunchedEffect(Unit) {
        while (true) {
            note = AudioEngine.musicNote
            delay(1000)
        }
    }
    DisposableEffect(Unit) { onDispose { AudioEngine.enterMenu() } }       // a track you listened to may be off

    fun applyPlaylist() {
        AudioEngine.playlist = store.playlist(AudioEngine.playlist.seed, AudioEngine.playlist.turn)
        playing = AudioEngine.score.sector
    }
    fun listen(track: MusicSector) {
        AudioEngine.audition(track)
        playing = track
    }

    MenuPage("Settings", onBack) {
        Scrolling(Modifier.weight(1f), 22.0) {
            Section("Sound and touch") {
                Switch("Sound", if (store.soundEnabled) "speaker.wave.2.fill" else "speaker.slash.fill", store.soundEnabled) { on ->
                    store.setSoundEnabled(on)
                    AudioEngine.enabled = on
                    if (on) { tap() }
                }
                Volume("Music", "music.note", store.musicVolume) {
                    store.setMusicVolume(it)
                    AudioEngine.musicVolume = it
                }
                note?.let { Words(it, body(13), NeonTheme.gold) }
                Volume("Effects", "waveform", store.sfxVolume, { AudioEngine.play(Sfx.decode) }) {
                    store.setSfxVolume(it)
                    AudioEngine.sfxVolume = it
                }
                Switch("Haptics", "iphone.radiowaves.left.and.right", store.hapticsEnabled) { on ->
                    store.setHapticsEnabled(on)
                    Haptics.enabled = on
                    if (on) { Haptics.impact(Haptics.Tap.light) }
                }
            }
            Section("Soundtrack") {
                Words("The tracks take turns. Tap a note to listen.", body(13), NeonTheme.textPrimary.copy(alpha = 0.75f))
                Switch("Shuffle", "shuffle", store.shuffleTracks) {
                    store.setShuffleTracks(it)
                    applyPlaylist()
                }
                for (track in MusicSector.entries) {
                    TrackRow(track, store.isTrackOn(track), playing == track, { listen(track) }) {
                        // Switching a track on also plays it, so you know which one it is.
                        val on = !store.isTrackOn(track)
                        lastTrack = !store.setTrack(track, on)
                        applyPlaylist()
                        if (on) { listen(track) }
                    }
                }
                if (lastTrack) { Words("One track stays on. For silence, turn Music down.", body(13), NeonTheme.gold) }
            }
            Section("Accessibility") {
                Row(Modifier.fillMaxWidth().neonPanel().padding(16.dp, 13.dp).semantics(true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Words("Reduce motion", body(15, FontWeight.Bold), NeonTheme.textPrimary, Modifier.weight(1f), lines = 1, shrink = 0.7)
                    Words("Follows Android", body(12), NeonTheme.textDim, lines = 1)
                    Words(if (calm) "On" else "Off", body(13, FontWeight.ExtraBold), NeonTheme.textDim, lines = 1)
                }
            }
            Section("Help") {
                Action("How to play", "graduationcap", NeonTheme.cyan, onTutorial)
                Action("Codex", "book.closed.fill", NeonTheme.cyan, onCodex)
            }
            Section("Data") { Action("Reset progress", "trash", NeonTheme.danger) { resetting = true } }
            Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
                Words("GRID_BREAKER", body(14, FontWeight.ExtraBold), NeonTheme.magenta, glows = neonGlow(NeonTheme.magenta, 5.0))
                Words(version, body(12), NeonTheme.textDim)
            }
        }
    }
    if (resetting) {
        ConfirmDialog("Reset progress", "Wipe all Credits, upgrades,\nhigh scores, cosmetics and\ncampaign progress?", "Reset", NeonTheme.danger, {
            store.resetProgress()
            store.wearEquipped()
            resetting = false
        }) { resetting = false }
    }
}

/// Puts on what the save says you wear.
fun GameStore.wearEquipped() {
    NeonTheme.current = Palettes.byID(equippedPaletteID)
    TrailSkins.equipped = TrailSkins.byID(equippedTrailID)
    GlyphSets.equipped = GlyphSets.byID(equippedGlyphID)
}

@Composable
private fun Section(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
        Words(title, body(12, FontWeight.SemiBold), NeonTheme.textDim, Modifier.semantics { heading() })
        content()
    }
}

@Composable
private fun Switch(label: String, icon: String, on: Boolean, onChange: (Boolean) -> Unit) {
    Pressable({ onChange(!on) }, Modifier.semantics { toggleableState = androidx.compose.ui.state.ToggleableState(on) }) {
        Row(Modifier.fillMaxWidth().neonPanel().padding(16.dp, 13.dp), verticalAlignment = Alignment.CenterVertically) {
            IconWords(label, icon, body(15, FontWeight.Bold), NeonTheme.textPrimary, Modifier.weight(1f))
            NeonTag(if (on) "On" else "Off", if (on) NeonTheme.cyan else NeonTheme.textDim, filled = on)
        }
    }
}

/// `onRelease` plays an example when the finger leaves the slider.
@Composable
private fun Volume(label: String, icon: String, value: Double, onRelease: () -> Unit = {}, onChange: (Double) -> Unit) {
    val change by rememberUpdatedState(onChange); val release by rememberUpdatedState(onRelease)
    val percent = (value * 100).roundToInt()
    Column(Modifier.fillMaxWidth().neonPanel().padding(16.dp, 12.dp), Arrangement.spacedBy(4.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            IconWords(label, icon, body(15, FontWeight.Bold), NeonTheme.textPrimary, Modifier.weight(1f))
            Words("$percent%", body(13, FontWeight.ExtraBold), NeonTheme.cyan, lines = 1)
        }
        val knob = 13f
        Spacer(Modifier.fillMaxWidth().height(40.dp)
            .semantics {
                contentDescription = "$label volume"
                progressBarRangeInfo = ProgressBarRangeInfo(value.toFloat(), 0f..1f)
                setProgress { change(it.toDouble()); true }
            }
            .pointerInput(Unit) {
                fun at(x: Float) = change(((x - knob * density) / (size.width - 2 * knob * density)).coerceIn(0f, 1f).toDouble())
                detectTapGestures {
                    at(it.x)
                    release()
                }
            }
            .pointerInput(Unit) {
                fun at(x: Float) = change(((x - knob * density) / (size.width - 2 * knob * density)).coerceIn(0f, 1f).toDouble())
                detectHorizontalDragGestures(onDragStart = { at(it.x) }, onDragEnd = { release() }, onDragCancel = { release() }) { sample, _ ->
                    sample.consume()
                    at(sample.position.x)
                }
            }
            .drawBehind {
                val r = knob * density; val y = size.height / 2; val x = r + (size.width - 2 * r) * value.toFloat(); val h = 5 * density
                drawRoundRect(Color.White.copy(alpha = 0.16f), Offset(0f, y - h / 2), Size(size.width, h), CornerRadius(h / 2))
                drawRoundRect(NeonTheme.cyan, Offset(0f, y - h / 2), Size(x, h), CornerRadius(h / 2))
                drawCircle(Color.Black.copy(alpha = 0.35f), r * 1.12f, Offset(x, y + density))
                drawCircle(Color.White, r, Offset(x, y))
            })
    }
}

@Composable
private fun Action(label: String, icon: String, color: Color, onClick: () -> Unit) {
    Pressable(onClick) {
        Row(Modifier.fillMaxWidth().neonPanel().padding(16.dp, 13.dp), verticalAlignment = Alignment.CenterVertically) {
            IconWords(label, icon, body(15, FontWeight.Bold), color, Modifier.weight(1f))
            Icon("chevron.right", 12.0, NeonTheme.textDim)
        }
    }
}

/// One track of the soundtrack: listen to it on the left, on or off on the right.
@Composable
private fun TrackRow(track: MusicSector, on: Boolean, playing: Boolean, onListen: () -> Unit, onToggle: () -> Unit) {
    val about = when (track) {
        MusicSector.skyline -> "Coastal night drive"
        MusicSector.undertow -> "Side-street electro"
        MusicSector.kernel -> "The chase"
        MusicSector.warden -> "Slow, huge, for bosses"
    }
    Row(Modifier.fillMaxWidth().alpha(if (on) 1f else 0.7f).neonPanel(if (playing) NeonTheme.magenta else NeonTheme.cyan),
        verticalAlignment = Alignment.CenterVertically) {
        Pressable(onListen, Modifier.weight(1f), label = "Listen to ${track.title}. $about") {
            Row(Modifier.padding(start = 16.dp, top = 10.dp, bottom = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Box(Modifier.width(24.dp), Alignment.Center) {
                    Icon(if (playing) "speaker.wave.2.fill" else "music.note", 16.0, if (playing) NeonTheme.magenta else NeonTheme.cyan)
                }
                Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                    Words(track.title, body(15, FontWeight.Bold), NeonTheme.textPrimary, lines = 1)
                    Words(about, body(12), NeonTheme.textPrimary.copy(alpha = 0.7f), lines = 1, shrink = 0.8)
                }
            }
        }
        Pressable(onToggle, Modifier.semantics { toggleableState = androidx.compose.ui.state.ToggleableState(on) }, label = track.title) {
            Box(Modifier.padding(16.dp, 13.dp)) { NeonTag(if (on) "On" else "Off", if (on) NeonTheme.cyan else NeonTheme.textDim, filled = on) }
        }
    }
}

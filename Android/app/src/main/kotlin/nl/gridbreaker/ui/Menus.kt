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
fun PurchaseFlash(purchase: Purchase) {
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
fun GuidedHint(icon: String, text: String, next: String?, onNext: () -> Unit) {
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
            GuidedHint("cpu.fill", if (bought) "Upgrade installed! Now see what you can wear."
                else "Tap a price to buy your first upgrade. RAM Buffer is a great start.", if (bought) "Loadout" else null, onGuided)
        }
        Scrolling(Modifier.weight(1f)) {
            for (upgrade in CyberdeckUpgrade.entries) {
                UpgradeRow(upgrade, deck, { pending = upgrade }) {
                    tap()
                    store.startRuns(if (deck.start == upgrade) null else upgrade)
                }
            }
            Words("Upgrades work in Breach and the tap modes. The campaign and the Daily Hack are the same for everyone.", body(12), NeonTheme.textDim)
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
private fun UpgradeRow(upgrade: CyberdeckUpgrade, deck: Cyberdeck, onBuy: () -> Unit, onStart: () -> Unit) {
    val level = upgrade.currentLevel(deck); val full = level >= upgrade.maxLevel
    val cost = upgrade.cost(level); val affordable = !full && deck.credits >= cost
    Column(Modifier.fillMaxWidth().neonPanel(if (affordable) NeonTheme.gold else NeonTheme.cyan).padding(14.dp), Arrangement.spacedBy(10.dp)) {
    Row(Modifier, Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f).semantics(true) {}, Arrangement.spacedBy(6.dp)) {
            Row(Modifier, Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                Words(upgrade.title, body(15, FontWeight.Bold), NeonTheme.textPrimary, Modifier.weight(1f, fill = false), lines = 1, shrink = 0.7)
                Words("Lv $level/${upgrade.maxLevel}", body(12), NeonTheme.textDim, lines = 1)
            }
            Words(upgrade.detail, body(12), NeonTheme.textDim)
            // What the levels you own add up to.
            if (level > 0) { Words("Now: ${upgrade.cumulativeEffect(level)}", body(12, FontWeight.SemiBold), NeonTheme.cyan) }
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
        StartChoice(upgrade, full, deck.start == upgrade, onStart)
    }
}

/// The last level brings something to play with: its exploit, from the first layer on.
@Composable
private fun StartChoice(upgrade: CyberdeckUpgrade, full: Boolean, on: Boolean, onStart: () -> Unit) {
    val exploit = upgrade.startExploit; val gold = NeonTheme.gold
    if (!full) {
        IconWords("Level ${upgrade.maxLevel}: start Breach runs with ${exploit.title}", exploit.symbol, body(12, FontWeight.SemiBold),
            gold.copy(alpha = 0.85f), shrink = 0.75)
        return
    }
    val tint = if (on) gold else NeonTheme.textPrimary
    Pressable(onStart, Modifier.semantics { selected = on }, label = "Start every Breach run with ${exploit.title}. ${exploit.detail} One at a time.") {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).cutFill(gold.copy(alpha = if (on) 0.14f else 0.04f), 8.0)
            .cutStroke(gold.copy(alpha = if (on) 1f else 0.35f), 8.0, 1.0).padding(10.dp, 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Box(Modifier.width(22.dp), Alignment.Center) { Icon(exploit.symbol, 15.0, tint) }
            Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                Words("Start with ${exploit.title}", body(14, FontWeight.Bold), tint)
                Words(exploit.detail, body(12), tint.copy(alpha = 0.8f))
            }
            Icon(if (on) "checkmark.circle.fill" else "circle", 18.0, tint)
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
                    Entry("flame.fill", magenta, "Clean streak", "In Classic, a long run without mistakes raises your score multiplier. One miss resets it."),
                    Entry("square.grid.4x3.fill", cyan, "Bigger grid", "The grid grows as you get further."),
                    Entry("slider.horizontal.3", magenta, "Modifiers", "Optional handicaps for Breach. Harder runs, more Credits."),
                ))
                CodexPart("Power-ups in Classic", listOf(
                    Entry("snowflake", cyan, "Freeze", "Stops the RAM clock and the whole grid for a few seconds."),
                    Entry("bolt.fill", gold, "Overclock", "Doubles your score for a few seconds, on top of Fever."),
                    Entry("wind", magenta, "Purge", "Clears every firewall on the board."),
                ))
                CodexPart("Cyberdeck", CyberdeckUpgrade.entries.map { Entry("cpu.fill", gold, it.title, it.detail) } +
                    Entry("square.stack.fill", magenta, "Start exploit",
                        "A finished upgrade can put its exploit in your deck at the start of every Breach run. You choose one."))
                CodexPart("Modes", listOf(
                    Entry("scribble", cyan, "Breach", "Draw lines, break cores, dive deeper. Every run builds a different set of exploits."),
                    Entry("flag.fill", cyan, "Campaign", "Four corps, three jobs each, and a boss. Every job takes away one of the boss's defences."),
                    Entry("infinity", cyan, "Classic", "The original game: tap for as long as your reflexes hold."),
                    Entry("scope", magenta, "Protocol", "Campaign jobs in a row, with an exploit after each and a boss every fourth layer. Jobs you beat in the campaign join in."),
                    Entry("calendar", magenta, "Daily hack", "One Breach run a day, the same for everyone, with a rule for every weekday. Play every day to build a streak."),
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

// MARK: - Modifiers

/// Optional handicaps for BREACH: each makes the run harder and pays more. The score counts the same.
@Composable
fun ModifiersScreen(store: GameStore, onPlay: () -> Unit, onBack: () -> Unit) {
    val pays = "%.2f".format(java.util.Locale.US, store.runCreditMultiplier)
    MenuPage("Modifiers", onBack, trailing = { Words("×$pays CR", body(16, FontWeight.Bold), NeonTheme.gold, lines = 1) }) {
        Words("Handicaps for your Breach runs. Each makes a run harder and pays more Credits. Your score counts the same.",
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
        NeonCTA("Jack in", detail = store.breachBestScore.takeIf { it > 0 }?.let { "Best ${it.grouped}" }, onClick = onPlay)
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
            val job = store.protocolBestScore; val layer = store.protocolBestLayer
            Row { Fact(if (layer > 0) "Protocol, layer $layer" else "Protocol", if (job > 0) job.grouped else "None", NeonTheme.magenta) }
            Words("Classic", title(18), NeonTheme.textPrimary, Modifier.padding(top = 8.dp))
            if (store.highScores.isEmpty()) { Words("Your five best Classic runs will show up here.", body(14), NeonTheme.textDim) }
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
            LoadoutItem.applyEquipped(store)
            resetting = false
        }) { resetting = false }
    }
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

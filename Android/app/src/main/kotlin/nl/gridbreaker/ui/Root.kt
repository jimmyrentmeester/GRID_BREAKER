package nl.gridbreaker.ui

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import nl.gridbreaker.core.*
import kotlin.random.Random

enum class Screen {
    menu, breach, modifiers, classicIntro, classic, dailySetup, daily, protocolSetup, protocol, campaign, cyberdeck, loadout, scores, rapSheet, tutorial, codex,
    settings
}

/// The whole game: one stage at the back, and the screen you are on in front of it.
@Composable
fun Root(store: GameStore, platform: Platform, calm: Boolean, active: Boolean, safe: Safe, first: Screen = Screen.menu, boot: Boolean = true) {
    val host = remember { StageHost() }
    BoxWithConstraints(Modifier.fillMaxSize().background(NeonTheme.background)) {
        // Made for screens from 375 by 660. On anything smaller everything is drawn a little smaller,
        // and the text size of the phone is left out of it, or the words would not fit the board.
        val density = LocalDensity.current.density
        val fit = minOf(1f, maxWidth.value / 375, maxHeight.value / 660)
        CompositionLocalProvider(LocalDensity provides Density(density * fit, 1f), LocalPlatform provides platform, LocalCalm provides calm,
            LocalActive provides active, LocalSafe provides safe, LocalStage provides host) {
            platform.Stage(Modifier.fillMaxSize(), active && host.running, false, host::frame)
            Screens(store, first, boot)
        }
    }
}

@Composable
private fun Screens(store: GameStore, first: Screen, boot: Boolean) {
    var screen by remember { mutableStateOf(first) }
    /// A tour of the shops: buy, then dress up, then play.
    var touring by remember { mutableStateOf(false) }
    var booting by remember { mutableStateOf(boot) }
    var unlocked by remember { mutableStateOf(emptyList<LoadoutItem>()) }
    /// The day the daily page was opened on. A run past midnight still counts for the day it started.
    var day by remember { mutableStateOf(DailyHack()) }
    /// The PROTOCOL run on its page, so the job shown there is the one that opens it.
    var seed by remember { mutableStateOf(1uL) }
    val calm = LocalCalm.current; val active = LocalActive.current
    fun go(next: Screen) {
        AudioEngine.play(Sfx.uiTap)
        when (next) {
            Screen.dailySetup -> day = DailyHack()
            Screen.protocolSetup -> seed = Random.nextLong().toULong()
            Screen.classic -> if (screen == Screen.menu && store.highScores.isEmpty() && classicIntro !in store.campaign.taught) {
                screen = Screen.classicIntro
                return
            }
            else -> {}
        }
        screen = next
    }
    fun menu() {
        touring = false
        screen = Screen.menu
    }
    /// Follow the guide, from the menu or from a recap.
    fun open(step: GuideStep) {
        store.teach(step.id)
        touring = step == GuideStep.upgrade
        go(when (step) {
            GuideStep.upgrade -> Screen.cyberdeck
            GuideStep.campaign -> Screen.campaign
            GuideStep.daily -> Screen.dailySetup
            GuideStep.look -> Screen.loadout
            GuideStep.modifiers -> Screen.modifiers
        })
    }

    // A run or a shop may just have earned stars, a day of the streak or a threat level. The rap
    // sheet first: a level can bring a look too. Granting twice does nothing.
    LaunchedEffect(screen == Screen.menu, booting) {
        if (screen != Screen.menu || booting) { return@LaunchedEffect }
        RapDesk.review()
        val new = grantPrestige(store)
        if (new.isEmpty()) { return@LaunchedEffect }
        unlocked = new
        AudioEngine.play(Sfx.record)
        Haptics.success()
        delay(4000)
        unlocked = emptyList()
    }
    // Left open overnight: show the new day.
    LaunchedEffect(active) { if (active && screen == Screen.dailySetup) { day = DailyHack() } }

    // These screens bring their own picture.
    val playing = screen in setOf(Screen.breach, Screen.tutorial, Screen.classic, Screen.daily, Screen.protocol, Screen.campaign, Screen.loadout)
    if (!playing) {
        NeonBackdrop(0.31, screen == Screen.menu && !booting, if (booting) "boot" else screen)
        // Lists and small print need a calmer tunnel than the title does.
        val dim by animateFloatAsState(if (screen == Screen.menu) 0f else 0.6f, tween(300))
        Spacer(Modifier.fillMaxSize().drawBehind { drawRect(NeonTheme.background.copy(alpha = dim)) })
        // On the title the back button leaves the game, as everywhere on Android.
        OnBack(screen != Screen.menu) { menu() }
    }

    Crossfade(screen, Modifier.fillMaxSize(), tween(if (calm) 0 else 300)) { shown ->
        when (shown) {
            Screen.menu -> {
                val there by animateFloatAsState(if (booting) 0f else 1f, tween(400))
                Box(Modifier.alpha(there)) { SafeColumn { TitleScreen(store, ::go, ::open) } }
            }
            Screen.breach -> {
                val model = remember {
                    BreachModel.run(store.cyberdeck, modifiers = store.enabledModifiers, opening = store.needsOpening,
                        teaching = store.breachBestScore == 0, coaching = store.breachBestLayer < 5, known = store.breachSeenKinds,
                        onMeet = store::meetBreachKind, taught = store.campaign.taught, onTeach = store::teach) { run ->
                        val best = run.score > store.breachBestScore; val pays = store.runCreditMultiplier
                        val earned = store.recordBreach(run.score, run.layer, pays)
                        val charges = RapDesk.close(); val looks = store.celebrated(); val depth = store.breachBestLayer
                        BreachOutcome(earned, best, store.breachBestScore, looks,
                            nextLook(depth)?.let { (item, layer) -> NextLook(item, layer, depth) }, charges = charges, multiplier = pays, guide = store.guideStep)
                    }
                }
                BreachScreen(model, ::menu, onGuide = ::open, onEquip = { it.equip(store) })
            }
            Screen.modifiers -> SafeColumn { ModifiersScreen(store, { go(Screen.breach) }, ::menu) }
            Screen.tutorial -> {
                val model = remember { BreachModel.training() }
                BreachScreen(model, ::menu, AfterTraining({ go(Screen.breach) }, {
                    touring = true
                    go(Screen.cyberdeck)
                }) {
                    touring = true
                    go(Screen.loadout)
                })
            }
            Screen.classicIntro -> SafeColumn { ClassicIntro({
                store.teach(classicIntro)
                go(Screen.classic)
            }, ::menu) }
            Screen.classic -> GameScreen(store.cyberdeck, store.highScores.firstOrNull()?.score ?: 0, ::menu) { run ->
                val best = store.isHighScore(run.score); val earned = store.recordSession(run.score, System.currentTimeMillis())
                RapDesk.note(Tally.fevers, run.feversTriggered)
                if (run.feversTriggered >= Tally.classicRush) { RapDesk.note(Tally.feverRush) }
                RapDesk.note(Tally.classicStreak, run.bestCleanStreak)
                RapDesk.note(Tally.classicScore, run.score)
                SessionOutcome(earned, best, RapDesk.close())
            }
            Screen.dailySetup -> SafeColumn { DailyScreen(day, store.dailyBest(day.key), store.dailyStreak(day.key, day.yesterday), { go(Screen.daily) }, ::menu) }
            Screen.daily -> {
                val model = remember {
                    val today = day
                    BreachModel.run(store.cyberdeck, daily = today, teaching = store.breachBestScore == 0 && store.dailyBest(today.key) == 0,
                        known = store.breachSeenKinds, onMeet = store::meetBreachKind, taught = store.campaign.taught, onTeach = store::teach) { run ->
                        val kept = store.recordDaily(run.score, today); val charges = RapDesk.close()
                        BreachOutcome(kept.credits, kept.isBest, store.dailyBest(today.key), store.celebrated(), days = kept.streak,
                            share = today.shareText(run.score, run.layer, run.stats.bestChain, kept.streak, GameStore.shareURL), charges = charges)
                    }
                }
                BreachScreen(model, ::menu, onEquip = { it.equip(store) })
            }
            Screen.protocolSetup -> SafeColumn { ProtocolScreen(store.clearedJobs, seed, store.protocolBestScore, store.protocolBestLayer, { go(Screen.protocol) }, ::menu) }
            Screen.protocol -> {
                val model = remember {
                    BreachModel.protocol(store.clearedJobs, store.cyberdeck, seed, store.breachSeenKinds, store::meetBreachKind, store.campaign.taught, store::teach) { run ->
                        val best = run.score > store.protocolBestScore; val earned = store.recordProtocol(run.score, run.layer); val charges = RapDesk.close()
                        BreachOutcome(earned, best, store.protocolBestScore, store.celebrated(), charges = charges)
                    }
                }
                BreachScreen(model, ::menu, onEquip = { it.equip(store) })
            }
            Screen.campaign -> CampaignScreen(store, ::menu)
            Screen.cyberdeck -> SafeColumn { CyberdeckScreen(store, {
                store.teach(GuideStep.look.id)
                screen = Screen.loadout
            }.takeIf { touring }, ::menu) }
            Screen.loadout -> LoadoutScreen(store, { menu() }.takeIf { touring }, ::menu)
            Screen.scores -> SafeColumn { ScoresScreen(store, remember { DailyHack().key }, ::menu) }
            Screen.rapSheet -> SafeColumn { RapSheetScreen(store, ::menu) }
            Screen.codex -> SafeColumn { CodexScreen(::menu) }
            Screen.settings -> SafeColumn { SettingsScreen(store, { go(Screen.tutorial) }, { go(Screen.codex) }, ::menu) }
        }
    }

    // Over the menu's core, the one spot with nothing to read or press.
    val toast by animateFloatAsState(if (unlocked.isNotEmpty() && screen == Screen.menu && !booting) 1f else 0f, tween(400))
    if (toast > 0) { PrestigeToast(unlocked, Modifier.alpha(toast)) }
    if (booting) {
        BootSplash {
            booting = false
            // A new player starts at the lesson that opens the first run, not at a menu full of choices.
            if (screen == Screen.menu && store.arrival == Arrival.newcomer) { screen = Screen.breach }
            store.markGreeted()
            store.grantStarterCredits()
        }
    } else { RapBanner() }
}

/// New looks, with the sound that goes with them.
private fun GameStore.celebrated(): List<LoadoutItem> = grantPrestige(this).also { if (it.isNotEmpty()) { AudioEngine.play(Sfx.record) } }

/// Everything the player set or bought, put to work. Once, when the game starts.
fun GameStore.begin() {
    LoadoutItem.applyEquipped(this)
    RapDesk.open(this)
    Haptics.enabled = hapticsEnabled
    AudioEngine.musicVolume = musicVolume
    AudioEngine.sfxVolume = sfxVolume
    AudioEngine.enabled = soundEnabled
    // Each launch starts somewhere else in the list, or a short visit always hears the same track.
    AudioEngine.playlist = playlist(Random.nextLong().toULong(), Random.nextInt(4))
    AudioEngine.score = AudioEngine.score.copy(sector = AudioEngine.playlist.track())
}

// MARK: - Title

@Composable
private fun TitleScreen(store: GameStore, go: (Screen) -> Unit, open: (GuideStep) -> Unit) {
    val today = remember { DailyHack() }
    val streak = store.dailyStreak(today.key, today.yesterday); val next = store.guideStep
    val best = store.breachBestScore; val jobs = store.protocolBestScore; val on = store.enabledModifiers.size
    Column(Modifier.fillMaxSize().padding(20.dp, 10.dp), Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Wordmark(32.0)
                RapSheetChip(store.rapSheet) { go(Screen.rapSheet) }
            }
            CreditsLabel(store.cyberdeck.credits, Modifier.padding(top = 8.dp))
        }
        Spacer(Modifier.weight(1f))       // the core lives here
        NeonCTA("Jack in", Modifier.padding(bottom = 4.dp), if (best > 0) "Best ${best.grouped}" else "Breach") { go(Screen.breach) }
        Row(Modifier, Arrangement.spacedBy(10.dp)) {
            MenuTile("Campaign", "${store.campaignProgress}/${TakedownJob.all.size}", "flag.fill", NeonTheme.cyan, next, GuideStep.campaign) { open(GuideStep.campaign) }
            MenuTile("Modifiers", if (on == 0) "Off" else "$on on", "slider.horizontal.3", NeonTheme.cyan, next, GuideStep.modifiers) { open(GuideStep.modifiers) }
        }
        Row(Modifier, Arrangement.spacedBy(10.dp)) {
            MenuTile("Daily hack", if (streak > 0) "$streak day${if (streak == 1) "" else "s"}" else "Today", "calendar", NeonTheme.magenta, next, GuideStep.daily) { open(GuideStep.daily) }
            MenuTile("Protocol", if (jobs > 0) jobs.grouped else "Job run", "scope", NeonTheme.magenta) { go(Screen.protocolSetup) }
        }
        Row(Modifier, Arrangement.spacedBy(10.dp)) {
            MenuTile("Cyberdeck", "Upgrade", "cpu.fill", NeonTheme.gold, next, GuideStep.upgrade) {
                if (next == GuideStep.upgrade) { open(GuideStep.upgrade) } else { go(Screen.cyberdeck) }
            }
            MenuTile("Loadout", "Your look", "paintpalette.fill", NeonTheme.gold, next, GuideStep.look) { open(GuideStep.look) }
        }
        Row {
            Utility("Classic", "infinity") { go(Screen.classic) }
            Utility("Top runs", "trophy.fill") { go(Screen.scores) }
            Utility("Codex", "book.closed.fill") { go(Screen.codex) }
            Utility("Settings", "gearshape.fill") { go(Screen.settings) }
        }
    }
}

/// The way to the achievements, with who you are by now.
@Composable
private fun RapSheetChip(sheet: RapSheet, onClick: () -> Unit) {
    val fresh = sheet.unread.size
    Pressable(onClick, Modifier.wrapContentWidth(), label = "Rap sheet, achievements. ${sheet.count} of ${Charge.all.size}, $fresh new") {
        Box(Modifier.height(48.dp), Alignment.CenterStart) {
            Row(Modifier.height(36.dp).neonPanel(NeonTheme.gold, lit = fresh > 0, cut = 9.0).padding(horizontal = 12.dp).clearAndSetSemantics {},
                Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                val face = body(13, FontWeight.Bold)
                Icon("person.text.rectangle.fill", 14.0, NeonTheme.gold)
                Words("Rap sheet", face, NeonTheme.textPrimary, lines = 1)
                Words("${sheet.count}/${Charge.all.size}", face, NeonTheme.textDim, lines = 1)
                if (fresh > 0) { Words("$fresh new", face, NeonTheme.gold, lines = 1) }
            }
        }
    }
}

@Composable
private fun RowScope.Utility(label: String, icon: String, onClick: () -> Unit) {
    // As much room as the word asks for, so the four stand apart evenly.
    Pressable(onClick, Modifier.weight(label.length + 3.5f).height(48.dp)) {
        Box(contentAlignment = Alignment.Center) {
            IconWords(label, icon, body(13, FontWeight.SemiBold), NeonTheme.textPrimary.copy(alpha = 0.8f), shrink = 0.8)
        }
    }
}

/// One way into a mode or shop: icon, name, and the one fact worth knowing about it. When its
/// `step` is the thing to try `next`, it lights up and says so.
@Composable
private fun RowScope.MenuTile(label: String, detail: String, icon: String, color: Color, next: GuideStep? = null, step: GuideStep? = null, onClick: () -> Unit) {
    val lit = step != null && step == next
    Pressable(onClick, Modifier.weight(1f)) {
        Box(Modifier.neonPanel(color, lit)) {
            Row(Modifier.fillMaxWidth().padding(start = 12.dp, end = 8.dp, top = 10.dp, bottom = 10.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                Box(Modifier.width(24.dp), Alignment.Center) { Icon(icon, 17.0, color) }
                Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                    Words(label, body(15, FontWeight.Bold), NeonTheme.textPrimary, lines = 1, shrink = 0.75)
                    Words(if (lit) step.invite else detail, body(12, if (lit) FontWeight.Bold else FontWeight.Medium), if (lit) color else NeonTheme.textDim, lines = 1, shrink = 0.75)
                }
            }
            if (lit) { NextTag(color, Modifier.align(Alignment.TopEnd)) }
        }
    }
}

@Composable
private fun Wordmark(size: Double, tint: Color? = null, modifier: Modifier = Modifier) {
    val glow = listOf(Glow((tint ?: NeonTheme.cyan).copy(alpha = 0.8f), size * 0.35))
    Column(modifier.clearAndSetSemantics {
        contentDescription = "GRID_BREAKER"
        heading()
    }, Arrangement.spacedBy((-size * 0.12).dp)) {
        Words("GRID_", title(size), tint ?: NeonTheme.textPrimary, lines = 1, glows = glow)
        Words("BREAKER", title(size), tint ?: NeonTheme.cyan, lines = 1, glows = glow)
    }
}

/// Cold start: the camera falls down the tunnel while the wordmark locks together, then the
/// menu takes over the same picture. Tap to skip.
@Composable
private fun BootSplash(onDone: () -> Unit) {
    val calm = LocalCalm.current
    val split = remember { Animatable(if (calm) 0f else 26f) }; val progress = remember { Animatable(if (calm) 1f else 0f) }
    LaunchedEffect(Unit) {
        AudioEngine.play(Sfx.uiTap)
        launch { split.animateTo(0f, spring(0.6f, 158f)) }
        launch { progress.animateTo(1f, tween(1100, easing = FastOutSlowInEasing)) }
        delay(1250)
        onDone()
    }
    Box(Modifier.fillMaxSize().background(NeonTheme.background.copy(alpha = 0.35f)).pointerInput(Unit) { detectTapGestures { onDone() } }, Alignment.Center) {
        Column(verticalArrangement = Arrangement.spacedBy(22.dp)) {
            Box {
                Wordmark(54.0, NeonTheme.magenta, Modifier.graphicsLayer {
                    translationX = split.value * density
                    alpha = if (split.value > 0.5f) 0.7f else 0f
                })
                Wordmark(54.0, modifier = Modifier.graphicsLayer { translationX = -split.value * 0.4f * density })
            }
            SlantBar(NeonTheme.cyan, Modifier.size(240.dp, 8.dp), { progress.value.toDouble() }, Color.White.copy(alpha = 0.1f), 8.0)
        }
    }
}

/// A look you have earned: quiet, gold, gone by itself, and never in the way of a tap.
@Composable
private fun PrestigeToast(names: List<LoadoutItem>, modifier: Modifier) {
    var kept by remember { mutableStateOf(names) }
    if (names.isNotEmpty()) { kept = names }
    BoxWithConstraints(modifier.fillMaxSize()) {
        Column(Modifier.fillMaxWidth().padding(top = maxHeight * 0.31f - 36.dp, start = 24.dp, end = 24.dp).wrapContentWidth()
            .neonPanel(NeonTheme.gold, lit = true).padding(18.dp, 12.dp), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
            IconWords("Unlocked in Loadout", "star.fill", title(17), NeonTheme.gold, glows = neonGlow(NeonTheme.gold, 8.0))
            // An update can bring a whole row at once.
            Words(kept.take(3).joinToString(" · ") { it.fullName } + if (kept.size > 3) " and ${kept.size - 3} more" else "", body(13, FontWeight.SemiBold), NeonTheme.textPrimary, align = TextAlign.Center)
        }
    }
}

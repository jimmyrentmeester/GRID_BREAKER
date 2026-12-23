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
import java.util.Calendar
import kotlin.random.Random

enum class Screen { menu, breach, endlessSetup, endless, daily, orders, campaign, cyberdeck, cosmetics, scores, tutorial, codex, settings }

/// Today's board: a day key shared by all players, a seed made from it, and the day before for
/// the streak. All from one instant, so a run across midnight stays one day.
class Today(now: Calendar = Calendar.getInstance()) {
    val key = now.dayKey()
    val seed = (now[Calendar.YEAR] * 10000 + (now[Calendar.MONTH] + 1) * 100 + now[Calendar.DAY_OF_MONTH]).toULong()
    val yesterday = (now.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, -1) }.dayKey()

    private fun Calendar.dayKey() = "%04d-%02d-%02d".format(java.util.Locale.US, this[Calendar.YEAR], this[Calendar.MONTH] + 1, this[Calendar.DAY_OF_MONTH])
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
    var unlocked by remember { mutableStateOf(emptyList<String>()) }
    val calm = LocalCalm.current; val platform = LocalPlatform.current
    fun go(next: Screen) {
        AudioEngine.play(Sfx.uiTap)
        screen = next
    }
    fun menu() {
        touring = false
        screen = Screen.menu
    }

    // A run may just have earned stars or a day of the streak. Granting twice does nothing.
    LaunchedEffect(screen == Screen.menu) {
        if (screen != Screen.menu) { return@LaunchedEffect }
        val new = grantPrestige(store)
        if (new.isEmpty()) { return@LaunchedEffect }
        unlocked = new
        AudioEngine.play(Sfx.record)
        Haptics.success()
        delay(4000)
        unlocked = emptyList()
    }

    // These screens bring their own picture.
    val playing = screen in setOf(Screen.breach, Screen.tutorial, Screen.endless, Screen.daily, Screen.orders, Screen.campaign)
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
                Box(Modifier.alpha(there)) { SafeColumn { TitleScreen(store, ::go) } }
            }
            Screen.breach -> {
                val model = remember {
                    BreachModel.run(store.cyberdeck, store.breachBestScore == 0, store.breachSeenKinds, store::meetBreachKind) { run ->
                        val best = run.score > store.breachBestScore
                        BreachOutcome(store.recordBreach(run.score, run.layer), best, store.breachBestScore)
                    }
                }
                BreachScreen(model, ::menu)
            }
            Screen.tutorial -> {
                val model = remember { BreachModel.training() }
                BreachScreen(model, ::menu, AfterTraining({ go(Screen.breach) }, {
                    touring = true
                    go(Screen.cyberdeck)
                }) {
                    touring = true
                    go(Screen.cosmetics)
                })
            }
            Screen.endless -> GameScreen(TapMode.endless, store.cyberdeck, store.enabledModifiers, null, store.highScores.firstOrNull()?.score ?: 0, ::menu) { run ->
                val best = store.isHighScore(run.score)
                SessionOutcome(store.recordSession(run.score, System.currentTimeMillis(), store.runCreditMultiplier), best)
            }
            Screen.daily -> {
                val today = remember { Today() }
                GameScreen(TapMode.daily, store.cyberdeck, emptyList(), today.seed, store.dailyBest(today.key), ::menu) { run ->
                    val kept = store.recordDaily(run.score, today.key, today.yesterday)
                    kept.copy(shareText = GameStore.dailyShareText(today.key, run.score, run.bestCleanStreak, run.feversTriggered, kept.dailyStreak ?: 0))
                }
            }
            // Pays Credits, but its score cannot be compared with Endless, so it stays off that list.
            Screen.orders -> GameScreen(TapMode.orders, store.cyberdeck, emptyList(), null, 0, ::menu) { run ->
                SessionOutcome(store.recordProtocolRun(run.score), false)
            }
            Screen.campaign -> CampaignScreen(store, ::menu)
            Screen.endlessSetup -> SafeColumn { EndlessScreen(store, { go(Screen.endless) }, ::menu) }
            Screen.cyberdeck -> SafeColumn { CyberdeckScreen(store, { screen = Screen.cosmetics }.takeIf { touring }, ::menu) }
            Screen.cosmetics -> SafeColumn { CosmeticsScreen(store, { menu() }.takeIf { touring }, ::menu) }
            Screen.scores -> SafeColumn { ScoresScreen(store, remember { Today().key }, ::menu) }
            Screen.codex -> SafeColumn { CodexScreen(::menu) }
            Screen.settings -> SafeColumn { SettingsScreen(store, { go(Screen.tutorial) }, { go(Screen.codex) }, ::menu) }
        }
    }

    // Over the menu's core, the one spot with nothing to read or press.
    val toast by animateFloatAsState(if (unlocked.isNotEmpty() && screen == Screen.menu && !booting) 1f else 0f, tween(400))
    if (toast > 0) { PrestigeToast(unlocked, Modifier.alpha(toast)) }
    if (booting) { BootSplash { booting = false } }
}

/// Everything the player set or bought, put to work. Once, when the game starts.
fun GameStore.begin() {
    wearEquipped()
    Haptics.enabled = hapticsEnabled
    AudioEngine.musicVolume = musicVolume
    AudioEngine.sfxVolume = sfxVolume
    AudioEngine.enabled = soundEnabled
    // Each launch starts somewhere else in the list, or a short visit always hears the same track.
    AudioEngine.playlist = playlist(Random.nextLong().toULong(), Random.nextInt(4))
    AudioEngine.score = AudioEngine.score.copy(sector = AudioEngine.playlist.track())
    // The first run shows by itself how to play; the full tutorial stays in Settings.
    if (!starterCreditsGranted) {
        grantStarterCredits()
        markTutorialSeen()
    }
}

// MARK: - Title

@Composable
private fun TitleScreen(store: GameStore, go: (Screen) -> Unit) {
    val today = remember { Today() }
    val streak = store.dailyStreak(today.key, today.yesterday)
    val best = store.breachBestScore
    Column(Modifier.fillMaxSize().padding(20.dp, 10.dp), Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            Wordmark(32.0)
            CreditsLabel(store.cyberdeck.credits, Modifier.padding(top = 8.dp))
        }
        Spacer(Modifier.weight(1f))       // the core lives here
        NeonCTA("Jack in", Modifier.padding(bottom = 4.dp), if (best > 0) "Best ${best.grouped}" else "Breach") { go(Screen.breach) }
        Row(Modifier, Arrangement.spacedBy(10.dp)) {
            MenuTile("Campaign", "${store.campaignProgress}/${TakedownJob.all.size}", "flag.fill", NeonTheme.cyan) { go(Screen.campaign) }
            MenuTile("Endless", store.highScores.firstOrNull()?.score?.grouped ?: "Tap mode", "infinity", NeonTheme.cyan) { go(Screen.endlessSetup) }
        }
        Row(Modifier, Arrangement.spacedBy(10.dp)) {
            MenuTile("Daily hack", if (streak > 0) "$streak day${if (streak == 1) "" else "s"}" else "Today", "calendar", NeonTheme.magenta) { go(Screen.daily) }
            MenuTile("Protocol", "Orders", "scope", NeonTheme.magenta) { go(Screen.orders) }
        }
        Row(Modifier, Arrangement.spacedBy(10.dp)) {
            MenuTile("Cyberdeck", "Upgrade", "cpu.fill", NeonTheme.gold) { go(Screen.cyberdeck) }
            MenuTile("Cosmetics", "Restyle", "paintpalette.fill", NeonTheme.gold) { go(Screen.cosmetics) }
        }
        Row {
            Utility("Top runs", "trophy.fill") { go(Screen.scores) }
            Utility("Codex", "book.closed.fill") { go(Screen.codex) }
            Utility("Settings", "gearshape.fill") { go(Screen.settings) }
        }
    }
}

@Composable
private fun RowScope.Utility(label: String, icon: String, onClick: () -> Unit) {
    Pressable(onClick, Modifier.weight(1f).height(48.dp)) {
        Box(contentAlignment = Alignment.Center) {
            IconWords(label, icon, body(13, FontWeight.SemiBold), NeonTheme.textPrimary.copy(alpha = 0.8f), shrink = 0.8)
        }
    }
}

/// One way into a mode or shop: icon, name, and the one fact worth knowing about it.
@Composable
private fun RowScope.MenuTile(label: String, detail: String, icon: String, color: Color, onClick: () -> Unit) {
    Pressable(onClick, Modifier.weight(1f)) {
        Row(Modifier.neonPanel(color).padding(start = 12.dp, end = 8.dp, top = 10.dp, bottom = 10.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Box(Modifier.width(24.dp), Alignment.Center) { Icon(icon, 17.0, color) }
            Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                Words(label, body(15, FontWeight.Bold), NeonTheme.textPrimary, lines = 1, shrink = 0.75)
                Words(detail, body(12), NeonTheme.textDim, lines = 1, shrink = 0.75)
            }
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
private fun PrestigeToast(names: List<String>, modifier: Modifier) {
    var kept by remember { mutableStateOf(names) }
    if (names.isNotEmpty()) { kept = names }
    BoxWithConstraints(modifier.fillMaxSize()) {
        Column(Modifier.fillMaxWidth().padding(top = maxHeight * 0.31f - 36.dp, start = 24.dp, end = 24.dp).wrapContentWidth()
            .neonPanel(NeonTheme.gold, lit = true).padding(18.dp, 12.dp), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
            IconWords("Prestige unlocked", "star.fill", title(17), NeonTheme.gold, glows = neonGlow(NeonTheme.gold, 8.0))
            Words(kept.joinToString(" · "), body(13, FontWeight.SemiBold), NeonTheme.textPrimary, align = TextAlign.Center)
        }
    }
}

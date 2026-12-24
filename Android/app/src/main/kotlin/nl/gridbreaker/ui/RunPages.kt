package nl.gridbreaker.ui

import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import nl.gridbreaker.core.*

// The pages before a run that has a story to tell: the Daily hack, PROTOCOL, and a short word
// before the tap mode. What they show is what you get.

/// Heights for the example, largest first.
private val rooms = listOf(300.0, 240.0, 185.0, 140.0, 110.0)

/// Title, whatever fits in the middle, and the way in.
@Composable
private fun RunPage(title: String, detail: String, onPlay: () -> Unit, onBack: () -> Unit, trailing: @Composable () -> Unit,
    content: @Composable (Double) -> Unit) {
    Column(Modifier.fillMaxSize().padding(20.dp, 12.dp), Arrangement.spacedBy(12.dp)) {
        ScreenHeader(title, NeonTheme.magenta, trailing)
        FirstThatFits(rooms, Modifier.weight(1f), Alignment.Top) { example ->
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) { content(example) }
        }
        NeonCTA("Jack in", detail = detail, tint = NeonTheme.magenta, onClick = onPlay)
        TerminalButton("Back", NeonTheme.textDim, Modifier.fillMaxWidth(), onBack)
    }
}

@Composable
private fun RuleTitle(overline: String, name: String) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Words(overline, body(14, FontWeight.SemiBold), NeonTheme.magenta)
        Words(name, title(30), NeonTheme.textPrimary, Modifier.semantics { heading() }, lines = 1, shrink = 0.6, glows = listOf(Glow(NeonTheme.magenta, 16.0)))
    }
}

/// The page before a daily run: today's rule in a playing example and three steps, what the
/// rest of the week brings, and the score to beat. `best` is 0 before the first try today.
@Composable
fun DailyScreen(day: DailyHack, best: Int, streak: Int, onPlay: () -> Unit, onBack: () -> Unit) {
    val twist = day.twist; val job = twist.job
    // One example for whatever room the page finds, so that it does not start over.
    val example = remember(job) { job?.let(BreachModel::example) }
    val days = "$streak day${if (streak == 1) "" else "s"}"
    RunPage("Daily hack", if (best > 0) "Best ${best.grouped}" else "First try today", onPlay, onBack, {
        if (streak > 0) {
            IconWords(days, "calendar", body(16, FontWeight.Bold), NeonTheme.gold, Modifier.clearAndSetSemantics { contentDescription = "Streak: $days" })
        }
    }) { height ->
        // Days that borrow a rule from the campaign have an example; the others only change what spawns.
        if (job != null) { JobExample(example, false, NeonTheme.magenta, Modifier.height(height.dp)) }
        else {
            Box(Modifier.fillMaxWidth().height(height.dp), Alignment.Center) {
                Icon(twist.symbol, 62.0, if (twist == DailyTwist.gold) NeonTheme.gold else NeonTheme.magenta, glow = 22.0)
            }
        }
        RuleTitle("${twist.weekday}'s rule", twist.title)
        JobSteps(twist.steps, NeonTheme.magenta)
        Week(twist)
        Words("Same run and deck for all. Try as often as you like: your best score counts.", body(13), NeonTheme.textPrimary.copy(alpha = 0.75f))
    }
}

@Composable
private fun Week(today: DailyTwist) {
    val tomorrow = DailyTwist.entries[(today.ordinal + 1) % DailyTwist.entries.size]
    Column(Modifier.padding(vertical = 4.dp).clearAndSetSemantics { contentDescription = "Tomorrow: ${tomorrow.title}" }, Arrangement.spacedBy(6.dp)) {
        Row(Modifier, Arrangement.spacedBy(6.dp)) {
            for (item in DailyTwist.entries) {
                val on = item == today; val tint = if (on) NeonTheme.background else NeonTheme.textDim
                Column(Modifier.weight(1f).cutFill(if (on) NeonTheme.magenta else Color.White.copy(alpha = 0.06f), 6.0).padding(vertical = 6.dp),
                    Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
                    Icon(item.symbol, 14.0, tint)
                    Words(item.weekday.take(1), body(12, FontWeight.Bold), tint, lines = 1)
                }
            }
        }
        Words("Tomorrow: ${tomorrow.title}", body(13, FontWeight.SemiBold), NeonTheme.textDim)
    }
}

/// The page before a PROTOCOL run: the job it opens with, in a playing example and three steps,
/// how a run goes on from there, and the score to beat. The seed comes along into the run.
@Composable
fun ProtocolScreen(cleared: Set<Int>, seed: ULong, best: Int, layer: Int, onPlay: () -> Unit, onBack: () -> Unit) {
    val run = remember(seed) { BreachEngine(cleared, BreachDeck.starter, seed) }
    // The job as the campaign has it: the recorded example belongs to that one.
    val first = remember(run) { run.job?.let { TakedownJob.job(it.id) } ?: TakedownJob.all[0] }
    val example = remember(first) { BreachModel.example(first) }
    val jobs = run.contract?.pool?.size ?: 0; val all = TakedownJob.all.size
    RunPage("Protocol", if (best > 0) "Best ${best.grouped}" else "First run", onPlay, onBack, {
        if (layer > 0) {
            Words("Layer $layer", body(16, FontWeight.Bold), NeonTheme.gold, Modifier.clearAndSetSemantics { contentDescription = "Deepest layer: $layer" }, lines = 1)
        }
    }) { height ->
        JobExample(example, false, NeonTheme.magenta, Modifier.height(height.dp))
        RuleTitle("You start with", first.name)
        JobSteps(first.steps(emptySet()), NeonTheme.magenta)
        Column(Modifier.padding(top = 4.dp), Arrangement.spacedBy(6.dp)) {
            Fact("arrow.down.to.line", "Every layer is another job, with an exploit in between. Your RAM carries over.")
            Fact("eye.fill", "Every fourth layer is a boss. Beat it and its weapon is yours for the rest of the run.")
            Fact("flag.fill", if (jobs < all) "$jobs of $all jobs are in. Beat more in the Campaign to add them." else "All $jobs jobs of the Campaign are in.")
        }
    }
}

@Composable
private fun Fact(icon: String, text: String) {
    Row(Modifier.semantics(true) {}, Arrangement.spacedBy(8.dp)) {
        Box(Modifier.width(20.dp).padding(top = 1.dp), Alignment.TopCenter) { Icon(icon, 12.0, NeonTheme.gold) }
        Words(text, body(13), NeonTheme.textPrimary.copy(alpha = 0.85f))
    }
}

/// Remembered next to the other lessons once the page before the first Classic run was read.
const val classicIntro = "intro.classic"

/// Before the first Classic run. Whoever learned to draw lines would draw them there too.
@Composable
fun ClassicIntro(onPlay: () -> Unit, onBack: () -> Unit) {
    Column(Modifier.fillMaxSize().padding(24.dp), Arrangement.spacedBy(14.dp)) {
        ScreenHeader("Classic")
        Words("The original game. Here you tap, you don't draw.", body(16), NeonTheme.textPrimary)
        JobSteps(listOf("Tap a daemon before it fades. Every hit refills your RAM.", "Never tap a red firewall. It ends the run at once.",
            "Keep hitting without a miss to start Fever: double points."), NeonTheme.cyan)
        Spacer(Modifier.weight(1f))
        NeonCTA("Jack in", onClick = onPlay)
        TerminalButton("Back", NeonTheme.textDim, Modifier.fillMaxWidth(), onBack)
    }
}

// MARK: - What to try next

/// On a recap: the one thing to try next.
@Composable
fun GuideRow(step: GuideStep, onClick: () -> Unit) {
    val (name, icon, tint) = when (step) {
        GuideStep.upgrade -> Triple("Cyberdeck", "cpu.fill", NeonTheme.gold)
        GuideStep.campaign -> Triple("Campaign", "flag.fill", NeonTheme.cyan)
        GuideStep.daily -> Triple("Daily hack", "calendar", NeonTheme.magenta)
        GuideStep.look -> Triple("Loadout", "paintpalette.fill", NeonTheme.gold)
        GuideStep.modifiers -> Triple("Modifiers", "slider.horizontal.3", NeonTheme.cyan)
    }
    Pressable(onClick) {
        Row(Modifier.fillMaxWidth().neonPanel(tint, lit = true).padding(14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Box(Modifier.width(28.dp), Alignment.Center) { Icon(icon, 19.0, tint) }
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Words("Next: $name", body(15, FontWeight.Bold), NeonTheme.textPrimary)
                Words(step.pitch, body(13), NeonTheme.textPrimary.copy(alpha = 0.8f))
            }
            Icon("chevron.right", 13.0, tint)
        }
    }
}

/// Sits in the corner of the menu tile that is up next.
@Composable
fun NextTag(tint: Color, modifier: Modifier) =
    Words("Next", body(11, FontWeight.ExtraBold), NeonTheme.background, modifier.cutFill(tint, 0.0).padding(7.dp, 2.dp), lines = 1)

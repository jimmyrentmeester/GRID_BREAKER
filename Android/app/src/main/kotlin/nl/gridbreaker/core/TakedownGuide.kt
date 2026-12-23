package nl.gridbreaker.core

import org.json.JSONArray

// How TAKEDOWN explains itself: the steps in a briefing, the example that plays above them,
// what each boss defence does, and one line at the moment something happens for real.

/// How it is played, in the order you do it. A defence that is up can rule a step out.
fun TakedownJob.steps(up: Set<BossDefence> = setOf()): List<String> {
    when (rule) {
        courier -> return listOf("Start your line on IN.",
            "Run it through daemons. Each one makes the packet worth more.", "End on OUT. The packet sends itself.")
        tumbler -> return listOf("The big number is how many links the lock wants.",
            "Draw a line of exactly that length and let go.", "Stuck? A closed loop opens any lock.")
        lights -> return listOf("Two lights wander over the grid.",
            "Leave your fingertip in one for too long and your line is cut.",
            "Daemons in the light hit twice as hard. Grab them and get out.")
        argus -> return listOf("The eye chases your fingertip while you draw.",
            "Let go before its light settles on you, or it cuts your line. Keep lines short.",
            (if (up.contains(unblinking)) "It never blinks, so it never gives you a safe moment. Be quick." else "When it blinks it is blind for 2 seconds. Hits count double then."))
        infection -> return listOf("Red spores spread to the cells beside them.",
            "Draw a line of 4 or more that ends where it began. A closed loop burns all of them.",
            "Keep the red bar from filling up. 12 spores overrun you and cost 6 seconds.")
        dark -> return listOf("You only see what is near your line.",
            "Every few seconds a pulse shows the whole floor.", "Remember where the firewalls are, then draw.")
        brood -> return listOf("Start at the tail, the segment with the ring.",
            "Follow the body to its head. It holds still while you touch it.",
            "Take a whole body in one line and it counts double.")
        hydra -> return listOf("Start at the ringed tail and take the body apart from behind.",
            "The head is a firewall. Never touch it.",
            "Without a body its heart lies open for 7 seconds. Any line hits it for double.")
        pattern -> return listOf("Keys light up one after the other. Watch the order.",
            "They go dark. Draw through them in that same order.",
            "The last key opens the lock by itself. A wrong one costs a second.")
        interest -> return listOf("Gold bars count up from 1 to 8. After that they are gone.",
            "Draw through them while the number is high.", "Three or more bars in one line count double.")
        tripwire -> return listOf("A red lane means a trace is about to fire through your line.",
            "Hold on until your line flashes gold, then let go at once.",
            "Let go early and it hardly does damage. Too late and you are cut.")
        midas -> return listOf("The vault is shut. Watch the keys, then draw them in that order.",
            "Now it stands open for 7 seconds and daemons turn to gold. Every line does damage.",
            "It shuts again. Draw the next combination.")
        thaw -> return listOf("Ice fills the floor, block by block.",
            "Let a line go off beside it. One blast cracks the ice, the next one breaks it.",
            "Lines of 5 or more melt it at once. A full floor costs 6 seconds.")
        drift -> return listOf("Every row slides, one to the left, the next to the right.",
            "Touch a daemon and its row stands still for as long as you hold on.",
            "Link across rows to stop more of the floor.")
        snap -> return listOf("Frost along the edges is your warning. You have 1 second.",
            "When it freezes, keep holding your line and do not move.",
            "Sit it out and the line counts double. Move and it is cut.")
        zero -> return listOf("Every line of 3 or more makes it hotter, up to four times.",
            "The hotter it is, the harder you hit: up to three times as hard.",
            "Wait too long and it cools down. Cold, it heals.")
    }
}

/// What it does to you for as long as it is up.
val BossDefence.effect: String get() {
    when (this) {
        unblinking -> return "The eye never shuts, so there is no blink to hit it for double."
        shield -> return "Only a line as long as the number gets through. Or a closed loop."
        secondEye -> return "A second light wanders over the grid."
        venom -> return "The body leaves firewalls behind."
        dark -> return "You only see what is near your line."
        brood -> return "Hatchlings join in. Take them within 7 seconds or HYDRA eats them and heals."
        hidden -> return "The keys go dark after they have lit up."
        interest -> return "MIDAS heals for as long as the vault is shut."
        tripwires -> return "Traces fire through your line while you work."
        armour -> return "Ice soaks up part of every hit. Let lines go off beside it."
        drift -> return "The rows slide."
        snaps -> return "The floor freezes now and then. Hold still until it passes."
    }
}

/// A line of help at the moment it is about.
data class JobLesson(
    /// Remembered in the save: time only slows down for the first one.
    val id: String,
    val text: String,
    /// Something new in the fight, not a slip of the finger.
    var slows: Boolean = false,
    /// The boss is where you should look.
    var atBoss: Boolean = false,
    /// Worth saying every time, not just the first.
    var repeats: Boolean = true,
    /// Seconds in view.
    var lasts: Double = 5.0,
)

fun JobEvent.lesson(rule: TakedownJob.Rule): JobLesson? {
    when (this) {
        is JobEvent.PacketDropped -> {
            return JobLesson(id = "dropped", text = "Do not let go before OUT")
        }
        Jammed -> {
            return JobLesson(id = "jammed", text = "Wrong length. Match the number")
        }
        ShieldDown -> {
            return JobLesson(id = "shieldDown", text = "The shield is down. Hit it!", slows = true, atBoss = true)
        }
        ShieldUp -> {
            return JobLesson(id = "shieldUp", text = "Shield up. Match the number", slows = true, atBoss = true)
        }
        Blinked -> {
            return JobLesson(id = "blinked", text = "It blinks. Hits count double now", slows = true, atBoss = true)
        }
        is JobEvent.Overrun -> {
            return JobLesson(id = "overrun",
                text = (if (rule == infection) "Overrun. Burn them sooner" else "Frozen over. Melt it sooner"))
        }
        is JobEvent.Hatched -> {
            if (rule != TakedownJob.Rule.hydra) return null
            return JobLesson(id = "hatched", text = "A hatchling. Take it before HYDRA does", slows = true)
        }
        is JobEvent.Clanked -> {
            return JobLesson(id = "clanked", text = "Start at the tail, the one with the ring")
        }
        is JobEvent.Exposed -> {
            return JobLesson(id = "exposed", text = "The heart is open. Any line hits double", slows = true,
                atBoss = true)
        }
        is JobEvent.Regrown -> {
            return JobLesson(id = "regrown", text = "A new body. Start at the tail again", slows = true)
        }
        Fed -> {
            return JobLesson(id = "fed", text = "It ate the hatchling and healed", atBoss = true)
        }
        is JobEvent.WrongKey -> {
            return JobLesson(id = "wrongKey",
                text = (if (cell == null) "Finish the whole code in one line" else "Wrong key. Watch the order again"))
        }
        VaultOpened -> {
            return JobLesson(id = "vaultOpened", text = "It is open. Every line hits now", slows = true, atBoss = true)
        }
        VaultShut -> {
            return JobLesson(id = "vaultShut", text = "Shut. Draw the next combination", slows = true, atBoss = true)
        }
        Chill -> {
            return JobLesson(id = "chill", text = "Frost. Get ready to hold still", slows = true, lasts = 1.2)
        }
        Snapped -> {
            return JobLesson(id = "snapped", text = "Frozen. Do not move", lasts = 1.2)
        }
        is JobEvent.Thawed -> {
            if (!held) return null
            return JobLesson(id = "thawed", text = "Held it. This line counts double", lasts = 2.5)
        }
        is JobEvent.Burned -> {
            if (heat != 1) return null
            return JobLesson(id = "burned", text = "Hotter. Your next hits are stronger", atBoss = true,
                repeats = false)
        }
        is JobEvent.Cooled -> {
            return JobLesson(id = "cooled", text = "It cools down. Keep hitting", atBoss = true, repeats = false)
        }
        is JobEvent.Stage -> {
            return when (rule) {
                argus -> JobLesson(id = "stageArgus", text = "It hurts. Red lanes now aim at your finger",
                    slows = true, atBoss = true)
                midas -> JobLesson(id = "stageMidas", text = "It hurts. The next code is longer",
                    slows = true, atBoss = true)
                zero -> JobLesson(id = "stageZero", text = "It hurts. Traces now aim at your line",
                    slows = true, atBoss = true)
                else -> null
            }
        }
        else -> {
            return null
        }
    }
}

/// Why a line was lost to a rule of the campaign.
val BreachEvent.CutReason.lesson: String? get() {
    when (this) {
        light -> return "The light was on your fingertip too long"
        bite -> return "That was the head. Start at the tail"
        cold -> return "Hold still while it is frozen"
        BreachEvent.CutReason.overrun, wall, sweep -> return null
    }
}

/// A short recorded game for a briefing: a seed and the strokes of a finger, as corners of
/// [tick, x, y] with straight lines between them. The real engine plays it, so an example
/// can never show something the game does not do. Made by scripts/breach/takedown-demos.mjs.
data class TakedownDemo(
    val job: Int,
    val seed: ULong,
    val ticks: Int,
    val strokes: List<List<List<Double>>>,
) {

    companion object {
        val step = 1.0 / 60

        /// By job. The app fills it at launch, from the same file as on the iPhone.
        var all: Map<Int, TakedownDemo> = mapOf()

        fun read(json: String): Map<Int, TakedownDemo> {
            val list = JSONArray(json)
            return (0..<list.length()).map { list.getJSONObject(it) }.map { demo ->
                val strokes = demo.getJSONArray("strokes")
                TakedownDemo(demo.getInt("job"), demo.get("seed").toString().toULong(), demo.getInt("ticks"),
                    (0..<strokes.length()).map { s ->
                        val corners = strokes.getJSONArray(s)
                        (0..<corners.length()).map { c ->
                            val corner = corners.getJSONArray(c)
                            (0..<corner.length()).map(corner::getDouble)
                        }
                    })
            }.associateBy { it.job }
        }
    }
}

/// Plays a demo on an engine, one tick at a time.
class DemoPilot {
    val demo: TakedownDemo
    var tick: Int = 0
    /// Where the finger is, in cells; nil while it is off the glass.
    var finger: Touch? = null
    private var stroke: Int = 0
    private var corner: Int = 0

    constructor(demo: TakedownDemo) {  this.demo = demo }

    val isDone: Boolean get() = tick >= demo.ticks

    fun advance(engine: BreachEngine): List<BreachEvent> {
        tick += 1
        val events = engine.tick(TakedownDemo.step).toMutableList()
        finger = null
        val line = demo.strokes.getOrNull(stroke) ?: return events
        val first = line.first(); val last = line.last()
        if (tick < first[0].toInt()) return events
        while (corner < line.size - 1 && tick.toDouble() > line[corner + 1][0]) { corner += 1 }
        val a = line[corner]; val b = if (corner + 1 < line.size) line[corner + 1] else a
        if (tick == first[0].toInt()) {
            finger = Touch(a[1], a[2])
            events += engine.press(a[1], a[2])
        } else {
            val f = if (b[0] > a[0]) (tick.toDouble() - a[0]) / (b[0] - a[0]) else 0.0
            val x = a[1] + (b[1] - a[1]) * f; val y = a[2] + (b[2] - a[2]) * f
            finger = Touch(x, y)
            events += engine.move(x, y)
        }
        if (tick >= last[0].toInt()) {
            events += engine.release()
            stroke += 1
            corner = 0
        }
        return events
    }
}

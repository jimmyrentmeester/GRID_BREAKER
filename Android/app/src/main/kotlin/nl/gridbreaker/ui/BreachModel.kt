package nl.gridbreaker.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlin.math.*
import kotlin.random.Random
import nl.gridbreaker.core.*

/// What the save layer gives back after a finished run.
data class BreachOutcome(
    var creditsEarned: Int,
    var isBest: Boolean,
    var best: Int,
    /// Looks this run earned, or else the next one that depth brings.
    val unlocked: List<LoadoutItem> = listOf(),
    val next: NextLook? = null,
    /// Daily only: days in a row, and a result to send to friends.
    val days: Int? = null,
    val share: String? = null,
    /// What the run put on your rap sheet.
    val charges: List<Charge> = listOf(),
    /// What the run's modifiers did to the Credits.
    val multiplier: Double = 1.0,
    /// What a newcomer could try next.
    val guide: GuideStep? = null,
)

data class NextLook(val item: LoadoutItem, val layer: Int, val best: Int)

/// How a campaign job ended.
data class JobResult(
    val job: TakedownJob,
    val fullAlert: Boolean,
    val won: Boolean,
    val cuts: Int,
    val seconds: Double,
    /// 0...1: how much of the job got done.
    val progress: Double,
) {
    val stars: Int get() = job.stars(won, cuts, seconds)
}

/// Owns one BREACH session: feeds touches and time to the engine, and passes what
/// happened on to the scene, the speakers and the hand. Only the few values the HUD
/// shows are observable, so the screen is never rebuilt because of a spark.

class BreachModel {
    enum class Stage { playing, draft, over, trained }

    var stage by mutableStateOf(Stage.playing)
    var score by mutableStateOf(0)
    var layer by mutableStateOf(1)
    var isBoss by mutableStateOf(false)
    var ram by mutableStateOf(1.0)
    var ramSeconds by mutableStateOf(0)
    var heat by mutableStateOf(0.0)
    var feverOn by mutableStateOf(false)
    /// QUARANTINE only, a job without Fever: how many spores there are, in the place of the heat bar.
    var spores by mutableStateOf<Int?>(null)
    var exploits by mutableStateOf(listOf<Pair<BreachExploit, Int>>())
    var draft by mutableStateOf(listOf<BreachExploit>())
    var stats by mutableStateOf(BreachStats())
    var outcome by mutableStateOf<BreachOutcome?>(null)
    var tip by mutableStateOf("")
    val texts = mutableStateListOf<FloatingText>()
    /// Training: which lesson is on the board, nil in a real run.
    var lesson by mutableStateOf<Int?>(null)
    var lessonNote by mutableStateOf("")
    var lessonDone by mutableStateOf(false)
    /// The boards of the tutorial, or the few that open a first run.
    val lessons: List<BreachLesson>
    /// These lessons lead into a real run.
    val isOpening: Boolean
    /// The first-run tip that is showing now.
    var runTip by mutableStateOf<RunTip?>(null)
        private set
    /// Campaign and PROTOCOL: the job at hand. In the campaign `score` counts toward its goal.
    var job by mutableStateOf<TakedownJob?>(null)
        private set
    var weapon by mutableStateOf<StolenWeapon?>(null)
        private set
    /// PROTOCOL: how far the job is. `score` is that of the whole run there.
    var progress by mutableStateOf(0)
        private set
    /// PROTOCOL: the jobs beaten in the campaign, null in every other mode.
    val cleared: Set<Int>?
    val isProtocol: Boolean get() = cleared != null
    /// PROTOCOL: what comes after the draft.
    val upcoming: ProtocolRun.Turn? get() = snapshot.contract?.next
    /// The daily: today's rule and seed. A restart plays the very same run again.
    val daily: DailyHack?
    /// Handicaps chosen for this run. The daily has none: it is the same for everyone.
    val modifiers: List<RunModifier>
    private var held by mutableStateOf(false)
    var paused: Boolean
        get() = held
        set(value) {
            held = value
            if (value) { dropLine() }
            listen()            // no frames arrive while the stage stands still
        }

    val scene = BreachScene(BreachScene.Colors.equipped())
    private var engine: BreachEngine
    private var tempo: BreachTempo = BreachTempo()
    /// The state the HUD, the scene and the finger labels all read this frame.
    var snapshot: BreachSnapshot
    private val deck: BreachDeck
    private val record: (BreachSnapshot) -> BreachOutcome
    var loadout: TakedownLoadout
        private set
    private var onFinish: (BreachSnapshot, Double) -> Unit = { _, _ -> }
    /// Campaign and daily: lessons given before, and who to tell about a new one.
    private val taught: MutableSet<String>
    private var onTeach: (String) -> Unit = { _ -> }
    /// An example in a briefing: a recorded finger plays, without a sound or a word of help.
    private val demo: TakedownDemo?
    private var pilot: DemoPilot? = null
    private var demoTime: Double = 0.0
    private val isDemo: Boolean get() = pilot != null
    private var tauntIn: Double = 3.0
    /// Kinds that have been explained, in this run or an earlier one.
    private val known: MutableSet<BreachKind>
    private val onMeet: (BreachKind) -> Unit
    private var shownScore: Double = 0.0
    private var tipTime: Double = 0.0
    private var overIn: Double? = null
    private var warnedLow: Boolean = false
    private var wasSlow: Boolean = false
    private var teaching: Boolean
    /// First runs: say something about RAM, Fever and the like when they come up.
    private val coaching: Boolean
    private var isTraining: Boolean
    /// Takes notes for the rap sheet; nobody watches a lesson or an example.
    private var witness: Witness? = null
    /// Seconds until the next lesson (or the same one again) is laid out.
    private var lessonIn: Double? = null

    private constructor(engine: BreachEngine, deck: BreachDeck, job: TakedownJob? = null,
        loadout: TakedownLoadout = TakedownLoadout(), known: Set<BreachKind> = setOf(), onMeet: (BreachKind) -> Unit = {},
        taught: Set<String> = setOf(), onTeach: (String) -> Unit = {}, demo: TakedownDemo? = null,
        teaching: Boolean = false, coaching: Boolean = false, lessons: List<BreachLesson> = listOf(), isOpening: Boolean = false,
        daily: DailyHack? = null, modifiers: List<RunModifier> = listOf(), cleared: Set<Int>? = null, onFinish: (BreachSnapshot, Double) -> Unit = { _, _ -> },
        record: (BreachSnapshot) -> BreachOutcome = { BreachOutcome(0, false, 0) }) {
        this.engine = engine
        this.deck = deck
        this.job = job
        this.loadout = loadout
        weapon = loadout.weapon
        this.known = known.toMutableSet()
        this.onMeet = onMeet
        this.taught = taught.toMutableSet()
        this.onTeach = onTeach
        this.demo = demo
        this.teaching = teaching
        this.coaching = coaching
        this.lessons = lessons
        this.isOpening = isOpening
        this.daily = daily
        this.modifiers = modifiers
        this.cleared = cleared
        isTraining = lessons.isNotEmpty()
        this.onFinish = onFinish
        this.record = record
        pilot = demo?.let(::DemoPilot)
        snapshot = engine.snapshot
        scene.corp = job?.corp
        scene.showsFinger = demo != null
        scene.onCue = ::feel
        scene.onText = { texts.add(it) }
        begin()
        if (isTraining) { startLesson(0) }
    }

    companion object {
        private fun seed() = Random.nextLong().toULong()

        /// Offers the three exploits that explain themselves: amplifier, leech and deep buffer.
        private const val openingSeed = 2241uL

        fun run(deck: Cyberdeck, daily: DailyHack? = null, modifiers: List<RunModifier> = listOf(), opening: Boolean = false,
            teaching: Boolean, coaching: Boolean = false, known: Set<BreachKind>, onMeet: (BreachKind) -> Unit,
            taught: Set<String> = setOf(), onTeach: (String) -> Unit = {}, record: (BreachSnapshot) -> BreachOutcome): BreachModel {
            val installed = BreachDeck(deck)
            val handicaps = if (daily == null) modifiers else listOf()
            val engine = when {
                opening -> BreachEngine(seed = openingSeed, config = BreachConfig.training)
                daily != null -> BreachEngine(daily)
                else -> BreachEngine(seed = seed(), deck = installed, config = RunModifier.config(handicaps))
            }
            return BreachModel(engine, installed, known = known, onMeet = onMeet, taught = taught, onTeach = onTeach,
                teaching = teaching && !opening, coaching = coaching, lessons = if (opening) BreachLesson.opening else listOf(),
                isOpening = opening, daily = daily, modifiers = handicaps, record = record)
        }

        /// PROTOCOL: one job after another. The page before it already showed the first one, so it brings the seed.
        fun protocol(cleared: Set<Int>, deck: Cyberdeck, seed: ULong, known: Set<BreachKind>, onMeet: (BreachKind) -> Unit,
            taught: Set<String>, onTeach: (String) -> Unit, record: (BreachSnapshot) -> BreachOutcome): BreachModel {
            val installed = BreachDeck(deck)
            return BreachModel(BreachEngine(cleared, installed, seed), installed, known = known, onMeet = onMeet, taught = taught,
                onTeach = onTeach, cleared = cleared, record = record)
        }

        /// The tutorial: same stage, same engine, seven fixed boards.
        fun training() = BreachModel(BreachEngine(seed = 7uL, config = BreachConfig.training), BreachDeck.starter,
            lessons = BreachLesson.all)

        /// A campaign job. `onFinish` gets the last state, and how many seconds it took.
        fun job(job: TakedownJob, loadout: TakedownLoadout, known: Set<BreachKind>, onMeet: (BreachKind) -> Unit,
            taught: Set<String>, onTeach: (String) -> Unit, onFinish: (BreachSnapshot, Double) -> Unit) =
            BreachModel(BreachEngine(job, loadout, seed()), BreachDeck.starter, job, loadout, known, onMeet,
                taught, onTeach, onFinish = onFinish)

        /// The example of a job; null when there is none.
        fun example(job: TakedownJob): BreachModel? = TakedownDemo.all[job.id]?.let {
            BreachModel(BreachEngine(job, TakedownLoadout(), it.seed), BreachDeck.starter, job, demo = it)
        }
    }

    fun restart() {
        val job = job
        engine = when {
            cleared != null -> BreachEngine(cleared, deck, seed())
            job != null -> BreachEngine(job, loadout, seed())
            daily != null -> BreachEngine(daily)
            else -> BreachEngine(seed = seed(), deck = deck, config = RunModifier.config(modifiers))
        }
        AudioEngine.nextRun()
        begin()
        AudioEngine.play(Sfx.start)
    }

    /// Takes over what is equipped now.
    fun dress() {
        scene.colors = BreachScene.Colors.equipped()
        scene.wear = Wear.equipped()
    }

    /// PROTOCOL: the engine decides which job is on the board.
    private fun followJob() {
        val rule = snapshot.rule
        if (!isProtocol || rule == null) return
        job = rule.job
        weapon = rule.weapon
        loadout = TakedownLoadout(exploits = snapshot.exploits, weapon = rule.weapon, defences = rule.up)
        scene.beginJob(rule.job.corp)
    }

    private fun watch() {
        if (isDemo || isTraining) return
        RapDesk.beginRun()
        val kind = when {
            isProtocol -> Witness.Kind.Protocol
            job != null -> Witness.Kind.Job
            daily != null -> Witness.Kind.Daily
            else -> Witness.Kind.Breach(modifiers.size)
        }
        witness = Witness(kind, RapDesk.sheet.fork())
    }

    /// Before the run is banked, so that the recap knows about it.
    private fun testify(events: List<BreachEvent>, before: BreachSnapshot) {
        val witness = witness ?: return
        val filed = witness.see(events, before, snapshot, System.currentTimeMillis())
        val isOver = snapshot.phase == BreachPhase.over || snapshot.phase == BreachPhase.won
        if (filed.isNotEmpty() || isOver) { RapDesk.commit(witness.sheet.fork(), filed) }
    }

    private fun begin() {
        snapshot = engine.snapshot
        watch()
        dress()
        tempo = BreachTempo()
        stage = Stage.playing
        outcome = null
        overIn = null
        shownScore = 0.0
        texts.clear()
        warnedLow = false
        wasSlow = false
        tip = if (teaching) "Drag through the crystals, let go" else ""
        tipTime = if (teaching) Double.POSITIVE_INFINITY else 0.0
        runTip = null
        tauntIn = 3.0
        followJob()
        val job = job
        if (job != null) {
            tip = job.hint
            tipTime = 9.0
        } else if (daily != null && !teaching) {
            hint(daily.twist.hint, seconds = 9.0)
        }
        scene.showsHint = teaching
        scene.beginRun()
        refresh(0.0)
    }

    // MARK: Frame

    /// One display frame. Returns what the renderer should draw.
    fun frame(elapsed: Double): StageFrame {
        if (isDemo) { return demoFrame(elapsed) }
        var dt = 0.0
        if (!paused) {
            val moment = tempo.follow(snapshot); if (moment != null) { feel(moment) }
            dt = scene.warpTime(tempo.advance(elapsed).toDouble()).toDouble()
        }
        scene.slow = tempo.depth.toDouble()
        listen()
        if (dt > 0) {
            apply(engine.tick(dt))
            refresh(dt)
            meet()
        }
        return scene.frame(dt.toDouble(), snapshot)
    }

    /// The example runs a little slower than the game, waits a moment at the end and starts again.
    private fun demoFrame(elapsed: Double): StageFrame {
        val dt = scene.warpTime((elapsed * 0.85).toDouble()).toDouble()
        demoTime += dt
        while (demoTime >= TakedownDemo.step) {
            demoTime -= TakedownDemo.step
            val hand = pilot ?: break
            if (hand.isDone) {
                demoTime = -1.2
                pilot = DemoPilot(hand.demo)
                engine = BreachEngine(job!!, loadout, hand.demo.seed)
                begin()
                break
            }
            val events = hand.advance(engine)
            val side = scene.layout.cellSize(snapshot.columns); val board = scene.layout.board
            scene.finger = hand.finger?.let { Vec(board.minX + it.x * side, board.minY + it.y * side) }
            apply(events)
        }
        return scene.frame(dt.toDouble(), snapshot)
    }

    /// The soundtrack follows the run, and brakes when time does.
    private fun listen() {
        val audio = AudioEngine
        val depth = if (paused) 0.0 else tempo.depth
        val score = MusicScore.breach(snapshot, audio.playlist)
        audio.score = if (paused) score.paused() else score
        audio.slow = depth
        if (depth > 0.6) { wasSlow = true }
        if (wasSlow && depth < 0.45) {
            wasSlow = false
            if (!paused && snapshot.phase == BreachPhase.play) { audio.play(Sfx.speedUp) }
        }
    }

    /// The first time a new kind is on the board, time slows down to show what it does.
    private fun meet() {
        if (lesson != null || teaching || runTip != null || snapshot.phase != BreachPhase.play || tempo.isActive(BreachTempo.Moment.meeting)) return
        val node = snapshot.nodes.firstOrNull {
            it.kind !in known && it.kind.introduction != null && it.lifeFraction > 0.6
        } ?: return
        known.add(node.kind)
        onMeet(node.kind)
        slowDown(BreachTempo.Moment.meeting)
        scene.introduce(node)
        hint(node.kind.introduction!!)
    }

    private fun slowDown(moment: BreachTempo.Moment) {
        val deep = tempo.depth > 0.4
        if (!(tempo.start(moment) && !deep)) return
        AudioEngine.play(Sfx.slowDown)
    }

    private fun apply(events: List<BreachEvent>) {
        val before = snapshot
        snapshot = engine.snapshot
        if (events.isEmpty()) return
        scene.handle(events, snapshot)
        if (isDemo) return
        testify(events, before)
        events.forEach(::feel)
        judge(events)
    }

    private fun refresh(dt: Double) {
        val s = snapshot
        // A boss can heal, so in the campaign the count may also go down.
        val job = job
        val points = (if (job == null || isProtocol) s.score else s.coreMax - s.core).toDouble()
        shownScore = if (abs(points - shownScore) < 1) points else shownScore + (points - shownScore) * min(1.0, dt * 13)
        // A write of the same value updates nothing.
        score = shownScore.rounded().toInt()
        progress = s.coreMax - s.core
        layer = s.layer
        isBoss = s.isBoss
        ram = (s.ramFraction * 300).rounded() / 300
        ramSeconds = max(0.0, s.ram).let(::ceil).toInt()
        spores = if (job?.rule == TakedownJob.Rule.infection) s.sporeCount else null
        val warmth = if (s.fever > 0) min(1.0, s.fever / s.feverMax) else s.heat
        heat = (warmth * 200).rounded() / 200
        feverOn = s.fever > 0
        exploits = BreachExploit.entries.mapNotNull { e -> s.exploits[e]?.let { e to it } }

        if (s.phase == BreachPhase.play) {
            val low = s.ramFraction < 0.25
            if (low && !warnedLow) { AudioEngine.play(Sfx.ramLow) }
            if (low != warnedLow && (low || s.ramFraction > 0.35)) { warnedLow = low }
        }
        if (teaching && s.stats.bestChain >= 3) {
            teaching = false
            scene.showsHint = false
            tipTime = 0.0
            if (daily != null) { hint(daily.twist.hint, seconds = 9.0) }
        }
        if (tipTime > 0) {
            tipTime -= dt
        } else {
            tip = ""
            runTip = null
            coach(s, dt)
        }
        advanceLesson(dt)
        if (job != null && job.isBoss && s.phase == BreachPhase.play && dt > 0) {
            tauntIn -= dt
            if (tauntIn <= 0) {
                tauntIn = between(11, 18)
                scene.taunt(job.corp.taunts.random(), job.corp.tint)
            }
        }
        val left = overIn; if (left != null) {
            overIn = left - dt
            if (left - dt <= 0) {
                overIn = null
                stage = Stage.over
                if (job != null && !isProtocol) { onFinish(s, engine.clock) }
            }
        }
    }

    // MARK: Touch

    fun touchBegan(point: Vec) {
        if (!(!paused && stage == Stage.playing)) return
        val g = scene.layout.grid(point, snapshot.columns)
        if (g.y <= -0.4) return
        scene.finger = point
        apply(engine.press(g.x, g.y))
    }

    fun touchMoved(point: Vec) {
        if (!(!paused && stage == Stage.playing && scene.finger != null)) return
        val g = scene.layout.grid(point, snapshot.columns)
        scene.finger = point
        apply(engine.move(g.x, g.y))
    }

    fun touchEnded() {
        if (scene.finger == null) return
        if (!paused && stage == Stage.playing) { apply(engine.release()) }
        scene.finger = null
    }

    /// A system gesture, a call or the pause button took the finger away: no penalty.
    fun dropLine() {
        engine.cancelTouch()
        snapshot = engine.snapshot
        scene.finger = null
    }

    // MARK: The opening

    /// Straight to the run, without the lessons. The ghost finger still shows the verb.
    fun skipOpening() {
        if (!isOpening || lesson == null) return
        dropLine()
        startFirstRun(null)
    }

    /// The clocks start. What the player picked in the last lesson comes along.
    private fun startFirstRun(exploit: BreachExploit?) {
        lesson = null
        lessonIn = null
        lessonDone = false
        lessonNote = ""
        isTraining = false
        teaching = exploit == null
        onTeach(BreachLesson.openingID)
        engine = BreachEngine(seed = seed(), deck = deck, config = RunModifier.config(modifiers))
        if (exploit != null) {
            engine.install(exploit)
            // The lessons went around these, so there is no need to stop for one again.
            if (known.add(BreachKind.firewall)) { onMeet(BreachKind.firewall) }
        }
        begin()
        scene.announce("LAYER 1", false)
    }

    // MARK: Training

    private fun startLesson(index: Int) {
        lesson = index
        lessonNote = ""
        lessonDone = false
        scene.showsHint = index == 0
        layOut()
    }

    private fun layOut() {
        val lesson = lesson ?: return
        val l = lessons[lesson]
        engine.setUp(l.nodes, l.sweepRow, l.ram, l.coreLeft)
        snapshot = engine.snapshot
    }

    private fun judge(events: List<BreachEvent>) {
        val lesson = lesson ?: return
        if (lessonDone || stage != Stage.playing) return
        val passed = lessons[lesson].verdict(events) ?: return
        lessonDone = passed
        lessonNote = if (passed) "" else lessons[lesson].retry
        // The last lesson ends in the draft, which the engine opens by itself.
        if (passed && lesson == lessons.size - 1) { return }
        lessonIn = if (passed) 1.5 else 1.0
    }

    private fun advanceLesson(dt: Double) {
        val lesson = lesson ?: return
        if (stage != Stage.playing) return
        val left = lessonIn; if (left != null) {
            lessonIn = left - dt
            if (left - dt > 0) return
            lessonIn = null
            if (lessonDone) { startLesson(lesson + 1) } else { layOut() }
        } else if (!lessonDone && lessons[lesson].sweepRow != null && snapshot.sweeps.isEmpty()) {
            lessonIn = 0.7     // the trace passed without a line in its way: send another
        }
    }

    // MARK: Draft

    fun level(exploit: BreachExploit): Int = snapshot.exploits[exploit] ?: 0

    fun pick(index: Int) {
        if (stage != Stage.draft) return
        val chosen = draft.getOrNull(index)
        val events = engine.pick(index)
        if (events.isEmpty()) return
        AudioEngine.play(Sfx.install)
        AudioEngine.play(Sfx.dive)
        Haptics.success()
        stage = Stage.playing
        draft = listOf()
        if (isOpening && lesson != null) {
            startFirstRun(chosen)
            return
        }
        scene.beginLayer()
        apply(events)
        followJob()
        refresh(0.0)
        if (lesson != null) {
            stage = Stage.trained
            return
        }
        if (snapshot.isBoss) { AudioEngine.play(Sfx.warden) }
        val job = job
        if (isProtocol && job != null) {
            tauntIn = 3.0
            scene.announce(job.name, job.isBoss)
            hint(job.hint, seconds = 9.0)
            return
        }
        scene.announce((if (snapshot.isBoss) "WARDEN" else "LAYER ${snapshot.layer}"), snapshot.isBoss)
        if (snapshot.core < snapshot.coreMax) { scene.announceOverkill(1 - snapshot.coreFraction) }
        if (snapshot.layer == 3 && daily?.twist != DailyTwist.wires) { hint("Red lane: let go at the last moment") }
    }

    /// The rules of the campaign, and of the day, explain themselves when they show up. The first time you get
    /// a slow moment to look, after that only the words.
    private fun teach(lesson: JobLesson) {
        val isNew = taught.add(lesson.id)
        if (!(isNew || lesson.repeats)) return
        hint(lesson.text, seconds = lesson.lasts)
        if (!isNew) return
        onTeach(lesson.id)
        if (lesson.slows) { slowDown(BreachTempo.Moment.meeting) }
        if (lesson.atBoss) { scene.pointAtCore() }
    }

    /// The next tip of a first run, as soon as it is about something on screen.
    private fun coach(run: BreachSnapshot, dt: Double) {
        if (!coaching || teaching || lesson != null || dt <= 0 || overIn != null) return
        val next = RunTip.next(run, taught) ?: return
        taught.add(next.id)
        onTeach(next.id)
        hint(next.text)
        runTip = next
        if (next == RunTip.ram) { slowDown(BreachTempo.Moment.meeting) }
    }

    private fun hint(text: String, seconds: Double = 5.0) {
        runTip = null
        tip = text
        tipTime = seconds
    }

    // MARK: Sound and touch feedback, all from events

    /// Sounds come from where they happen on the board.
    private fun side(cell: Int): Double = AudioEngine.pan(cell, snapshot.columns)

    private fun feel(event: BreachEvent) {
        val audio = AudioEngine
        when (event) {
            is BreachEvent.Linked -> {
                val cell = event.cell
                val kind = event.kind
                val count = event.count
                audio.play(Sfx.link, step = count - 1, pan = side(cell))
                when (kind) {
                    BreachKind.armored -> audio.play(Sfx.linkArmored, pan = side(cell))
                    BreachKind.cache -> audio.play(Sfx.linkCache, pan = side(cell))
                    BreachKind.worm -> audio.play(Sfx.linkWorm, pan = side(cell))
                    else -> {}
                }
                Haptics.decodeStreak(count, 7, snapshot.fever > 0)
            }
            is BreachEvent.Cracked, is BreachEvent.Ghosted -> {
                val cell = if (event is BreachEvent.Cracked) event.cell else (event as BreachEvent.Ghosted).cell
                audio.play(Sfx.crack, pan = side(cell))
                Haptics.impact(Haptics.Tap.rigid, strength = 0.7)
            }
            is BreachEvent.Corrupted -> {
                val cell = event.cell
                audio.play(Sfx.corrupt, pan = side(cell))
            }
            is BreachEvent.SweepWarning -> {
                audio.play(Sfx.sweepWarn)
                Haptics.impact(Haptics.Tap.soft, strength = 0.6)
            }
            is BreachEvent.SweepFired -> {
                audio.play(Sfx.sweepFire)
            }
            is BreachEvent.Cut -> {
                val reason = event.reason
                audio.play(Sfx.cut)
                Haptics.error()
                val line = reason.lesson; if (line != null) { hint(line) }
            }
            is BreachEvent.Detonated -> {
                val blast = event.value
                if (blast.clutch) {
                    audio.play(Sfx.clutch)
                    Haptics.success()
                    slowDown(BreachTempo.Moment.clutch)
                }
            }
            BreachEvent.FeverStarted -> {
                audio.play(Sfx.fever)
                Haptics.success()
            }
            BreachEvent.FeverEnded -> {
                audio.play(Sfx.feverEnd)
            }
            BreachEvent.Rebooted -> {
                audio.play(Sfx.powerUp)
                Haptics.success()
            }
            BreachEvent.DraftReady -> {
                audio.play(Sfx.draft)
                draft = snapshot.draft
                stage = Stage.draft
            }
            BreachEvent.GameOver -> {
                audio.play(Sfx.gameOver)
                Haptics.error()
                // Banked right away: quitting during the last slow second must not cost the run.
                stats = snapshot.stats
                outcome = record(snapshot)
                overIn = 0.55
                tempo.start(BreachTempo.Moment.gameOver)
            }
            is BreachEvent.Job -> {
                feel(event.value)
            }
            is BreachEvent.Spawned, is BreachEvent.Faded, is BreachEvent.Hopped, is BreachEvent.Breached,
            is BreachEvent.LayerStarted -> {
            }
        }
    }

    /// What a campaign rule reports, on the sounds and taps the game already has.
    private fun feel(event: JobEvent) {
        val audio = AudioEngine
        snapshot.rule?.let { event.lesson(it.job.rule) }?.let(::teach)
        when (event) {
            is JobEvent.Stasis -> {
                audio.play(Sfx.powerUp)
                Haptics.success()
            }
            is JobEvent.PacketDropped -> {
                val cell = event.cell
                audio.play(Sfx.miss, pan = side(cell))
            }
            is JobEvent.Delivered -> {
                audio.play(Sfx.install)
                Haptics.success()
            }
            is JobEvent.Click -> {
                audio.play(Sfx.count)
                Haptics.impact(Haptics.Tap.rigid, strength = 1.0)
            }
            JobEvent.Jammed, is JobEvent.WrongKey -> {
                audio.play(Sfx.miss)
                Haptics.impact(Haptics.Tap.soft, strength = 0.9)
            }
            JobEvent.Blinked, JobEvent.ShieldDown -> {
                audio.play(Sfx.powerUp)
                Haptics.success()
            }
            JobEvent.ShieldUp, JobEvent.VaultShut, JobEvent.Fed -> {
                audio.play(Sfx.corrupt)
            }
            JobEvent.Ping -> {
                audio.play(Sfx.uiTap)
                Haptics.impact(Haptics.Tap.soft, strength = 0.5)
            }
            is JobEvent.Overrun -> {
                audio.play(Sfx.cut)
                Haptics.error()
            }
            is JobEvent.Hatched -> {
                val cell = event.cell
                audio.play(Sfx.linkWorm, pan = side(cell))
            }
            is JobEvent.Clanked, is JobEvent.Chipped -> {
                val cell = if (event is JobEvent.Clanked) event.cell else (event as JobEvent.Chipped).cell
                audio.play(Sfx.crack, pan = side(cell))
                Haptics.impact(Haptics.Tap.rigid, strength = 0.6)
            }
            is JobEvent.Exposed, JobEvent.VaultOpened -> {
                audio.play(Sfx.milestone)
                Haptics.success()
            }
            is JobEvent.Regrown, is JobEvent.Stage -> {
                audio.play(Sfx.warden)
                Haptics.impact(Haptics.Tap.rigid, strength = 1.0)
            }
            is JobEvent.KeyShown -> {
                val cell = event.cell
                val step = event.step
                audio.play(Sfx.link, step = step * 2 - 1, pan = side(cell))
                Haptics.impact(Haptics.Tap.light, strength = 0.6)
            }
            is JobEvent.Froze -> {
                val cell = event.cell
                audio.play(Sfx.linkArmored, volume = 0.5, pan = side(cell))
            }
            is JobEvent.Melted -> {
                val cell = event.cell
                audio.play(Sfx.decodeArmored, pan = side(cell))
                Haptics.impact(Haptics.Tap.medium, strength = 0.8)
            }
            JobEvent.Chill -> {
                audio.play(Sfx.sweepWarn)
                Haptics.impact(Haptics.Tap.soft, strength = 0.8)
            }
            JobEvent.Snapped -> {
                audio.play(Sfx.slowDown)
                Haptics.impact(Haptics.Tap.rigid, strength = 1.0)
            }
            is JobEvent.Thawed -> {
                val held = event.held
                audio.play(if (held) Sfx.clutch else Sfx.speedUp)
                if (held) { Haptics.success() }
            }
            JobEvent.Won -> {
                audio.play(Sfx.win)
                onFinish(snapshot, engine.clock)
            }
            JobEvent.EyeOpened, JobEvent.Slithered, JobEvent.Drifted, is JobEvent.Burned, is JobEvent.Cooled -> {
            }
        }
    }

    private fun feel(moment: BreachTempo.Moment) {
        when (moment) {
            BreachTempo.Moment.lastChance -> {
                scene.announce("LAST CHANCE", true)
                Haptics.impact(Haptics.Tap.rigid, strength = 1.0)
            }
            else -> {
                Haptics.impact(Haptics.Tap.soft, strength = 0.8)
            }
        }
        AudioEngine.play(Sfx.slowDown)
    }

    private fun feel(cue: BreachScene.Cue) {
        if (isDemo) return
        when (cue) {
            is BreachScene.Cue.Pop -> {
                AudioEngine.play(if (tempo.depth > 0.4) Sfx.popSlow else Sfx.pop, cue.index, side(cue.cell))
                Haptics.impact(if (cue.index >= 4) Haptics.Tap.rigid else Haptics.Tap.medium,
                    0.55 + 0.45 * (cue.index + 1) / max(1, cue.count))
            }
            is BreachScene.Cue.Finale -> slowDown(if (cue.breached) BreachTempo.Moment.closeIn else BreachTempo.Moment.blast)
            BreachScene.Cue.CoreHit -> AudioEngine.play(Sfx.coreHit)
            BreachScene.Cue.Overkill -> {
                AudioEngine.play(Sfx.coreHit)
                Haptics.impact(Haptics.Tap.rigid, 1.0)
            }
            BreachScene.Cue.CoreBreached -> {
                tempo.start(BreachTempo.Moment.breach)
                AudioEngine.play(Sfx.coreBreach)
                Haptics.success()
            }
        }
    }

    /// The screen has played it.
    fun drop(text: FloatingText) { texts.remove(text) }
}

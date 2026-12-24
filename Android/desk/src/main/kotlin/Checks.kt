import nl.gridbreaker.core.*
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.math.abs

// Replays the recorded games of the reference engine (scripts/breach) through the Kotlin
// rules and demands the same state at every checkpoint. The iPhone app is held to the same
// recordings (scripts/enginecheck), so a pass means both phones play the same game.

private var failures = 0
private fun check(ok: Boolean, message: String) {
    if (!ok) {
        failures += 1
        println("  FAIL $message")
    }
}

private fun close(a: Double, b: Double) = abs(a - b) < 1e-9
private fun JSONArray.rows(): List<List<Double>> =
    (0..<length()).map { i -> getJSONArray(i).let { row -> (0..<row.length()).map(row::getDouble) } }
private fun JSONArray.objects(): List<JSONObject> = (0..<length()).map(::getJSONObject)
private fun JSONArray.texts(): List<String> = (0..<length()).map(::getString)

fun runChecks(root: String): Boolean {
    breach(JSONObject(File(root, "scripts/enginecheck/breach_golden.json").readText()))
    takedown(JSONObject(File(root, "scripts/enginecheck/takedown_golden.json").readText()))
    daily(JSONObject(File(root, "scripts/enginecheck/daily_golden.json").readText()))
    protocol(JSONObject(File(root, "scripts/enginecheck/protocol_golden.json").readText()))
    demos(File(root, "App/GRID_BREAKER/takedown_demos.json").readText())
    lessons()
    campaign()
    modifiers()
    startExploits()
    fittingRooms()
    rapSheet()
    newcomers()
    saves()
    taps()
    println(if (failures == 0) "PASS" else "FAILED ($failures)")
    return failures == 0
}

private fun play(engine: BreachEngine, op: List<Double>, dt: Double): List<BreachEvent> = when (op[0].toInt()) {
    0 -> (0..<op[1].toInt()).flatMap { engine.tick(dt) }
    1 -> engine.press(op[1], op[2])
    2 -> engine.move(op[1], op[2])
    3 -> engine.release()
    else -> engine.pick(op[1].toInt())
}

private fun breach(golden: JSONObject) {
    val dt = golden.getDouble("dt")
    for (run in golden.getJSONArray("runs").objects()) {
        val d = run.getJSONObject("deck")
        val deck = BreachDeck(d.getDouble("ramBonus"), d.getDouble("linkBonus"), d.getInt("ghosts"), d.getDouble("feverBonus"))
        val engine = BreachEngine(run.get("seed").toString().toULong(), deck)
        val name = "BREACH seed ${run.get("seed")}"
        val ops = run.getJSONArray("ops").rows()
        replay(name, ops, run.getJSONArray("checks").rows(), { play(engine, it, dt) }) {
            listOf(engine.score, engine.layer, engine.core, engine.nodes.size, engine.chain.size,
                engine.ram, engine.heat, engine.stats.cuts).map { it.toDouble() }
        }
        val f = run.getJSONObject("final"); val s = engine.stats
        check(engine.score == f.getInt("score") && engine.layer == f.getInt("layer")
            && close(engine.clock, f.getDouble("clock")) && s.bestChain == f.getInt("bestChain")
            && s.circuits == f.getInt("circuits") && s.fevers == f.getInt("fevers")
            && s.cuts == f.getInt("cuts") && s.clutches == f.getInt("clutches"), "$name: final state differs")
        println("  $name: ${ops.size} inputs, layer ${engine.layer}, score ${engine.score}")
    }

    // A run so deep that every exploit is maxed out must still dive on, with an empty draft.
    val config = BreachConfig(drain = 0.0, holdDrain = 0.0, coreBase = 1.0, coreGrowth = 1.0, bossFactor = 1.0)
    val deep = BreachEngine(11uL, config = config)
    val levels = BreachExploit.entries.sumOf { it.maxLevel }
    var guard = 0
    while (deep.layer < levels + 4 && deep.phase != BreachPhase.over && guard++ < 400_000) {
        deep.tick(1.0 / 60)
        if (deep.phase == BreachPhase.draft) deep.pick(0)
        val node = deep.nodes.firstOrNull { it.kind == BreachKind.daemon }
        if (deep.phase != BreachPhase.play || node == null) continue
        deep.press(node.cell % deep.columns + 0.5, node.cell / deep.columns + 0.5)
        deep.release()
    }
    check(deep.layer == levels + 4, "stuck at layer ${deep.layer} once the exploits run out")
}

private fun replay(name: String, ops: List<List<Double>>, checks: List<List<Double>>,
    play: (List<Double>) -> Unit, state: () -> List<Double>) {
    var next = 0
    var drifted = false
    for ((i, op) in ops.withIndex()) {
        play(op)
        if (drifted || next >= checks.size || checks[next][0].toInt() != i + 1) continue
        val want = checks[next++].drop(1)
        val have = state()
        if (want.zip(have).any { (a, b) -> !close(a, b) }) {
            drifted = true
            check(false, "$name drifts at step ${i + 1}: expected $want, got $have")
        }
    }
    check(next == checks.size || drifted, "$name: $next of ${checks.size} checkpoints seen")
}

private fun takedown(golden: JSONObject) {
    val dt = golden.getDouble("dt")
    val runs = golden.getJSONArray("runs").objects()
    for (run in runs) {
        val job = TakedownJob.job(run.getInt("job"))!!
        val levels = run.getJSONObject("exploits")
        val loadout = TakedownLoadout(
            levels.keys().asSequence().associate { BreachExploit.valueOf(it) to levels.getInt(it) },
            if (run.isNull("weapon")) null else StolenWeapon.valueOf(run.getString("weapon")),
            run.getJSONArray("defences").texts().map(BossDefence::valueOf).toSet())
        val engine = BreachEngine(job, loadout, run.get("seed").toString().toULong())
        val name = "${job.name} seed ${run.get("seed")}"
        replay(name, run.getJSONArray("ops").rows(), run.getJSONArray("checks").rows(), { play(engine, it, dt) }) {
            val hash = engine.nodes.fold(7) { a, b -> (a * 31 + b.cell * 7 + b.id) % 1_000_003 }
            listOf(engine.core, engine.nodes.size, engine.chain.size, engine.ram, engine.heat,
                engine.stats.cuts, hash).map { it.toDouble() }
        }
        val f = run.getJSONObject("final")
        check((engine.phase == BreachPhase.won) == f.getBoolean("won") && engine.core == f.getInt("core")
            && close(engine.clock, f.getDouble("clock")) && close(engine.ram, f.getDouble("ram"))
            && engine.stats.cuts == f.getInt("cuts") && engine.stats.bestChain == f.getInt("bestChain"),
            "$name: final state differs")
    }
    check(runs.map { it.getInt("job") }.toSet().size == 16, "every job is covered")
    println("  TAKEDOWN: ${runs.size} games, ${runs.sumOf { it.getJSONArray("ops").length() }} inputs")
}

/// The hash the recordings keep of a board.
private fun hash(engine: BreachEngine) = engine.nodes.fold(7) { a, b -> (a * 31 + b.cell * 7 + b.id) % 1_000_003 }
private fun JSONArray.lists(): List<List<String>> = (0..<length()).map { getJSONArray(it).texts() }

/// Every rule of the day, and the calendar behind it.
private fun daily(golden: JSONObject) {
    val dt = golden.getDouble("dt")
    val runs = golden.getJSONArray("runs").objects()
    for (run in runs) {
        val twist = DailyTwist.entries[run.getInt("twist")]
        val engine = BreachEngine(run.get("seed").toString().toULong(), twist)
        val name = "${twist.title} ${run.get("seed")}"
        val drafts = mutableListOf<List<String>>()
        var won = false
        replay(name, run.getJSONArray("ops").rows(), run.getJSONArray("checks").rows(), { op ->
            for (event in play(engine, op, dt)) {
                if (event == BreachEvent.DraftReady) drafts.add(engine.draft.map { it.name })
                if (event == BreachEvent.Job(JobEvent.Won)) won = true
            }
        }) {
            listOf(engine.score, engine.layer, engine.core, engine.nodes.size, engine.chain.size, engine.ram,
                engine.heat, engine.stats.cuts, hash(engine)).map { it.toDouble() }
        }
        val f = run.getJSONObject("final"); val s = engine.stats
        check((engine.phase == BreachPhase.over) == f.getBoolean("over") && engine.score == f.getInt("score")
            && engine.layer == f.getInt("layer") && close(engine.clock, f.getDouble("clock")) && close(engine.ram, f.getDouble("ram"))
            && s.cuts == f.getInt("cuts") && s.clutches == f.getInt("clutches") && s.bestChain == f.getInt("bestChain"),
            "$name: final state differs")
        check(drafts == run.getJSONArray("drafts").lists(), "$name: other exploits on offer")
        check(!won && engine.job == null && engine.snapshot.job == null, "$name: a daily is never a campaign job")
    }
    check(runs.map { it.getInt("twist") }.toSet().size == DailyTwist.entries.size, "every daily rule is recorded")
    println("  DAILY: ${runs.size} games, ${runs.sumOf { it.getJSONArray("ops").length() }} inputs")

    // The next layer opens the same way, whatever happened in the one before.
    fun opening(ticks: Int): List<Int> {
        val engine = BreachEngine(20261223uL, DailyTwist.swarm)
        repeat(ticks) { engine.tick(1.0 / 60) }
        engine.enterLayer()
        repeat(120) { engine.tick(1.0 / 60) }
        return engine.nodes.flatMap { listOf(it.cell, it.kind.ordinal) }
    }
    check(opening(200) == opening(20), "layer 2 opens the same for everyone")
    fun day(text: String) = DailyHack(java.time.LocalDate.parse(text))
    for (twist in DailyTwist.entries) check(day("2026-12-${21 + twist.ordinal}").twist == twist, "${twist.weekday} is ${twist.title}")
    check(day("2026-12-23").key == "2026-12-23" && day("2026-12-23").seed == 20261223uL, "key and seed of a day")
    check(day("2027-01-01").yesterday == "2026-12-31" && day("2028-03-01").yesterday == "2028-02-29", "the day before")
}

/// Runs of campaign jobs: recorded games, then what the mode promises.
private fun protocol(golden: JSONObject) {
    val dt = golden.getDouble("dt")
    val runs = golden.getJSONArray("runs").objects()
    for (run in runs) {
        val d = run.getJSONObject("deck")
        val deck = BreachDeck(d.getDouble("ramBonus"), d.getDouble("linkBonus"), d.getInt("ghosts"), d.getDouble("feverBonus"))
        val cleared = run.getJSONArray("cleared").let { list -> (0..<list.length()).map(list::getInt).toSet() }
        val engine = BreachEngine(cleared, deck, run.get("seed").toString().toULong())
        val name = "PROTOCOL seed ${run.get("seed")}"
        val drafts = mutableListOf<List<String>>()
        fun onBoard() = Triple(engine.job?.id, engine.coreMax, engine.rule!!.up.map { it.name }.sorted())
        val jobs = mutableListOf(onBoard())
        replay(name, run.getJSONArray("ops").rows(), run.getJSONArray("checks").rows(), { op ->
            val promised = engine.contract?.next?.job?.id
            val events = play(engine, op, dt)
            if (op[0].toInt() == 4) {
                jobs.add(onBoard())
                check(promised == engine.job?.id, "$name: the job that was announced is the one that comes")
            }
            if (BreachEvent.DraftReady in events) drafts.add(engine.draft.map { it.name })
            check(BreachEvent.Job(JobEvent.Won) !in events, "$name: a job never ends the run")
        }) {
            listOf(engine.score, engine.contract!!.depth, engine.core, engine.nodes.size, engine.chain.size, engine.ram,
                engine.heat, engine.stats.cuts, hash(engine)).map { it.toDouble() }
        }
        val f = run.getJSONObject("final")
        check((engine.phase == BreachPhase.over) == f.getBoolean("over") && engine.score == f.getInt("score")
            && engine.snapshot.layer == f.getInt("layer") && close(engine.clock, f.getDouble("clock"))
            && close(engine.ram, f.getDouble("ram")) && engine.stats.cuts == f.getInt("cuts")
            && engine.stats.bestChain == f.getInt("bestChain")
            && engine.contract?.weapon?.name == (if (f.isNull("weapon")) null else f.getString("weapon")), "$name: final state differs")
        check(drafts == run.getJSONArray("drafts").lists(), "$name: other exploits on offer")
        check(jobs == run.getJSONArray("jobs").objects().map {
            Triple(it.getInt("id"), it.getInt("goal"), it.getJSONArray("up").texts().sorted())
        }, "$name: other jobs, goals or defences")
    }
    println("  PROTOCOL: ${runs.size} games, ${runs.sumOf { it.getJSONArray("ops").length() }} inputs")

    // Runs that win every job at once.
    fun tour(cleared: Set<Int>, seed: Int): List<Triple<TakedownJob, Int, StolenWeapon?>> {
        val engine = BreachEngine(cleared, BreachDeck.starter, seed.toULong())
        return List(16) {
            val rule = engine.rule!!
            engine.planContract()
            engine.finishContract()
            engine.nextContract()
            Triple(rule.job, rule.up.size, rule.weapon)
        }
    }
    for (seed in 1..20) {
        val short = tour(setOf(), seed); val long = tour(TakedownJob.all.map { it.id }.toSet(), seed)
        for (tour in listOf(short, long)) for ((i, turn) in tour.withIndex()) {
            check(turn.first.isBoss == (i % 4 == 3), "a boss every fourth layer")
            check(turn.first.isBoss || turn.second == 0, "only bosses have defences")
        }
        check(short.all { it.first.id in ProtocolRun.open }, "a new player only meets HALCYON")
        check(listOf(3, 7, 11, 15).map { long[it].second } == listOf(0, 1, 2, 3), "every boss keeps one more defence")
        check(long.filter { !it.first.isBoss }.map { it.first.id }.toSet().size == 12, "every job comes by before one returns")
        check(short.zipWithNext().all { (a, b) -> a.first.id != b.first.id }, "never the same job twice in a row")
        check(short[3].third == null && short[4].third == StolenWeapon.overseer, "a beaten boss hands over its weapon")
    }
    val clean = BreachEngine(setOf(), BreachDeck.starter, 1uL); val cut = BreachEngine(setOf(), BreachDeck.starter, 1uL)
    clean.finishContract()
    cut.stats.cuts += 1
    cut.finishContract()
    check(clean.score == 625 && cut.score == 500, "points of the first job: ${clean.score} and ${cut.score}")
    val started = BreachEngine(setOf(), BreachDeck(start = BreachExploit.buffer), 1uL)
    check(started.exploits == mapOf(BreachExploit.buffer to 1) && started.ramMax == TakedownJob.baseConfig.ramBase + 5
        && started.ram == started.ramMax, "the start exploit is installed")
}

private fun modifiers() {
    val plain = BreachConfig(); val all = RunModifier.entries
    check(RunModifier.creditMultiplier(listOf()) == 1.0 && close(RunModifier.creditMultiplier(all), 2.8), "what modifiers pay")
    check(RunModifier.config(listOf()) == plain, "no modifiers change nothing")
    val stacked = RunModifier.config(all)
    check(stacked.heatPerLink == 0.0 && close(stacked.drain, plain.drain * 1.4) && stacked.baseLife < plain.baseLife
        && stacked.minLife < plain.minLife && stacked.firewallMax > plain.firewallMax, "modifiers stack")
    check(RunModifier.from(listOf("noFever", "blitz", "suddenDrain", "doubleFirewalls")).isEmpty(), "old tap switches are ignored")
    check(RunModifier.from(all.map { it.id }) == all, "ids survive a save")
    fun seconds(mods: List<RunModifier>): Double {
        val engine = BreachEngine(3uL, config = RunModifier.config(mods))
        while (engine.phase == BreachPhase.play) engine.tick(1.0 / 60)
        return engine.clock
    }
    check(abs(seconds(listOf()) / seconds(listOf(RunModifier.suddenDrain)) - 1.4) < 0.01, "a drained run is 1.4 times as short")
    fun offersSurge(mods: List<RunModifier>) = (0..<200).any {
        BreachExploit.surge in BreachEngine(it.toULong(), config = RunModifier.config(mods)).rollDraft()
    }
    check(offersSurge(listOf()) && !offersSurge(listOf(RunModifier.noFever)), "no Surge without Fever")
}

private fun startExploits() {
    val deck = Cyberdeck(start = CyberdeckUpgrade.ram, ramLevel = CyberdeckUpgrade.ram.maxLevel - 1)
    check(BreachDeck(deck).start == null, "an unfinished track gives no start exploit")
    deck.ramLevel += 1
    check(BreachDeck(deck).start == BreachExploit.buffer, "a finished RAM track starts with Deep buffer")
    val bare = BreachEngine(3uL)
    for (upgrade in CyberdeckUpgrade.entries) {
        val engine = BreachEngine(3uL, BreachDeck(start = upgrade.startExploit))
        check(engine.exploits == mapOf(upgrade.startExploit to 1), "${upgrade.title} installs ${upgrade.startExploit.title}")
        check(engine.ramMax == bare.ramMax + (if (upgrade == CyberdeckUpgrade.ram) 5 else 0) && engine.ram == engine.ramMax, "${upgrade.title}: RAM is full")
        check(engine.layerGhosts == (if (upgrade == CyberdeckUpgrade.shield) 1 else 0), "${upgrade.title}: ghosts of layer 1")
        check(!upgrade.detail.contains("null") && upgrade.cumulativeEffect(2).isNotEmpty(), upgrade.title)
    }
    check(CyberdeckUpgrade.ram.cumulativeEffect(2) == "+3s in Breach, +8s in the tap modes", CyberdeckUpgrade.ram.cumulativeEffect(2))
    check(CyberdeckUpgrade.salvage.cumulativeEffect(1) == "+10% Credits", CyberdeckUpgrade.salvage.cumulativeEffect(1))
    val feats = Feats(stars = 23, dailyStreak = 6, breachLayer = 11, bosses = setOf(Corp.halcyon), threat = 3)
    check(!Prestige.Stars(24).met(feats) && Prestige.Stars(23).met(feats) && !Prestige.DailyStreak(7).met(feats)
        && Prestige.BreachLayer(8).met(feats) && !Prestige.Boss(Corp.helix).met(feats) && Prestige.Boss(Corp.halcyon).met(feats)
        && Prestige.ThreatLevel(3).met(feats) && !Prestige.ThreatLevel(4).met(feats), "earned looks")
    check(Prestige.BreachLayer(8).progressLabel(feats) == "Layer 8/8" && Prestige.Stars(24).progressLabel(feats) == "23/24★",
        "labels of earned looks")
}

/// The board of the Loadout screen plays itself.
private fun fittingRooms() {
    var room = fittingRoom(4uL)
    val hand = LoadoutHand(4uL)
    var lines = 0; var cuts = 0
    val kinds = mutableSetOf<Int>()
    repeat(60 * 90) {
        for (event in room.tick(1.0 / 60) + hand.advance(1.0 / 60, room)) {
            if (event is BreachEvent.Cut) cuts += 1
            if (event is BreachEvent.Detonated) lines += 1
        }
        room.nodes.forEach { kinds.add(it.kind.ordinal) }
        if (room.phase == BreachPhase.draft) room = fittingRoom(5uL)
    }
    check(lines > 20 && cuts <= 3, "the hand draws lines ($lines, $cuts cut)")
    check(kinds.containsAll((0..4).toList()) && room.phase != BreachPhase.over && room.layer == 3, "every kind shows up, for ever")
}

private fun rapSheet() {
    val all = Charge.all
    check(all.size == 49 && all.map { it.id }.toSet().size == 49, "49 charges")
    check(all.sumOf { it.bounty } >= Threat.all.last().bounty, "the highest threat can be reached")
    check(all.map { it.tally }.toSet().size == Tally.entries.size, "every tally counts for something")
    val sheet = RapSheet()
    sheet.raise(Tally.layer, 12)
    sheet.raise(Tally.layer, 3)
    check(sheet.settle(5).map { it.id } == listOf("layer6", "layer12") && sheet.settle(6).isEmpty(), "each is filed once")
    check(sheet.bounty == 2_000 && sheet.threat.level == 1 && sheet.unread.size == 2, "bounty of two charges")
    val other = sheet.fork()
    other.add(3_000, Tally.links)
    other.settle(9)
    check(sheet[Tally.links] == 0, "a fork lives its own life")
    sheet.unread.clear()
    sheet.merge(other)
    check(sheet.unread == mutableSetOf("links3k") && sheet[Tally.links] == 3_000 && sheet.threat.level == 2, "merging keeps the most")
    check(sheet.nearest(3).map { it.id } == listOf("layer15", "links25k"), "nearest: ${sheet.nearest(3).map { it.id }}")
    val save = SaveData(breachBestLayer = 6, dailyStreak = 3)
    save.rapSheet.read(save)
    check(save.rapSheet.settle(1).map { it.id }.toSet() == setOf("breach1", "layer6", "streak3"), "an old save is read")

    // The goals are paced: a good first run brings a few, not a flood.
    fun watched(modifiers: Int, stats: BreachStats, vararg events: BreachEvent): Set<String> {
        val game = BreachEngine(1uL).snapshot
        return Witness(Witness.Kind.Breach(modifiers), RapSheet()).see(events.toList(), game, game.copy(stats = stats), 1).map { it.id }.toSet()
    }
    check(watched(0, BreachStats(fevers = 4, cuts = 2, clutches = 3), BreachEvent.FeverStarted, BreachEvent.Ghosted(0), BreachEvent.LayerStarted(6)) ==
        setOf("firstfever", "failsafe", "layer6"), "a good first run brings a few")
    check(watched(0, BreachStats(fevers = 12), BreachEvent.LayerStarted(10)) == setOf("layer6", "clean10", "firstfever", "feverloop"), "twelve fevers, no cut")

    // A bot that takes the nearest daemons, watched for a while.
    val engine = BreachEngine(7uL); val hand = LoadoutHand(3uL)
    val witness = Witness(Witness.Kind.Breach(0), RapSheet())
    val filed = mutableListOf<String>()
    repeat(60 * 60) {
        val before = engine.snapshot
        val events = engine.tick(1.0 / 60) + hand.advance(1.0 / 60, engine) + (if (engine.phase == BreachPhase.draft) engine.pick(0) else listOf())
        filed += witness.see(events, before, engine.snapshot, 1).map { it.id }
    }
    check("breach1" in filed && filed.size == filed.toSet().size && witness.sheet[Tally.links] == engine.stats.links,
        "the witness writes down what it saw: $filed")
}

private fun newcomers() {
    check(Arrival.of(SaveData()) == Arrival.newcomer, "nobody has played yet")
    check(Arrival.of(SaveData(starterCreditsGranted = true)) == Arrival.regular && Arrival.of(SaveData(greeted = 2)) == Arrival.regular, "known players")
    val save = SaveData()
    check(GuideStep.next(save) == null, "no advice before the first run")
    save.breachBestScore = 100
    check(GuideStep.next(save) == GuideStep.campaign, "no upgrade without Credits")
    save.cyberdeck.credits = 100
    check(GuideStep.next(save) == GuideStep.upgrade, "first an upgrade")
    save.cyberdeck.ramLevel = 1
    save.takedown.attempts = 1
    save.dailyStreakDay = "2026-12-23"
    save.takedown.taught.add(GuideStep.look.id)
    check(GuideStep.next(save) == null, "modifiers wait for layer 4")
    save.breachBestLayer = 4
    check(GuideStep.next(save) == GuideStep.modifiers, "then modifiers")
    check(RunTip.entries.all { it.text.length <= 38 }, "tips fit on one line")
}

/// Builds 1 and 2 are on phones: their saves must keep loading.
private fun saves() {
    val old = readSave("""{"ownedTrailIDs": ["void"], "equippedTrailID": "void", "enabledModifierIDs": ["blitz"], "cyberdeck": {"ramLevel": 8, "start": "warp"}}""")!!
    check(old.ownedCoreIDs == mutableListOf("data") && old.equippedCoreID == "data" && old.cyberdeck.start == null, "an old save starts plain")
    check(old.equippedTrailID == "void" && "void" in old.ownedTrailIDs && old.cyberdeck.ramLevel == 8, "what was bought stays")
    check(RunModifier.from(old.enabledModifierIDs).isEmpty(), "an old switch stays off")
    val full = SaveData(ownedCoreIDs = mutableListOf("data", "argus"), equippedCoreID = "argus", protocolBestScore = 9,
        protocolBestLayer = 3, greeted = 2, breachBestLayer = 9)
    full.cyberdeck.start = CyberdeckUpgrade.shield
    full.rapSheet.rules.add(4)
    full.rapSheet.read(full)
    full.rapSheet.settle(1_700_000_000_000)
    check(readSave(full.toJson()) == full, "a save comes back the way it went")
}

/// The examples in the briefings: every job has one, and it shows the job done right.
private fun demos(json: String) {
    val demos = TakedownDemo.read(json)
    for (job in TakedownJob.all) {
        check(job.steps().size == 3, "${job.name} explains itself in three steps")
        val demo = demos[job.id]
        if (demo == null) { check(false, "${job.name} has no example"); continue }
        val engine = BreachEngine(job, TakedownLoadout(), demo.seed); val pilot = DemoPilot(demo)
        var good = 0; var slips = 0
        while (!pilot.isDone) {
            for (event in pilot.advance(engine)) when (event) {
                is BreachEvent.Detonated -> if (event.value.good) good += 1 else slips += 1
                is BreachEvent.Cut -> slips += 1
                is BreachEvent.Job -> when (event.value) {
                    is JobEvent.Jammed, is JobEvent.WrongKey, is JobEvent.PacketDropped,
                    is JobEvent.Clanked, is JobEvent.Overrun -> slips += 1
                    else -> {}
                }
                else -> {}
            }
            engine.snapshot
        }
        check(good >= 3 && slips == 0 && engine.phase == BreachPhase.play,
            "${job.name}: the example has $good good lines and $slips slips")
    }
}

/// The tutorial: every lesson can be done by drawing through its daemons in order.
private fun lessons() {
    val paths = listOf(listOf(4, 5, 6), listOf(0, 1, 6, 11, 14, 13), listOf(4, 1, 6, 10), listOf(8, 5, 6),
        listOf(5, 6, 10, 9, 5), listOf(8, 9, 10, 11), listOf(0, 5, 10, 13))
    for ((lesson, path) in BreachLesson.all.zip(paths)) {
        val engine = BreachEngine(1uL, config = BreachConfig.training)
        engine.setUp(lesson.nodes, lesson.sweepRow, lesson.ram, lesson.coreLeft)
        val events = mutableListOf<BreachEvent>()
        for ((i, cell) in path.withIndex()) {
            val x = cell % 4 + 0.5; val y = cell / 4 + 0.5
            events += if (i == 0) engine.press(x, y) else engine.move(x, y)
        }
        if (lesson.goal == BreachLesson.Goal.Clutch) while (!engine.snapshot.clutchOpen) events += engine.tick(1.0 / 60)
        events += engine.release()
        check(lesson.verdict(events) == true, "lesson ${lesson.title} cannot be done")
    }
}

private fun campaign() {
    check(TakedownJob.all.map { it.id } == (1..16).toList(), "ids run from 1 to 16")
    for (corp in Corp.entries) {
        check(corp.jobs.size == 3 && corp.boss.isBoss, "${corp.label} has three jobs and a boss")
        check(corp.jobs.mapNotNull { it.defence }.toSet().size == 3, "${corp.label}: each job takes its own defence")
    }
    val save = TakedownSave(); val argus = Corp.halcyon.boss; val first = Corp.halcyon.jobs[0]
    check(save.loadout(argus).defences.size == 3, "a boss starts with every defence")
    check(save.bank(first, 2, false), "a first win is a first win")
    check(!save.bank(first, 1, false), "and only once")
    check(save.stars(first) == 2, "a worse run never takes a star")
    check(save.loadout(argus).defences == setOf(BossDefence.shield, BossDefence.secondEye), "a job takes its defence offline")
    check(!save.bank(argus, 0, false) && save.weapons.isEmpty(), "a lost fight gives nothing")
    save.bank(argus, 1, false)
    check(save.weapons == listOf(StolenWeapon.overseer) && save.weapon == StolenWeapon.overseer, "a beaten boss gives its weapon")
    check(save.loadout(argus, true).defences.size == 3, "full alert brings every defence back")
    check(save.loadout(Corp.helix.jobs[0]).defences.isEmpty(), "a job has no defences")
    val offer = save.offer(Corp.helix.jobs[0])
    check(offer.size == 3 && offer.toSet().size == 3, "three different exploits on offer")
    save.keep(BreachExploit.reboot, Corp.helix)
    check(save.exploits(Corp.helix) == mapOf(BreachExploit.reboot to 1) && save.exploits(Corp.aurum).isEmpty(), "loot stays in its corp")
    for (n in 0..<40) {
        save.attempts = n
        check(BreachExploit.reboot !in save.offer(Corp.helix.jobs[1]), "maxed exploits are not offered")
    }
    val data = SaveData(takedown = save, musicVolume = 0.3)
    data.cyberdeck.credits = 77
    data.insertScore(12, 5)
    data.breachSeenKinds.add(2)
    check(readSave(data.toJson()) == data, "the save survives a round trip")
    val odd = readSave("""{"takedown":{"stars":[3],"weapon":"laser","loot":7},"highScores":[4,{"score":9}],"musicVolume":"x"}""")!!
    check(odd.takedown.stars.size == 16 && odd.takedown.stars[0] == 3 && odd.takedown.weapon == null
        && odd.takedown.loot.isEmpty() && odd.highScores.size == 1 && odd.musicVolume == 0.85, "bad fields cost only themselves")
    check(readSave("nonsense") == null, "nonsense is not a save")
}

/// The tap modes, played by a quick bot with a slip now and then.
private fun taps() {
    val modes = mapOf("endless" to GameConfig.endless(), "protocol" to GameConfig.protocolMode(), "flow" to GameConfig.chill())
    for ((name, config) in modes) {
        var best = 0; var seen = setOf<String>()
        for (seed in 1..30) {
            fun run(): Pair<Int, Double> {
                val engine = GridEngine(config, seed = seed.toULong()); val hand = SeededRNG(seed.toULong())
                var wait = 0.0
                while (!engine.isGameOver && engine.snapshot.elapsed < 240) {
                    val events = engine.tick(1.0 / 60).toMutableList()
                    wait -= 1.0 / 60
                    if (wait <= 0) {
                        val nodes = engine.snapshot.nodes.filter { it.type != NodeType.firewallBomb }
                        val node = nodes.minByOrNull { (it.setOrder ?: 0) * 100 + it.expiresAt.coerceAtMost(1e6) }
                        val cell = if (hand.index(40) == 0) hand.index(engine.gridSize.cellCount) else node?.cellIndex
                        if (cell != null) { events += engine.handleTap(cell); wait = 0.24 }
                    }
                    seen = seen + events.map { it::class.simpleName!! }
                }
                return engine.score to engine.snapshot.elapsed
            }
            val once = run()
            check(once == run(), "$name seed $seed plays the same twice")
            best = maxOf(best, once.first)
        }
        check(best > 20, "$name: the bot scores at most $best")
        println("  $name: best $best, saw ${seen.size} kinds of events")
        if (name == "protocol") check("DmzPurged" in seen && "DaemonSetCompleted" in seen, "PROTOCOL shows both objectives")
        if (name == "endless") check("GridExpanded" in seen && "FeverStarted" in seen && "PowerUpCollected" in seen, "Endless shows its events: $seen")
    }
}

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
    demos(File(root, "App/GRID_BREAKER/takedown_demos.json").readText())
    lessons()
    campaign()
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

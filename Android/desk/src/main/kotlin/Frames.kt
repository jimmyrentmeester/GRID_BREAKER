import nl.gridbreaker.core.*
import nl.gridbreaker.ui.*
import java.io.File

/// Pictures of the stage as numbers, for the shader check in a browser: uniforms, then quads.
fun writeFrames(repo: String, folder: String) {
    TakedownDemo.all = TakedownDemo.read(File(repo, "App/GRID_BREAKER/takedown_demos.json").readText())
    val out = File(folder).apply { mkdirs() }
    val size = Extent(390.0, 844.0)
    fun save(name: String, frame: StageFrame) = File(out, "$name.txt").writeText(
        (frame.uniforms.toList() + frame.quads.take(frame.count * 16)).joinToString(" "))

    val run = BreachModel.run(Cyberdeck(), teaching = false, known = BreachKind.entries.toSet(), onMeet = {}) { BreachOutcome(0, false, 0) }
    run.scene.layout = BreachLayout(size, 47.0, 34.0)
    fun step(seconds: Double): StageFrame { var f = run.scene.picture; repeat((seconds * 60).toInt()) { f = run.frame(1.0 / 60) }; return f }
    step(4.0)
    save("breach", run.scene.picture)
    // Draw through whatever lies next to each other.
    val targets = run.snapshot.nodes.filter { it.kind != BreachKind.firewall }.map { run.scene.center(it.cell) }.take(4)
    run.touchBegan(targets.first())
    for (p in targets.drop(1)) { repeat(8) { run.touchMoved(run.scene.finger!! + (p - run.scene.finger!!) * 0.4); step(1.0 / 60) }; run.touchMoved(p) }
    save("line", step(0.1))
    run.touchEnded()
    save("blast", step(0.22))

    for (job in TakedownJob.all) {
        val model = BreachModel.example(job)!!
        model.scene.layout = BreachLayout(size, 47.0, 34.0)
        var frame = model.scene.picture
        repeat(300) { frame = model.frame(1.0 / 60) }
        save("job${job.id}", frame)
    }

    val menu = BreachScene(BreachScene.Colors.equipped())
    menu.layout = BreachLayout(size, 0.0, 0.0)
    menu.idle = BreachScene.Idle(Vec(195, 260), true)
    repeat(120) { menu.frame(1.0 / 60, null) }
    save("menu", menu.picture)
    menu.idle = BreachScene.Idle(Vec(195, 260), false)
    menu.props = Corp.entries.mapIndexed { i, corp ->
        StageProp(corp.id, StageProp.Kind.Boss(corp, 0.0, listOf(true, i % 2 == 0, true)), Area(45.0 + i % 2 * 180, 120.0 + i / 2 * 260, 120.0, 120.0))
    } + listOf(StageProp("p", StageProp.Kind.Piece(BreachKind.cache, BreachScene.Colors.packet), Area(170.0, 640.0, 60.0, 60.0)))
    repeat(120) { menu.frame(1.0 / 60, null) }
    save("bosses", menu.picture)
}

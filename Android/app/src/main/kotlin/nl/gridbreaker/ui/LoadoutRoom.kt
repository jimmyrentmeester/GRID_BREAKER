package nl.gridbreaker.ui

import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import nl.gridbreaker.core.*
import kotlin.random.Random

/// The board of the Loadout screen: a real one, on the real engine, that plays itself until
/// you touch it. It only shows what you try on; nothing on it counts.
class LoadoutRoom {
    val scene = BreachScene(BreachScene.Colors.equipped())
    private var engine = fittingRoom(seed())
    private val hand = LoadoutHand(seed())
    private var snapshot = engine.snapshot
    /// Your line makes sounds, the hand's does not: this screen may stay open for a while.
    private var isMine = false
    /// Until the blast of your own line has landed.
    private var hears = false

    init {
        scene.isGentle = true
        scene.onCue = ::feel
        scene.beginRun()
    }

    fun wear(look: Wear, palette: Palette, line: TrailSkin) {
        scene.wear = look
        scene.colors = BreachScene.Colors.of(palette, line)
    }

    /// What you just tried on says hello.
    fun greet(slot: LoadoutSlot) {
        when (slot) {
            LoadoutSlot.core -> {
                scene.coreHit = 1.0
                scene.ring(scene.core, scene.colors.primary, scene.layout.coreRadius * 2.4, 0.5)
            }
            LoadoutSlot.daemons, LoadoutSlot.palette -> for (node in snapshot.nodes) {
                scene.pulse[node.cell] = 1.0
                scene.ring(scene.center(node.cell), scene.tint(node.kind), scene.cellSize * 0.7)
            }
            LoadoutSlot.line -> {}
        }
        if (slot == LoadoutSlot.palette) { scene.wave(scene.boardCenter, 1.0, speed = 700.0) }
    }

    fun celebrate() {
        for (tint in listOf(scene.colors.primary, scene.colors.secondary, scene.colors.accent)) { scene.burst(scene.core, tint, 26, 560.0, 1.4) }
        scene.wave(scene.core, 1.4, speed = 800.0)
    }

    fun frame(elapsed: Double): StageFrame {
        apply(engine.tick(elapsed))
        if (engine.phase == BreachPhase.draft) {
            engine = fittingRoom(seed())
            snapshot = engine.snapshot
            hand.rest(0.4)
            scene.beginLayer(warp = 0.5)
        }
        if (!isMine) {
            apply(hand.advance(elapsed, engine))
            val side = scene.layout.cellSize(snapshot.columns); val board = scene.layout.board
            scene.finger = hand.finger?.let { Vec(board.minX + it.x * side, board.minY + it.y * side) }
        }
        scene.showsFinger = !isMine
        return scene.frame(elapsed, snapshot).also { scene.hitPause = 0.0 }
    }

    private fun apply(events: List<BreachEvent>) {
        snapshot = engine.snapshot
        if (events.isEmpty()) return
        scene.handle(events, snapshot)
        events.forEach(::feel)
    }

    // MARK: Touch

    fun down(at: Vec) {
        val g = scene.layout.grid(at, snapshot.columns); val room = -0.4..snapshot.columns + 0.4
        if (g.x !in room || g.y !in room) return
        if (engine.holding) { apply(engine.release()) }
        isMine = true
        scene.finger = at
        apply(engine.press(g.x, g.y))
    }

    fun move(at: Vec) {
        if (!isMine || scene.finger == null) return
        val g = scene.layout.grid(at, snapshot.columns)
        scene.finger = at
        apply(engine.move(g.x, g.y))
    }

    /// `lost`: the phone took the finger over.
    fun up(lost: Boolean) {
        if (!isMine) return
        if (lost) {
            engine.cancelTouch()
            snapshot = engine.snapshot
        } else { apply(engine.release()) }
        scene.finger = null
        isMine = false
        hand.rest(3.0)
    }

    // MARK: Sound

    private fun side(cell: Int) = AudioEngine.pan(cell, snapshot.columns)

    private fun feel(event: BreachEvent) {
        if (event is BreachEvent.Linked) { hears = isMine }
        if (!isMine) return
        when (event) {
            is BreachEvent.Linked -> {
                AudioEngine.play(Sfx.link, step = event.count - 1, pan = side(event.cell))
                Haptics.impact(Haptics.Tap.light, 0.7)
            }
            is BreachEvent.Cut -> {
                AudioEngine.play(Sfx.cut)
                Haptics.error()
            }
            else -> {}
        }
    }

    private fun feel(cue: BreachScene.Cue) {
        if (!hears || cue !is BreachScene.Cue.Pop) return
        AudioEngine.play(Sfx.pop, step = cue.index, pan = side(cue.cell))
        Haptics.impact(Haptics.Tap.medium, 0.6)
        if (cue.index >= cue.count - 1) { hears = false }
    }

    private companion object { fun seed() = Random.nextLong().toULong() }
}

/// The room, full screen, behind the shelves. `samples`: what floats on the cards.
@Composable
fun LoadoutStage(room: LoadoutRoom, samples: () -> List<StageProp>) {
    val calm = LocalCalm.current
    SideEffect { room.scene.calm = calm }
    OnStage(LocalActive.current, room) {
        room.scene.props = samples()
        room.frame(it)
    }
    Spacer(LocalPlatform.current.board(Modifier.fillMaxSize()).clearAndSetSemantics {}.oneFinger(room, room::down, room::move, room::up))
}

/// One look by itself on a small stage of its own, for the end of a run.
@Composable
fun LookSample(item: LoadoutItem, modifier: Modifier) {
    if (LocalProbe.current) {
        Spacer(modifier)
        return
    }
    val calm = LocalCalm.current; val active = LocalActive.current; val platform = LocalPlatform.current
    val scene = remember(item) {
        BreachScene(if (item is LoadoutItem.Colours) BreachScene.Colors.of(item.palette, TrailSkins.equipped) else BreachScene.Colors.equipped())
    }
    BoxWithConstraints(modifier.clearAndSetSemantics {}) {
        val w = maxWidth.value.toDouble(); val h = maxHeight.value.toDouble()
        SideEffect {
            scene.calm = calm
            scene.layout = BreachLayout(Area(0.0, 0.0, w, h), Extent(w, h))
            // Leaves room for the parts that stick out.
            scene.props = listOf(StageProp(item.id, item.sample, Area(w * 0.16, h * 0.16, w * 0.68, h * 0.68)))
        }
        platform.Stage(Modifier.fillMaxSize(), active, true) { scene.frame(it, null) }
    }
}

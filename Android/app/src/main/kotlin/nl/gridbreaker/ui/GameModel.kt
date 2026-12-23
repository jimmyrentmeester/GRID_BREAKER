package nl.gridbreaker.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import nl.gridbreaker.core.*
import kotlin.math.min

/// Owns one run in a tap mode. It moves the engine on with every frame, publishes what the engine
/// says, and turns its events into effects, sound and taps on the hand. No rules of its own.
class GameModel(private val config: GameConfig, private val deck: Cyberdeck, seed: ULong) {
    private var engine = GridEngine(config, deck, GridSize.threeByThree, seed)
    var snapshot by mutableStateOf(engine.snapshot)
        private set
    /// Words the stage throws up: points, objectives, landmarks.
    val texts = mutableStateListOf<FloatingText>()
    /// Draws what the engine reports. It never feeds anything back.
    val scene = BreachScene(BreachScene.Colors.equipped())
    /// The rules and their clock stand still.
    var paused by mutableStateOf(false)

    private var freeze = 0.0        // hit-stop budget
    /// Length of the clean chain, for the climbing notes. A mistake breaks it.
    private var chain = 0

    init {
        scene.onText = { texts.add(it) }
        scene.beginRun()
    }

    fun frame(elapsed: Double): StageFrame {
        advance(elapsed)
        // The core shows the charge toward Fever.
        val s = snapshot
        return scene.frame(elapsed, s, if (s.feverActive) s.feverFraction else s.comboProgress * 0.85)
    }

    private fun advance(elapsed: Double) {
        val score = MusicScore.taps(snapshot, AudioEngine.playlist)
        AudioEngine.score = if (paused) score.paused() else score
        if (snapshot.isGameOver || paused || elapsed <= 0) { return }
        if (freeze > 0) {
            freeze -= elapsed
            return
        }
        process(engine.tick(elapsed))
        snapshot = engine.snapshot
    }

    fun tap(cell: Int) {
        if (snapshot.isGameOver || paused) { return }
        process(engine.handleTap(cell))
        snapshot = engine.snapshot
    }

    fun restart(seed: ULong) {
        RapDesk.beginRun()
        engine = GridEngine(config, deck, GridSize.threeByThree, seed)
        freeze = 0.0
        chain = 0
        texts.clear()
        snapshot = engine.snapshot
        scene.beginRun()
    }

    fun drop(text: FloatingText) { texts.remove(text) }

    /// The single place where feel is wired to what really happened.
    private fun process(events: List<GameEvent>) { events.forEach(::feel) }

    private fun hold(seconds: Double) { if (!scene.calm) { freeze = seconds } }
    private fun side(cell: Int) = AudioEngine.pan(cell, snapshot.gridSize.columns)
    private fun broken(cell: Int) {
        chain = 0
        scene.miss(cell)
        Haptics.impact(Haptics.Tap.rigid)
        AudioEngine.play(Sfx.miss, pan = side(cell))
    }

    private fun feel(event: GameEvent) {
        val audio = AudioEngine
        when (event) {
            is GameEvent.NodeDecoded -> {
                val cell = event.cell
                val fever = snapshot.feverActive; val threshold = snapshot.comboThreshold
                // How deep into a clean chain this hit is, 0…1 against the Fever threshold.
                val streak = min(1.0, (chain + 1).toDouble() / (if (threshold > 0) threshold else 8))
                // What the tap really paid, multipliers included: the snapshot is still the old one.
                scene.strike(cell, event.value, streak, engine.score - snapshot.score)
                fun heavy() = Haptics.impact(if (fever) Haptics.Tap.rigid else Haptics.Tap.medium, if (fever) 1.0 else 0.9)
                when (event.value) {
                    NodeType.armoredDaemon -> {
                        heavy()
                        audio.play(Sfx.decodeArmored, pan = side(cell))
                        hold(0.08)
                    }
                    NodeType.dataCache -> {
                        heavy()
                        audio.play(Sfx.decodeBig, pan = side(cell))
                    }
                    else -> {
                        Haptics.decodeStreak(chain + 1, threshold, fever)
                        if (event.value == NodeType.wormDaemon) { audio.play(Sfx.decodeWorm, pan = side(cell)) }
                        else { audio.play(Sfx.decode, step = chain, pan = side(cell)) }
                    }
                }
                chain += 1
            }
            is GameEvent.NodeBreached -> {
                scene.crack(event.cell)
                Haptics.impact(Haptics.Tap.soft)
                audio.play(Sfx.crack, pan = side(event.cell))
            }
            is GameEvent.EmptyMiss -> broken(event.cell)
            is GameEvent.NodeExpired -> broken(event.cell)
            is GameEvent.DaemonSetWrongOrder -> broken(event.cell)
            is GameEvent.MissAbsorbed -> {
                scene.ward(event.cell)
                Haptics.impact(Haptics.Tap.soft)
                audio.play(Sfx.crack, pan = side(event.cell))
                RapDesk.note(Tally.saves)
            }
            is GameEvent.FirewallDefused -> {
                scene.ward(event.cell)
                Haptics.impact(Haptics.Tap.medium)
                audio.play(Sfx.decodeBig, pan = side(event.cell))
                RapDesk.note(Tally.saves)
            }
            is GameEvent.FirewallExploded -> {
                chain = 0
                scene.explode(event.cell)
                hold(0.06)
                Haptics.error()
                audio.play(Sfx.cut)
            }
            GameEvent.FeverStarted -> {
                scene.rally("FEVER", 44.0, 1.6)
                Haptics.success()
                audio.play(Sfx.fever)
                RapDesk.note(Tally.fevers)
            }
            GameEvent.FeverEnded -> {
                Haptics.impact(Haptics.Tap.soft)
                audio.play(Sfx.feverEnd)
            }
            GameEvent.RamCritical -> {
                Haptics.impact(Haptics.Tap.rigid)
                audio.play(Sfx.ramLow)
            }
            GameEvent.GridExpanded -> {
                scene.rally("GRID EXPANDED")
                Haptics.success()
                audio.play(Sfx.milestone)
                RapDesk.note(Tally.bigGrid)
            }
            is GameEvent.PowerUpCollected -> {
                scene.rally(event.value.title, strength = if (event.value == PowerUpKind.purge) 2.4 else 1.2)
                Haptics.success()
                audio.play(Sfx.powerUp)
                RapDesk.note(Tally.powerUps)
            }
            is GameEvent.MilestoneReached -> {
                scene.rally("${event.value}", 36.0)
                Haptics.success()
                audio.play(Sfx.milestone)
            }
            is GameEvent.DaemonSetSpawned -> {
                scene.note("Tap 1 to ${event.size} in order")
                Haptics.impact(Haptics.Tap.soft)
                audio.play(Sfx.crack)
            }
            is GameEvent.DaemonSetAdvanced -> {}      // the hit itself already says it
            is GameEvent.DaemonSetCompleted -> {
                scene.rally("SET CRACKED ×${config.daemonSetReward}")
                hold(0.08)
                Haptics.impact(Haptics.Tap.rigid)
                audio.play(Sfx.decodeBig)
            }
            is GameEvent.DmzSpawned -> {
                scene.note("Clear the red zone", danger = true)
                event.cells.forEach { scene.crack(it, BreachScene.Colors.danger) }
                Haptics.impact(Haptics.Tap.medium)
                audio.play(Sfx.crack)
            }
            is GameEvent.IntrusionCleared -> {
                scene.crack(event.cell, BreachScene.Colors.danger)
                Haptics.impact(Haptics.Tap.light)
                audio.play(Sfx.decode, pan = side(event.cell))
            }
            is GameEvent.DmzOverrunSpawned -> {
                scene.crack(event.cell, BreachScene.Colors.danger)
                Haptics.impact(Haptics.Tap.soft)
                audio.play(Sfx.crack, pan = side(event.cell))
            }
            GameEvent.DmzPurged -> {
                scene.rally("DMZ PURGED")
                hold(0.08)
                Haptics.success()
                audio.play(Sfx.powerUp)
            }
            is GameEvent.GameOver -> {
                val won = event.value == GameOverReason.coreCracked
                if (won) { scene.win() }
                audio.play(if (won) Sfx.win else Sfx.gameOver)
            }
        }
    }

    /// The run just became the best ever.
    fun celebrateBest() {
        scene.rally("PERSONAL BEST", 28.0)
        Haptics.success()
        AudioEngine.play(Sfx.record)
    }
}

private val PowerUpKind.title: String get() = when (this) {
    PowerUpKind.timeFreeze -> "FREEZE"
    PowerUpKind.overclock -> "OVERCLOCK"
    PowerUpKind.purge -> "PURGE"
}

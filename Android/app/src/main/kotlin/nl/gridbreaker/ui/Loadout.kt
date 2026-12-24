package nl.gridbreaker.ui

import nl.gridbreaker.core.BreachKind
import nl.gridbreaker.core.GridNode
import nl.gridbreaker.core.NodeType
import nl.gridbreaker.core.Prestige
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.sin

/// The shelves of the Loadout.
enum class LoadoutSlot(val title: String) { line("Line"), daemons("Daemons"), core("Core"), palette("Colours") }

/// One look, whatever it is: a price or a goal, a place in the save, and the state that applies it.
sealed interface LoadoutItem {
    val slot: LoadoutSlot
    /// The id in the save. Only unique within a slot.
    val key: String
    val name: String
    val text: String
    /// What it is called away from its shelf: "Laser line", "Abyss colours".
    val fullName: String get() = name
    /// Credits; 0 for what is free or can only be earned.
    val cost: Int
    /// Earn-only: what to do for it. Never for sale.
    val prestige: Prestige?
    /// A sample of it for the stage.
    val sample: StageProp.Kind
    val id: String get() = "${slot.name}.$key"

    fun isOwned(store: GameStore): Boolean
    fun isEquipped(store: GameStore): Boolean
    /// True when the save changed.
    fun grant(store: GameStore): Boolean
    fun buy(store: GameStore): Boolean
    fun wear(store: GameStore)

    /// Puts it on.
    fun equip(store: GameStore) {
        wear(store)
        applyEquipped(store)
    }

    data class Line(val skin: TrailSkin) : LoadoutItem {
        override val slot get() = LoadoutSlot.line
        override val key get() = skin.id
        override val name get() = skin.name
        override val text get() = skin.text
        override val fullName get() = "$name line"
        override val cost get() = skin.cost
        override val prestige get() = skin.prestige
        override val sample get() = StageProp.Kind.Line(skin)
        override fun isOwned(store: GameStore) = store.ownsTrail(key)
        override fun isEquipped(store: GameStore) = store.equippedTrailID == key
        override fun grant(store: GameStore) = store.grantTrail(key)
        override fun buy(store: GameStore) = prestige == null && store.buyTrail(key, cost)
        override fun wear(store: GameStore) = store.equipTrail(key)
    }

    data class Daemons(val set: GlyphSet) : LoadoutItem {
        override val slot get() = LoadoutSlot.daemons
        override val key get() = set.id
        override val name get() = set.name
        override val text get() = set.text
        override val cost get() = set.cost
        override val prestige get() = set.prestige
        override val sample get() = StageProp.Kind.Daemons(set.style)
        override fun isOwned(store: GameStore) = store.ownsGlyphs(key)
        override fun isEquipped(store: GameStore) = store.equippedGlyphID == key
        override fun grant(store: GameStore) = store.grantGlyphs(key)
        override fun buy(store: GameStore) = prestige == null && store.buyGlyphs(key, cost)
        override fun wear(store: GameStore) = store.equipGlyphs(key)
    }

    data class Core(val skin: CoreSkin) : LoadoutItem {
        override val slot get() = LoadoutSlot.core
        override val key get() = skin.id
        override val name get() = skin.name
        override val text get() = skin.text
        override val cost get() = 0
        override val prestige get() = skin.prestige
        override val sample get() = StageProp.Kind.Core(skin.look)
        override fun isOwned(store: GameStore) = store.ownsCore(key)
        override fun isEquipped(store: GameStore) = store.equippedCoreID == key
        override fun grant(store: GameStore) = store.grantCore(key)
        override fun buy(store: GameStore) = false
        override fun wear(store: GameStore) = store.equipCore(key)
    }

    data class Colours(val palette: Palette) : LoadoutItem {
        override val slot get() = LoadoutSlot.palette
        override val key get() = palette.id
        override val name get() = palette.name
        override val text get() = "Recolours everything but the firewalls."
        override val fullName get() = "$name colours"
        override val cost get() = palette.cost
        override val prestige get() = palette.prestige
        override val sample get() = StageProp.Kind.Colours(palette)
        override fun isOwned(store: GameStore) = store.ownsPalette(key)
        override fun isEquipped(store: GameStore) = store.equippedPaletteID == key
        override fun grant(store: GameStore) = store.grantPalette(key)
        override fun buy(store: GameStore) = prestige == null && store.buyPalette(key, cost)
        override fun wear(store: GameStore) = store.equipPalette(key)
    }

    companion object {
        val all: List<LoadoutItem> by lazy { LoadoutSlot.entries.flatMap(::items) }

        fun items(slot: LoadoutSlot): List<LoadoutItem> = when (slot) {
            LoadoutSlot.line -> TrailSkins.all.map(::Line)
            LoadoutSlot.daemons -> GlyphSets.all.map(::Daemons)
            LoadoutSlot.core -> CoreSkins.all.map(::Core)
            LoadoutSlot.palette -> Palettes.all.map(::Colours)
        }

        fun equipped(slot: LoadoutSlot, store: GameStore): LoadoutItem =
            items(slot).let { all -> all.firstOrNull { it.isEquipped(store) } ?: all[0] }

        /// The four looks that are equipped right now, from the save to what the stage reads.
        fun applyEquipped(store: GameStore) {
            NeonTheme.current = Palettes.byID(store.equippedPaletteID)
            TrailSkins.equipped = TrailSkins.byID(store.equippedTrailID)
            GlyphSets.equipped = GlyphSets.byID(store.equippedGlyphID)
            CoreSkins.equipped = CoreSkins.byID(store.equippedCoreID)
        }
    }
}

/// What the scene needs to know about the line, the daemons and the core.
data class Wear(val line: Int = 0, val set: Int = 0, val core: CoreSkin.Look = CoreSkin.Look.Data) {
    companion object {
        fun equipped() = Wear(TrailSkins.equipped.style, GlyphSets.equipped.style, CoreSkins.equipped.look)
    }
}

/// The eye of ARGUS as a core: it looks at your finger, and shuts when it is hit.
class CoreLook {
    var gaze = Vec.zero
        private set
    var lid = 1.0
        private set

    /// `finger`: from the core, in boards.
    fun follow(finger: Vec?, hit: Double, time: Double, dt: Double) {
        lid += ((if (hit > 0.55) 0.12 else 1.0) - lid) * min(1.0, dt * 16)
        val goal = finger?.let { Vec((it.x * 1.2).coerceIn(-1.0, 1.0), (it.y * 1.2).coerceIn(-1.0, 1.0)) }
            ?: Vec(sin(time * 0.7) * 0.4, 0.3)
        gaze = gaze + (goal - gaze) * min(1.0, dt * 9)
    }
}

/// Has a number or a symbol of its own on top, so it stays a plain crystal in every set.
val GridNode.hasOwnSign: Boolean get() = setOrder != null || type == NodeType.powerUp || type == NodeType.intrusion

/// A taste of a look on the card that sells it, drawn by the very shaders the game uses.
fun BreachScene.drawSample(sample: StageProp.Kind, p: Vec, r: Double, alpha: Double) {
    fun node(kind: BreachKind, at: Vec, size: Double, tint: Tint, set: Int) =
        put(BreachScene.Shape.node, p + at * r, Vec(r * size), tint, alpha = alpha, seed = kind.ordinal * 2.0 + 1,
            p0 = kind.look(set), p1 = -1.0, p3 = 1.0)
    when (sample) {
        is StageProp.Kind.Line -> {
            val points = listOf(Vec(-1.15, 0.38), Vec(-0.05, -0.42), Vec(1.15, 0.30)).map { p + it * r }
            val tint = when (sample.skin.tint) {
                TrailTint.primary -> colors.primary
                TrailTint.secondary -> colors.secondary
                TrailTint.accent -> colors.accent
                TrailTint.chrome -> sample.skin.color.tint
            }
            for (i in 1..2) {
                putSegment(BreachScene.Shape.wire, points[i - 1], points[i], width = 22 * min(1.2, r / 34), pad = 3.0, tint,
                    alpha = alpha, seed = i.toDouble(), p0 = 1.6, p1 = 0.7, p2 = sample.skin.style.toDouble())
            }
        }
        is StageProp.Kind.Daemons -> {
            node(BreachKind.daemon, Vec(-0.62, -0.12), 0.78, colors.primary, sample.set)
            node(BreachKind.firewall, Vec(0.66, 0.22), 0.62, BreachScene.Colors.danger, sample.set)
        }
        is StageProp.Kind.Core -> drawSkin(p, r * if (sample.look == CoreSkin.Look.Singularity) 0.62 else 0.72, colors.primary,
            alpha = alpha, shape = floor(time / 2).rem(4), damage = 0.18, hit = 0.0, wearing = sample.look)
        is StageProp.Kind.Colours -> {
            val c = BreachScene.Colors.of(sample.palette, TrailSkins.none)
            node(BreachKind.daemon, Vec(-0.80, 0.10), 0.62, c.primary, 0)
            node(BreachKind.armored, Vec(0, -0.12), 0.62, c.armored, 0)
            node(BreachKind.cache, Vec(0.80, 0.10), 0.62, c.cache, 0)
        }
        is StageProp.Kind.Boss, is StageProp.Kind.Piece -> {}
    }
}

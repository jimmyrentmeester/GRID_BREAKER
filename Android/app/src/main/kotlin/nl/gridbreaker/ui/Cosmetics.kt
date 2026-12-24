package nl.gridbreaker.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import nl.gridbreaker.core.Corp
import nl.gridbreaker.core.Prestige

/// A purchasable neon colour palette. Recolours the whole game. Danger is deliberately not
/// part of a palette: firewalls must always read as red.
data class Palette(
    val id: String,
    val name: String,
    val cost: Int,
    val background: Color,
    val primary: Color,
    val secondary: Color,
    val accent: Color,
    val gridDim: Color,
    /// Earned instead of bought, once the feat is done.
    val prestige: Prestige? = null,
)

object Palettes {
    val classic = Palette(
        id = "classic", name = "Classic", cost = 0,
        background = Color(0.02f, 0.02f, 0.05f),
        primary = Color(0.2f, 0.95f, 1f),
        secondary = Color(1f, 0.2f, 0.8f),
        accent = Color(1f, 0.82f, 0.25f),
        gridDim = Color(0.45f, 0.25f, 0.85f))

    val all = listOf(
        classic,
        Palette(id = "sunset", name = "Sunset Drive", cost = 500,
                background = Color(0.07f, 0.02f, 0.11f),
                primary = Color(1f, 0.32f, 0.58f),
                secondary = Color(0.66f, 0.36f, 1f),
                accent = Color(1f, 0.64f, 0.22f),
                gridDim = Color(0.52f, 0.2f, 0.62f)),
        Palette(id = "toxic", name = "Toxic Leak", cost = 700,
                background = Color(0.01f, 0.05f, 0.02f),
                primary = Color(0.3f, 1f, 0.48f),
                secondary = Color(0.72f, 1f, 0.2f),
                accent = Color(0.95f, 0.95f, 0.3f),
                gridDim = Color(0.16f, 0.45f, 0.22f)),
        Palette(id = "glacier", name = "Glacier", cost = 900,
                background = Color(0.02f, 0.04f, 0.09f),
                primary = Color(0.55f, 0.86f, 1f),
                secondary = Color(0.32f, 0.55f, 1f),
                accent = Color(0.85f, 0.95f, 1f),
                gridDim = Color(0.24f, 0.4f, 0.72f)),
        Palette(id = "amber", name = "Amber Terminal", cost = 1200,
                background = Color(0.06f, 0.03f, 0f),
                primary = Color(1f, 0.76f, 0.26f),
                secondary = Color(1f, 0.5f, 0.12f),
                accent = Color(1f, 0.9f, 0.55f),
                gridDim = Color(0.46f, 0.3f, 0.08f)),
        Palette(id = "ultraviolet", name = "Ultraviolet", cost = 800,
                background = Color(0.04f, 0.01f, 0.09f),
                primary = Color(0.66f, 0.4f, 1f),
                secondary = Color(1f, 0.3f, 0.86f),
                accent = Color(0.55f, 0.86f, 1f),
                gridDim = Color(0.36f, 0.18f, 0.58f)),
        Palette(id = "inferno", name = "Inferno", cost = 1000,
                background = Color(0.07f, 0.02f, 0.01f),
                primary = Color(1f, 0.46f, 0.16f),
                secondary = Color(1f, 0.22f, 0.26f),
                accent = Color(1f, 0.84f, 0.34f),
                gridDim = Color(0.46f, 0.16f, 0.08f)),
        Palette(id = "wireframe", name = "Wireframe", cost = 1500,
                background = Color(0.03f, 0.03f, 0.045f),
                primary = Color(0.86f, 0.93f, 1f),
                secondary = Color(0.52f, 0.6f, 0.72f),
                accent = Color(0.78f, 1f, 1f),
                gridDim = Color(0.3f, 0.34f, 0.42f)),
        // ── Prestige (earn-only — the aspirational shelf, listed last) ──────────
        Palette(id = "abyss", name = "Abyss", cost = 0,
                background = Color(0.0f, 0.025f, 0.05f),
                primary = Color(0.1f, 1.0f, 0.8f),   // deep-sea glow
                secondary = Color(0.3f, 0.42f, 1.0f),
                accent = Color(1.0f, 0.62f, 0.5f),   // coral
                gridDim = Color(0.06f, 0.3f, 0.42f),
                prestige = Prestige.BreachLayer(15)),
        Palette(id = "circuit", name = "Circuit", cost = 0,
                background = Color(0.01f, 0.045f, 0.025f),
                primary = Color(0.25f, 1f, 0.55f),   // PCB trace green
                secondary = Color(1f, 0.58f, 0.25f),   // copper
                accent = Color(0.9f, 0.97f, 0.92f),   // solder silver
                gridDim = Color(0.12f, 0.38f, 0.22f),
                prestige = Prestige.Stars(24)),
        Palette(id = "monolithgold", name = "Monolith Gold", cost = 0,
                background = Color(0.05f, 0.035f, 0.01f),
                primary = Color(1f, 0.83f, 0.3f),   // rich gold
                secondary = Color(1f, 0.95f, 0.75f),   // champagne
                accent = Color(1f, 0.68f, 0.16f),   // deep amber
                gridDim = Color(0.42f, 0.32f, 0.1f),
                prestige = Prestige.AllStars),
        Palette(id = "hivis", name = "Hi-Vis", cost = 0,
                background = Color(0.035f, 0.04f, 0.02f),
                primary = Color(0.86f, 1.0f, 0.08f),   // safety yellow
                secondary = Color(0.88f, 0.92f, 0.96f),   // reflective strip
                accent = Color(1.0f, 0.58f, 0.12f),   // warning orange
                gridDim = Color(0.36f, 0.4f, 0.14f),
                prestige = Prestige.ThreatLevel(5)),
    )

    fun byID(id: String) = all.firstOrNull { it.id == id } ?: classic
}

enum class Dot { circle, square, diamond }

/// `chrome` is a fixed silver white; the others take their colour from the palette.
enum class TrailTint { primary, secondary, accent, chrome }

/// The line: how the line you draw in BREACH and the campaign looks, and the trail behind your
/// taps in Classic. Its colour comes from the palette; a longer line always turns hotter.
data class TrailSkin(
    val id: String,
    val name: String,
    val text: String,
    val cost: Int,
    /// Which of the line styles in quad.frag; 0 is Comet.
    val style: Int,
    val dot: Dot,
    val tint: TrailTint,
    val size: Double,
    val lineWidth: Double,
    val dashed: Boolean,
    val prestige: Prestige? = null,
) {
    val isOff: Boolean get() = id == "none"
    val color: Color get() = color(NeonTheme.current)
    fun color(palette: Palette): Color = when (tint) {
        TrailTint.primary -> palette.primary
        TrailTint.secondary -> palette.secondary
        TrailTint.accent -> palette.accent
        TrailTint.chrome -> Color(0.93f, 0.96f, 1f)
    }
}

object TrailSkins {
    val none = TrailSkin(id = "none", name = "Bare", text = "Nothing but the line. For purists.",
        cost = 0, style = 1, dot = Dot.circle, tint = TrailTint.primary, size = 0.0, lineWidth = 0.0, dashed = false)

    val all = listOf(
        TrailSkin(id = "comet", name = "Comet", text = "A live wire that opens up as your line grows.",
                  cost = 0, style = 0, dot = Dot.circle, tint = TrailTint.primary, size = 9.0, lineWidth = 4.0, dashed = false),
        none,
        TrailSkin(id = "pixel", name = "Pixel Dust", text = "Square bits that march along and shake loose.",
                  cost = 400, style = 2, dot = Dot.square, tint = TrailTint.secondary, size = 9.0, lineWidth = 5.0, dashed = true),
        TrailSkin(id = "laser", name = "Laser", text = "White hot and dead straight.",
                  cost = 500, style = 5, dot = Dot.circle, tint = TrailTint.accent, size = 4.0, lineWidth = 2.0, dashed = false),
        TrailSkin(id = "spark", name = "Spark", text = "Lightning between daemons. Never the same twice.",
                  cost = 600, style = 3, dot = Dot.circle, tint = TrailTint.accent, size = 6.0, lineWidth = 2.5, dashed = false),
        TrailSkin(id = "hexbits", name = "Hexbits", text = "A chain of hexagons, pulled tight.",
                  cost = 650, style = 6, dot = Dot.square, tint = TrailTint.primary, size = 10.0, lineWidth = 5.0, dashed = true),
        TrailSkin(id = "plasma", name = "Plasma", text = "Two strands that twist around each other.",
                  cost = 900, style = 4, dot = Dot.diamond, tint = TrailTint.secondary, size = 13.0, lineWidth = 7.0, dashed = false),
        TrailSkin(id = "void", name = "Voidstream", text = "A crack in the grid with stars behind it.",
                  cost = 1000, style = 7, dot = Dot.diamond, tint = TrailTint.primary, size = 12.0, lineWidth = 6.5, dashed = true),
        // ── Prestige (earn-only — the aspirational shelf, listed last) ──────────
        TrailSkin(id = "tracer", name = "Tracer", text = "Rounds fired down your own line.",
                  cost = 0, style = 10, dot = Dot.circle, tint = TrailTint.primary, size = 7.0, lineWidth = 3.0, dashed = true, prestige = Prestige.BreachLayer(8)),
        TrailSkin(id = "chrome", name = "Chrome", text = "Liquid metal. It mirrors, whatever your colours are.",
                  cost = 0, style = 8, dot = Dot.circle, tint = TrailTint.chrome, size = 8.0, lineWidth = 3.5, dashed = false, prestige = Prestige.Stars(12)),
        TrailSkin(id = "daybreak", name = "Daybreak", text = "A sunrise that runs along your line.",
                  cost = 0, style = 9, dot = Dot.circle, tint = TrailTint.accent, size = 11.0, lineWidth = 5.5, dashed = false, prestige = Prestige.DailyStreak(7)),
        TrailSkin(id = "tape", name = "Police tape", text = "Do not cross. You drew it, so you may.",
                  cost = 0, style = 11, dot = Dot.square, tint = TrailTint.accent, size = 9.0, lineWidth = 5.0, dashed = true, prestige = Prestige.ThreatLevel(3)),
    )

    fun byID(id: String) = all.firstOrNull { it.id == id } ?: none
    var equipped by mutableStateOf(none)
}

/// A set of daemons: what everything on the grid is made of, in every mode. Colours, life rings,
/// clamps and rules never change, every kind keeps its own silhouette, and a firewall is a red
/// danger sign in all of them. The signs of Runes and Neo-Tokyo are in shaders/signs.png.
data class GlyphSet(
    val id: String,
    val name: String,
    val text: String,
    val cost: Int,
    /// Which of the sets in quad.frag; 0 is the crystals.
    val style: Int,
    val prestige: Prestige? = null,
)

object GlyphSets {
    val classic = GlyphSet(id = "classic", name = "Crystal", text = "Cut glass, lit from inside.", cost = 0, style = 0)

    val all = listOf(
        classic,
        GlyphSet(id = "lcd", name = "Retro LCD", text = "Sprites from a handheld that never was.", cost = 700, style = 1),
        // Elder futhark — arcane sigils in the machine. Algiz (ᛉ) spikes = hazard.
        GlyphSet(id = "runes", name = "Runes", text = "Carved stone with a sign that glows.", cost = 800, style = 2),
        // Cyberpunk signage: 閉 = closed shell, 宝 = treasure, 危 = danger, 虫 = worm/bug.
        GlyphSet(id = "neotokyo", name = "Neo-Tokyo", text = "Street signs made of light.", cost = 900, style = 3),
        GlyphSet(id = "firefly", name = "Fireflies", text = "A glass cage with a light that breathes.", cost = 0, style = 4, prestige = Prestige.BreachLayer(5)),
    )

    fun byID(id: String) = all.firstOrNull { it.id == id } ?: classic
    var equipped by mutableStateOf(classic)
}

/// What hangs at the end of the tunnel, only ever earned. The Wardens of BREACH and the targets
/// of the campaign keep their own look: those tell you what you are up against.
data class CoreSkin(val id: String, val name: String, val text: String, val look: Look, val prestige: Prestige? = null) {
    sealed interface Look {
        data object Data : Look
        data class Boss(val corp: Corp) : Look
        data object Singularity : Look
    }
}

object CoreSkins {
    val data = CoreSkin(id = "data", name = "Data core", text = "The original. A new shape every layer.", look = CoreSkin.Look.Data)

    val all = listOf(
        data,
        boss(Corp.halcyon, "argus", "Argus eye", "It follows your finger. It blinks when you hurt it."),
        boss(Corp.helix, "hydra", "Hydra heart", "It beats faster the closer it is to breaking."),
        boss(Corp.aurum, "midas", "Midas vault", "The door gives way while you break it."),
        boss(Corp.kryos, "zero", "Zero star", "Cold outside, on fire inside."),
        CoreSkin(id = "singularity", name = "Singularity", text = "Every daemon you break falls into it.",
            look = CoreSkin.Look.Singularity, prestige = Prestige.BreachLayer(12)),
    )

    private fun boss(corp: Corp, id: String, name: String, text: String) =
        CoreSkin(id, name, text, CoreSkin.Look.Boss(corp), Prestige.Boss(corp))

    fun byID(id: String) = all.firstOrNull { it.id == id } ?: data
    var equipped by mutableStateOf(data)
}

/// Gives every earned look that is not owned yet, and returns them for the celebration. Safe to
/// call as often as you like.
fun grantPrestige(store: GameStore): List<LoadoutItem> {
    val feats = store.feats
    return LoadoutItem.all.filter { it.prestige?.met(feats) == true && it.grant(store) }
}

/// The look that the next few BREACH layers bring, for the end of a run.
fun nextLook(layer: Int): Pair<LoadoutItem, Int>? = LoadoutItem.all
    .mapNotNull { item -> (item.prestige as? Prestige.BreachLayer)?.let { item to it.layer } }
    .filter { it.second > layer }.minByOrNull { it.second }

/// The colours of the app. They come from the palette, except the ones that must stay readable.
object NeonTheme {
    var current by mutableStateOf(Palettes.classic)

    val background: Color get() = current.background
    val gridLineDim: Color get() = current.gridDim
    val cyan: Color get() = current.primary
    val magenta: Color get() = current.secondary
    val gold: Color get() = current.accent
    val danger = Color(1f, 0.18f, 0.30f)
    val textPrimary = Color.White
    val textDim = Color(0.65f, 0.65f, 0.65f)
}

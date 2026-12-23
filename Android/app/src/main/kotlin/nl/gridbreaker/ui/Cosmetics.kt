package nl.gridbreaker.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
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
    )

    fun byID(id: String) = all.firstOrNull { it.id == id } ?: classic
}

enum class Dot { circle, square, diamond }

/// `chrome` is a fixed silver white; the others take their colour from the palette.
enum class TrailTint { primary, secondary, accent, chrome }

/// A trail behind the finger in the tap modes. In BREACH it colours the line.
data class TrailSkin(
    val id: String,
    val name: String,
    val cost: Int,
    val dot: Dot,
    val tint: TrailTint,
    val size: Double,
    val lineWidth: Double,
    val dashed: Boolean,
    val prestige: Prestige? = null,
) {
    val isOff: Boolean get() = id == "none"
    val color: Color get() = when (tint) {
        TrailTint.primary -> NeonTheme.cyan
        TrailTint.secondary -> NeonTheme.magenta
        TrailTint.accent -> NeonTheme.gold
        TrailTint.chrome -> Color(0.93f, 0.96f, 1f)
    }
}

object TrailSkins {
    val none = TrailSkin(id = "none", name = "None", cost = 0, dot = Dot.circle, tint = TrailTint.primary, size = 0.0, lineWidth = 0.0, dashed = false)

    val all = listOf(
        none,
        TrailSkin(id = "comet",  name = "Comet",      cost = 0,   dot = Dot.circle,  tint = TrailTint.primary,   size = 9.0,  lineWidth = 4.0,   dashed = false),
        TrailSkin(id = "pixel",  name = "Pixel Dust", cost = 400, dot = Dot.square,  tint = TrailTint.secondary, size = 9.0,  lineWidth = 5.0,   dashed = true),
        TrailSkin(id = "spark",  name = "Spark",      cost = 600, dot = Dot.circle,  tint = TrailTint.accent,    size = 6.0,  lineWidth = 2.5, dashed = false),
        TrailSkin(id = "plasma", name = "Plasma",     cost = 900, dot = Dot.diamond, tint = TrailTint.secondary, size = 13.0, lineWidth = 7.0,   dashed = false),
        TrailSkin(id = "laser",  name = "Laser",      cost = 500, dot = Dot.circle,  tint = TrailTint.accent,    size = 4.0,  lineWidth = 2.0,   dashed = false),
        TrailSkin(id = "hexbits", name = "Hexbits",   cost = 650, dot = Dot.square,  tint = TrailTint.primary,   size = 10.0, lineWidth = 5.0,   dashed = true),
        TrailSkin(id = "void",   name = "Voidstream", cost = 1000, dot = Dot.diamond, tint = TrailTint.primary,  size = 12.0, lineWidth = 6.5, dashed = true),
        // ── Prestige (earn-only — the aspirational shelf, listed last) ──────────
        TrailSkin(id = "chrome",   name = "Chrome",   cost = 0, dot = Dot.circle, tint = TrailTint.chrome, size = 8.0,  lineWidth = 3.5, dashed = false, prestige = Prestige.Stars(12)),
        TrailSkin(id = "daybreak", name = "Daybreak", cost = 0, dot = Dot.circle, tint = TrailTint.accent, size = 11.0, lineWidth = 5.5, dashed = false, prestige = Prestige.DailyStreak(7)),
    )

    fun byID(id: String) = all.firstOrNull { it.id == id } ?: none
    var equipped by mutableStateOf(none)
}

/// One sign on a node: an icon, or a character.
sealed interface Glyph {
    data class Symbol(val name: String) : Glyph
    data class Text(val text: String) : Glyph
}

/// Other signs for the nodes of the tap modes. Colours, rings and rules never change, and the
/// firewall must read as danger in every set.
data class GlyphSet(
    val id: String,
    val name: String,
    val cost: Int,
    val standard: Glyph,
    val armored: Glyph,
    val breached: Glyph,
    val firewall: Glyph,
    val cache: Glyph,
    val worm: Glyph,
    val intrusion: Glyph,
)

object GlyphSets {
    val classic = GlyphSet(
        id = "classic", name = "Classic", cost = 0,
        standard = Glyph.Symbol("circle.grid.cross.fill"),
        armored = Glyph.Symbol("lock.shield.fill"),
        breached = Glyph.Symbol("lock.open.fill"),
        firewall = Glyph.Symbol("exclamationmark.triangle.fill"),
        cache = Glyph.Symbol("square.stack.3d.up.fill"),
        worm = Glyph.Symbol("scribble.variable"),
        intrusion = Glyph.Symbol("hexagon.fill"))

    val all = listOf(
        classic,
        // Blocky segment glyphs — an old handheld's LCD. The firewall stays a triangle.
        GlyphSet(id = "lcd", name = "Retro LCD", cost = 700,
                 standard = Glyph.Text("▦"), armored = Glyph.Text("▣"), breached = Glyph.Text("▢"),
                 firewall = Glyph.Text("▲"), cache = Glyph.Text("◆"), worm = Glyph.Text("∿"),
                 intrusion = Glyph.Text("▓")),
        // Elder futhark — arcane sigils in the machine. Algiz (ᛉ) spikes: hazard.
        GlyphSet(id = "runes", name = "Runes", cost = 800,
                 standard = Glyph.Text("ᚠ"), armored = Glyph.Text("ᛟ"), breached = Glyph.Text("ᚢ"),
                 firewall = Glyph.Text("ᛉ"), cache = Glyph.Text("ᛜ"), worm = Glyph.Text("ᛋ"),
                 intrusion = Glyph.Text("ᛞ")),
        // Cyberpunk signage = 閉/開 = closed/open shell, 危 = danger, 宝: treasure,
        // 虫 = worm/bug, 敵: enemy. Meaning-bearing, on-theme.
        GlyphSet(id = "neotokyo", name = "Neo-Tokyo", cost = 900,
                 standard = Glyph.Text("デ"), armored = Glyph.Text("閉"), breached = Glyph.Text("開"),
                 firewall = Glyph.Text("危"), cache = Glyph.Text("宝"), worm = Glyph.Text("虫"),
                 intrusion = Glyph.Text("敵")),
    )

    fun byID(id: String) = all.firstOrNull { it.id == id } ?: classic
    var equipped by mutableStateOf(classic)
}

/// Grants every earned cosmetic that is not owned yet, and returns their names. Safe to call
/// as often as you like.
fun grantPrestige(store: GameStore): List<String> {
    fun met(p: Prestige) = p.met(store.totalStars, store.lastDailyStreak)
    return Palettes.all.filter { it.prestige != null && met(it.prestige) && store.grantPalette(it.id) }.map { "${it.name} palette" } +
        TrailSkins.all.filter { it.prestige != null && met(it.prestige) && store.grantTrail(it.id) }.map { "${it.name} trail" }
}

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

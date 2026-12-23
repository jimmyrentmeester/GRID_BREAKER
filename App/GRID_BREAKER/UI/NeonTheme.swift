import SwiftUI

/// A purchasable neon color palette (cosmetic). Recolors the whole game. `danger`
/// is deliberately NOT part of a palette — firewall bombs must always read as red.
struct Palette: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let cost: Int            // Credits (0 = free/default)
    let background: Color
    let primary: Color       // was "cyan" — main daemon / accents
    let secondary: Color     // was "magenta" — armored / secondary
    let accent: Color        // was "gold" — fever / credits / highlights
    let gridDim: Color       // was "gridLineDim" — terminal grid lines
    /// Earn-only unlock (Cosmetics 2.0). Non-nil = prestige: never purchasable,
    /// granted permanently by `PrestigeUnlocks.sync` once the feat is achieved.
    var prestige: Prestige? = nil
}

enum Palettes {
    static let classic = Palette(
        id: "classic", name: "Classic", cost: 0,
        background: Color(red: 0.02, green: 0.02, blue: 0.05),
        primary:    Color(red: 0.20, green: 0.95, blue: 1.00),
        secondary:  Color(red: 1.00, green: 0.20, blue: 0.80),
        accent:     Color(red: 1.00, green: 0.82, blue: 0.25),
        gridDim:    Color(red: 0.45, green: 0.25, blue: 0.85))

    static let all: [Palette] = [
        classic,
        Palette(id: "sunset", name: "Sunset Drive", cost: 500,
                background: Color(red: 0.07, green: 0.02, blue: 0.11),
                primary:    Color(red: 1.00, green: 0.32, blue: 0.58),
                secondary:  Color(red: 0.66, green: 0.36, blue: 1.00),
                accent:     Color(red: 1.00, green: 0.64, blue: 0.22),
                gridDim:    Color(red: 0.52, green: 0.20, blue: 0.62)),
        Palette(id: "toxic", name: "Toxic Leak", cost: 700,
                background: Color(red: 0.01, green: 0.05, blue: 0.02),
                primary:    Color(red: 0.30, green: 1.00, blue: 0.48),
                secondary:  Color(red: 0.72, green: 1.00, blue: 0.20),
                accent:     Color(red: 0.95, green: 0.95, blue: 0.30),
                gridDim:    Color(red: 0.16, green: 0.45, blue: 0.22)),
        Palette(id: "glacier", name: "Glacier", cost: 900,
                background: Color(red: 0.02, green: 0.04, blue: 0.09),
                primary:    Color(red: 0.55, green: 0.86, blue: 1.00),
                secondary:  Color(red: 0.32, green: 0.55, blue: 1.00),
                accent:     Color(red: 0.85, green: 0.95, blue: 1.00),
                gridDim:    Color(red: 0.24, green: 0.40, blue: 0.72)),
        Palette(id: "amber", name: "Amber Terminal", cost: 1200,
                background: Color(red: 0.06, green: 0.03, blue: 0.00),
                primary:    Color(red: 1.00, green: 0.76, blue: 0.26),
                secondary:  Color(red: 1.00, green: 0.50, blue: 0.12),
                accent:     Color(red: 1.00, green: 0.90, blue: 0.55),
                gridDim:    Color(red: 0.46, green: 0.30, blue: 0.08)),
        Palette(id: "ultraviolet", name: "Ultraviolet", cost: 800,
                background: Color(red: 0.04, green: 0.01, blue: 0.09),
                primary:    Color(red: 0.66, green: 0.40, blue: 1.00),
                secondary:  Color(red: 1.00, green: 0.30, blue: 0.86),
                accent:     Color(red: 0.55, green: 0.86, blue: 1.00),
                gridDim:    Color(red: 0.36, green: 0.18, blue: 0.58)),
        Palette(id: "inferno", name: "Inferno", cost: 1000,
                background: Color(red: 0.07, green: 0.02, blue: 0.01),
                primary:    Color(red: 1.00, green: 0.46, blue: 0.16),
                secondary:  Color(red: 1.00, green: 0.22, blue: 0.26),
                accent:     Color(red: 1.00, green: 0.84, blue: 0.34),
                gridDim:    Color(red: 0.46, green: 0.16, blue: 0.08)),
        Palette(id: "wireframe", name: "Wireframe", cost: 1500,
                background: Color(red: 0.03, green: 0.03, blue: 0.045),
                primary:    Color(red: 0.86, green: 0.93, blue: 1.00),
                secondary:  Color(red: 0.52, green: 0.60, blue: 0.72),
                accent:     Color(red: 0.78, green: 1.00, blue: 1.00),
                gridDim:    Color(red: 0.30, green: 0.34, blue: 0.42)),
        // ── Prestige (earn-only — the aspirational shelf, listed last) ──────────
        Palette(id: "abyss", name: "Abyss", cost: 0,
                background: Color(red: 0.00, green: 0.025, blue: 0.05),
                primary:    Color(red: 0.10, green: 1.00, blue: 0.80),   // deep-sea glow
                secondary:  Color(red: 0.30, green: 0.42, blue: 1.00),
                accent:     Color(red: 1.00, green: 0.62, blue: 0.50),   // coral
                gridDim:    Color(red: 0.06, green: 0.30, blue: 0.42),
                prestige:   .breachLayer(15)),
        Palette(id: "circuit", name: "Circuit", cost: 0,
                background: Color(red: 0.01, green: 0.045, blue: 0.025),
                primary:    Color(red: 0.25, green: 1.00, blue: 0.55),   // PCB trace green
                secondary:  Color(red: 1.00, green: 0.58, blue: 0.25),   // copper
                accent:     Color(red: 0.90, green: 0.97, blue: 0.92),   // solder silver
                gridDim:    Color(red: 0.12, green: 0.38, blue: 0.22),
                prestige:   .stars(24)),
        Palette(id: "monolithgold", name: "Monolith Gold", cost: 0,
                background: Color(red: 0.05, green: 0.035, blue: 0.01),
                primary:    Color(red: 1.00, green: 0.83, blue: 0.30),   // rich gold
                secondary:  Color(red: 1.00, green: 0.95, blue: 0.75),   // champagne
                accent:     Color(red: 1.00, green: 0.68, blue: 0.16),   // deep amber
                gridDim:    Color(red: 0.42, green: 0.32, blue: 0.10),
                prestige:   .allStars),
        Palette(id: "hivis", name: "Hi-Vis", cost: 0,
                background: Color(red: 0.035, green: 0.04, blue: 0.02),
                primary:    Color(red: 0.86, green: 1.00, blue: 0.08),   // safety yellow
                secondary:  Color(red: 0.88, green: 0.92, blue: 0.96),   // reflective strip
                accent:     Color(red: 1.00, green: 0.58, blue: 0.12),   // warning orange
                gridDim:    Color(red: 0.36, green: 0.40, blue: 0.14),
                prestige:   .threat(5)),
    ]

    static func byID(_ id: String) -> Palette { all.first { $0.id == id } ?? classic }
}

/// The line (cosmetic): how the line you draw in BREACH and the campaign looks, and the
/// trail behind your taps in the tap modes. Its colour resolves through the equipped
/// palette; whatever the style, a longer line still turns hotter.
struct TrailSkin: Identifiable, Sendable, Equatable {
    enum Dot: Sendable { case circle, square, diamond }
    /// `chrome` is a fixed metallic silver-white — a prestige look that reads as
    /// chrome under every equipped palette (the others resolve through the palette).
    enum Tint: Sendable { case primary, secondary, accent, chrome }
    let id: String
    let name: String
    let text: String
    let cost: Int
    /// Which of the line styles in LoadoutShapes.h; 0 is Comet.
    let style: Int
    // The tap modes: a node at each tap and a beam between them.
    let dot: Dot
    let tint: Tint
    let size: CGFloat        // node size at each tap
    let lineWidth: CGFloat   // beam thickness connecting taps
    let dashed: Bool         // segmented beam (e.g. pixel) vs. solid
    /// Earn-only unlock (Cosmetics 2.0) — same rule as `Palette.prestige`.
    var prestige: Prestige? = nil

    var isOff: Bool { id == "none" }
    func color(in palette: Palette = NeonTheme.current) -> Color {
        switch tint {
        case .primary:   return palette.primary
        case .secondary: return palette.secondary
        case .accent:    return palette.accent
        case .chrome:    return Color(red: 0.93, green: 0.96, blue: 1.00)
        }
    }

    /// Stroke style for the connecting beam at a given (faded) width.
    func beamStyle(width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round,
                    dash: dashed ? [max(0.5, width * 0.15), width * 1.5] : [])
    }

    /// A node shape (circle/square/diamond) centered at `p`, for Canvas filling.
    func dotPath(at p: CGPoint, size: CGFloat) -> Path {
        let r = CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)
        switch dot {
        case .circle: return Path(ellipseIn: r)
        case .square: return Path(roundedRect: r, cornerRadius: max(1, size * 0.2))
        case .diamond:
            var d = Path()
            d.move(to: CGPoint(x: r.midX, y: r.minY))
            d.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            d.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            d.addLine(to: CGPoint(x: r.minX, y: r.midY))
            d.closeSubpath()
            return d
        }
    }
}

enum TrailSkins {
    static let none = TrailSkin(id: "none", name: "Bare", text: "Nothing but the line. For purists.",
                                cost: 0, style: 1, dot: .circle, tint: .primary, size: 0, lineWidth: 0, dashed: false)
    static let all: [TrailSkin] = [
        TrailSkin(id: "comet", name: "Comet", text: "A live wire that opens up as your line grows.",
                  cost: 0, style: 0, dot: .circle, tint: .primary, size: 9, lineWidth: 4, dashed: false),
        none,
        TrailSkin(id: "pixel", name: "Pixel Dust", text: "Square bits that march along and shake loose.",
                  cost: 400, style: 2, dot: .square, tint: .secondary, size: 9, lineWidth: 5, dashed: true),
        TrailSkin(id: "laser", name: "Laser", text: "White hot and dead straight.",
                  cost: 500, style: 5, dot: .circle, tint: .accent, size: 4, lineWidth: 2, dashed: false),
        TrailSkin(id: "spark", name: "Spark", text: "Lightning between daemons. Never the same twice.",
                  cost: 600, style: 3, dot: .circle, tint: .accent, size: 6, lineWidth: 2.5, dashed: false),
        TrailSkin(id: "hexbits", name: "Hexbits", text: "A chain of hexagons, pulled tight.",
                  cost: 650, style: 6, dot: .square, tint: .primary, size: 10, lineWidth: 5, dashed: true),
        TrailSkin(id: "plasma", name: "Plasma", text: "Two strands that twist around each other.",
                  cost: 900, style: 4, dot: .diamond, tint: .secondary, size: 13, lineWidth: 7, dashed: false),
        TrailSkin(id: "void", name: "Voidstream", text: "A crack in the grid with stars behind it.",
                  cost: 1000, style: 7, dot: .diamond, tint: .primary, size: 12, lineWidth: 6.5, dashed: true),
        // ── Prestige (earn-only — the aspirational shelf, listed last) ──────────
        TrailSkin(id: "tracer", name: "Tracer", text: "Rounds fired down your own line.",
                  cost: 0, style: 10, dot: .circle, tint: .primary, size: 7, lineWidth: 3, dashed: true, prestige: .breachLayer(8)),
        TrailSkin(id: "chrome", name: "Chrome", text: "Liquid metal. It mirrors, whatever your colours are.",
                  cost: 0, style: 8, dot: .circle, tint: .chrome, size: 8, lineWidth: 3.5, dashed: false, prestige: .stars(12)),
        TrailSkin(id: "daybreak", name: "Daybreak", text: "A sunrise that runs along your line.",
                  cost: 0, style: 9, dot: .circle, tint: .accent, size: 11, lineWidth: 5.5, dashed: false, prestige: .dailyStreak(7)),
        TrailSkin(id: "tape", name: "Police tape", text: "Do not cross. You drew it, so you may.",
                  cost: 0, style: 11, dot: .square, tint: .accent, size: 9, lineWidth: 5, dashed: true, prestige: .threat(3)),
    ]
    static func byID(_ id: String) -> TrailSkin { all.first { $0.id == id } ?? none }
    /// Equipped skin — set at launch + on equip (mirrors `NeonTheme.current`).
    static var equipped: TrailSkin = none
}

/// A set of daemons (cosmetic): what everything on the grid is made of, in every mode.
/// Colours, life rings, clamps, hitboxes and lifespans never change, every kind keeps its
/// own silhouette, and a firewall is a red danger sign in all of them.
struct GlyphSet: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let text: String
    let cost: Int
    /// Which of the sets in LoadoutShapes.h; 0 is the crystals.
    let style: Int
    /// Signs drawn on the pieces: daemon, armored, cache, firewall, worm (the order of `BreachKind`).
    var signs: [String] = []
    var prestige: Prestige? = nil
}

enum GlyphSets {
    static let classic = GlyphSet(id: "classic", name: "Crystal", text: "Cut glass, lit from inside.", cost: 0, style: 0)

    static let all: [GlyphSet] = [
        classic,
        GlyphSet(id: "lcd", name: "Retro LCD", text: "Sprites from a handheld that never was.", cost: 700, style: 1),
        // Elder futhark — arcane sigils in the machine. Algiz (ᛉ) spikes = hazard.
        GlyphSet(id: "runes", name: "Runes", text: "Carved stone with a sign that glows.", cost: 800, style: 2,
                 signs: ["ᚠ", "ᛟ", "ᛜ", "ᛉ", "ᛋ"]),
        // Cyberpunk signage: 閉 = closed shell, 宝 = treasure, 危 = danger, 虫 = worm/bug.
        GlyphSet(id: "neotokyo", name: "Neo-Tokyo", text: "Street signs made of light.", cost: 900, style: 3,
                 signs: ["デ", "閉", "宝", "危", "虫"]),
        GlyphSet(id: "firefly", name: "Fireflies", text: "A glass cage with a light that breathes.", cost: 0, style: 4,
                 prestige: .breachLayer(5)),
    ]

    static func byID(_ id: String) -> GlyphSet { all.first { $0.id == id } ?? classic }
    /// Equipped set — applied at launch + on equip (mirrors `NeonTheme.current`).
    static var equipped: GlyphSet = classic
}

/// What hangs at the end of the tunnel (cosmetic, only ever earned). The Wardens of BREACH
/// and the targets of the campaign keep their own look: those tell you what you are up against.
struct CoreSkin: Identifiable, Sendable, Equatable {
    enum Look: Sendable, Equatable { case data, boss(Corp), singularity }
    let id: String
    let name: String
    let text: String
    let look: Look
    var prestige: Prestige? = nil
}

enum CoreSkins {
    static let data = CoreSkin(id: "data", name: "Data core", text: "The original. A new shape every layer.", look: .data)

    static let all: [CoreSkin] = [
        data,
        boss(.halcyon, id: "argus", "Argus eye", "It follows your finger. It blinks when you hurt it."),
        boss(.helix, id: "hydra", "Hydra heart", "It beats faster the closer it is to breaking."),
        boss(.aurum, id: "midas", "Midas vault", "The door gives way while you break it."),
        boss(.kryos, id: "zero", "Zero star", "Cold outside, on fire inside."),
        CoreSkin(id: "singularity", name: "Singularity", text: "Every daemon you break falls into it.",
                 look: .singularity, prestige: .breachLayer(12)),
    ]

    private static func boss(_ corp: Corp, id: String, _ name: String, _ text: String) -> CoreSkin {
        CoreSkin(id: id, name: name, text: text, look: .boss(corp), prestige: .boss(corp))
    }

    static func byID(_ id: String) -> CoreSkin { all.first { $0.id == id } ?? data }
    /// Equipped core — applied at launch + on equip (mirrors `NeonTheme.current`).
    static var equipped: CoreSkin = data
}

/// An app-icon cosmetic. `iconName` is the alternate `.appiconset` name passed to
/// `setAlternateIconName` (nil = the primary icon). Equipped state lives in iOS
/// itself (`UIApplication.alternateIconName`), not in the save.
struct AppIconStyle: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    /// Asset-catalog name for `setAlternateIconName`; nil = primary icon.
    let iconName: String?
    var prestige: Prestige? = nil
}

enum AppIconStyles {
    static let all: [AppIconStyle] = [
        AppIconStyle(id: "classic", name: "Classic", iconName: nil),
        // The prestige icon for cracking the whole campaign — the Monolith in gold.
        AppIconStyle(id: "monolith", name: "Monolith Gold", iconName: "AppIconMonolith",
                     prestige: .campaignComplete),
        AppIconStyle(id: "wanted", name: "Red Notice", iconName: "AppIconWanted",
                     prestige: .threat(6)),
    ]
}

/// The prestige-unlock sweep (Cosmetics 2.0). Lives in the UI layer because the UI
/// owns the cosmetics catalog (GameStore is deliberately catalog-agnostic); the pure
/// rule itself is `Prestige.met` in Core. Idempotent, retroactive (a player who
/// already has 24★ is granted on the next sweep) and permanent (grants never revoke).
enum PrestigeUnlocks {
    /// Grant anything newly earned, and return it for the celebration.
    @MainActor
    static func sync(store: GameStore) -> [LoadoutItem] {
        let feats = store.feats
        return LoadoutItem.all.filter { item in
            guard let goal = item.prestige, goal.met(feats) else { return false }
            return item.grant(in: store)
        }
    }

    /// The look that the next few BREACH layers bring, for the end of a run.
    static func next(after layer: Int) -> (item: LoadoutItem, layer: Int)? {
        LoadoutItem.all.compactMap { item in
            guard case let .breachLayer(goal) = item.prestige, goal > layer else { return nil }
            return (item, goal)
        }
        .min { $0.layer < $1.layer }
    }
}

/// Centralized neon-cyberpunk design tokens. Colors come from the equipped
/// `Palette` (cosmetic), so swapping a palette recolors the whole game. `danger`,
/// `textPrimary` and `textDim` are fixed for readability (ground-truth Part 2.4).
enum NeonTheme {
    /// The equipped palette. Set at launch + when the player equips one.
    static var current: Palette = Palettes.classic

    static var background: Color { current.background }
    static var gridLine: Color { current.primary }
    static var gridLineDim: Color { current.gridDim }
    static var cyan: Color { current.primary }
    static var magenta: Color { current.secondary }
    static var gold: Color { current.accent }
    static let danger = Color(red: 1.00, green: 0.18, blue: 0.30)   // firewall red — fixed
    static let textPrimary = Color.white
    static let textDim = Color(white: 0.65)

    /// Reusable outer-glow modifier for neon elements.
    static func glow(_ color: Color, radius: CGFloat = 12) -> some View {
        Rectangle().fill(.clear).shadow(color: color, radius: radius)
    }
}

extension View {
    /// Applies a layered neon glow (calm at rest — use sparingly per Part 2.4).
    func neonGlow(_ color: Color, radius: CGFloat = 10) -> some View {
        self.shadow(color: color.opacity(0.9), radius: radius)
            .shadow(color: color.opacity(0.5), radius: radius * 2)
    }

    /// Presents a "chrome" screen (menu/shop/codex/onboarding) as a centered column.
    ///
    /// - iPhone: caps to `maxWidth` and centers (the cap exceeds the screen width, so
    ///   it's effectively a no-op — the phone layout fills the screen).
    /// - iPad: lays the content out on a phone-width *design canvas* and **uniformly
    ///   scales it up** to fill the screen height, so type, icons and spacing all grow
    ///   together (a phone-sized column with phone-sized fonts looks tiny on a 4:3 iPad).
    ///   Scaling the whole canvas keeps the composition identical to iPhone, just bigger,
    ///   and keeps any inner `ScrollView` viewport correct (its height scales to fill).
    func playColumn(_ maxWidth: CGFloat = 480) -> some View {
        modifier(PlayColumn(base: maxWidth))
    }

    /// The screens over a run (draft, pause, recap): the whole screen as one design canvas, so
    /// on iPad they grow by the same factor as the menus while their backgrounds still reach the edges.
    func playCanvas(_ size: CGSize) -> some View {
        modifier(PlayCanvas(size: size))
    }

    /// Words shown during a run, at the size `BreachLayout` has made room for.
    func runText() -> some View { modifier(RunText()) }
}

private struct PlayCanvas: ViewModifier {
    let size: CGSize
    @Environment(\.horizontalSizeClass) private var hSize

    func body(content: Content) -> some View {
        let scale = hSize == .regular ? PlayColumn.scale(size, base: 480) : 1
        content
            // Already enlarged here: a `playColumn` inside must not do it again.
            .environment(\.horizontalSizeClass, .compact)
            .frame(width: size.width / scale, height: size.height / scale)
            .scaleEffect(scale)
            .frame(width: size.width, height: size.height)
    }
}

private struct RunTextScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    var runTextScale: CGFloat {
        get { self[RunTextScaleKey.self] }
        set { self[RunTextScaleKey.self] = newValue }
    }
}

private struct RunText: ViewModifier {
    @Environment(\.runTextScale) private var scale
    func body(content: Content) -> some View { Enlarged(scale: scale) { content.scaleEffect(scale) } }
}

/// Unlike `scaleEffect` alone, this also takes up the larger room, and offers its content less of it.
private struct Enlarged: Layout {
    let scale: CGFloat

    private func inner(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width.map { $0 / scale }, height: proposal.height.map { $0 / scale })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(inner(proposal)) ?? .zero
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: inner(proposal))
    }
}

/// Implements `playColumn` — see its doc. iPad uses a scaled design canvas; the scale
/// is capped so it never blows the column wider than a comfortable reading measure.
struct PlayColumn: ViewModifier {
    let base: CGFloat
    @Environment(\.horizontalSizeClass) private var hSize

    /// Scale to fill height, but cap so the column stays a readable width and
    /// we don't over-magnify on very tall/large iPads.
    static func scale(_ size: CGSize, base: CGFloat) -> CGFloat {
        let byHeight = size.height / 900.0       // 900pt ≈ the phone design height
        let byWidth  = (size.width * 0.82) / base // leave a neon margin around it
        return max(1.15, min(1.7, min(byHeight, byWidth)))
    }

    func body(content: Content) -> some View {
        if hSize == .regular {
            // iPad: scale a `base`-wide design canvas up to fill the height.
            GeometryReader { geo in
                let scale = Self.scale(geo.size, base: base)
                content
                    .frame(width: base, height: geo.size.height / scale)
                    .scaleEffect(scale)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
            }
        } else {
            content
                .frame(maxWidth: base)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}

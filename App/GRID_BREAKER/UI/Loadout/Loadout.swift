import CoreText
import Metal
import SwiftUI
import UIKit
import simd

/// The five shelves of the Loadout. An app icon is the one thing here that is not on the board.
enum LoadoutSlot: String, CaseIterable, Identifiable {
    case line = "Line", daemons = "Daemons", core = "Core", palette = "Colours", icon = "Icon"
    var id: String { rawValue }
}

/// One look, whatever it is: a price or a goal, a place in the save, and the static that applies it.
enum LoadoutItem: Identifiable, Equatable {
    case line(TrailSkin)
    case daemons(GlyphSet)
    case core(CoreSkin)
    case palette(Palette)
    case icon(AppIconStyle)

    static let all = LoadoutSlot.allCases.flatMap(items)

    static func items(_ slot: LoadoutSlot) -> [LoadoutItem] {
        switch slot {
        case .line:    return TrailSkins.all.map(LoadoutItem.line)
        case .daemons: return GlyphSets.all.map(LoadoutItem.daemons)
        case .core:    return CoreSkins.all.map(LoadoutItem.core)
        case .palette: return Palettes.all.map(LoadoutItem.palette)
        case .icon:    return AppIconStyles.all.map(LoadoutItem.icon)
        }
    }

    var slot: LoadoutSlot {
        switch self {
        case .line: return .line
        case .daemons: return .daemons
        case .core: return .core
        case .palette: return .palette
        case .icon: return .icon
        }
    }

    /// The id in the save. Only unique within a slot.
    var key: String {
        switch self {
        case let .line(x): return x.id
        case let .daemons(x): return x.id
        case let .core(x): return x.id
        case let .palette(x): return x.id
        case let .icon(x): return x.id
        }
    }

    var id: String { "\(slot.rawValue).\(key)" }

    var name: String {
        switch self {
        case let .line(x): return x.name
        case let .daemons(x): return x.name
        case let .core(x): return x.name
        case let .palette(x): return x.name
        case let .icon(x): return x.name
        }
    }

    var text: String {
        switch self {
        case let .line(x): return x.text
        case let .daemons(x): return x.text
        case let .core(x): return x.text
        case .palette: return "Recolours everything but the firewalls."
        case .icon: return "The icon on your Home Screen."
        }
    }

    /// What it is called away from its shelf: "Laser line", "Abyss colours".
    var fullName: String {
        switch self {
        case .line: return "\(name) line"
        case .daemons: return self.name
        case .core: return name
        case .palette: return "\(name) colours"
        case .icon: return "\(name) app icon"
        }
    }

    /// Credits; 0 for what is free or can only be earned.
    var cost: Int {
        switch self {
        case let .line(x): return x.cost
        case let .daemons(x): return x.cost
        case let .palette(x): return x.cost
        case .core, .icon: return 0
        }
    }

    /// Earn-only: what to do for it. Never for sale.
    var prestige: Prestige? {
        switch self {
        case let .line(x): return x.prestige
        case let .daemons(x): return x.prestige
        case let .core(x): return x.prestige
        case let .palette(x): return x.prestige
        case let .icon(x): return x.prestige
        }
    }

    /// A sample of it for the stage. An app icon is a picture, not a thing on the stage.
    var sample: StageProp.Kind? {
        switch self {
        case let .line(x): return .line(x)
        case let .daemons(x): return .daemons(x.style)
        case let .core(x): return .core(x.look)
        case let .palette(x): return .palette(x)
        case .icon: return nil
        }
    }
}

@MainActor
extension LoadoutItem {
    func isOwned(in store: GameStore) -> Bool {
        switch self {
        case .line: return store.ownsTrail(key)
        case .daemons: return store.ownsGlyphs(key)
        case .core: return store.ownsCore(key)
        case .palette: return store.ownsPalette(key)
        case .icon: return store.ownsIcon(key)
        }
    }

    func isEquipped(in store: GameStore) -> Bool {
        switch self {
        case .line: return store.equippedTrailID == key
        case .daemons: return store.equippedGlyphID == key
        case .core: return store.equippedCoreID == key
        case .palette: return store.equippedPaletteID == key
        case let .icon(style): return UIApplication.shared.alternateIconName == style.iconName
        }
    }

    /// The four looks that are equipped right now, from the save to the statics the stage reads.
    static func applyEquipped(from store: GameStore) {
        NeonTheme.current = Palettes.byID(store.equippedPaletteID)
        TrailSkins.equipped = TrailSkins.byID(store.equippedTrailID)
        GlyphSets.equipped = GlyphSets.byID(store.equippedGlyphID)
        CoreSkins.equipped = CoreSkins.byID(store.equippedCoreID)
    }

    /// True when the save changed.
    func grant(in store: GameStore) -> Bool {
        switch self {
        case .line: return store.grantTrail(id: key)
        case .daemons: return store.grantGlyphs(id: key)
        case .core: return store.grantCore(id: key)
        case .palette: return store.grantPalette(id: key)
        case .icon: return store.grantIcon(id: key)
        }
    }

    func buy(in store: GameStore) -> Bool {
        guard prestige == nil else { return false }
        switch self {
        case .line: return store.buyTrail(id: key, cost: cost)
        case .daemons: return store.buyGlyphs(id: key, cost: cost)
        case .palette: return store.buyPalette(id: key, cost: cost)
        case .core, .icon: return false
        }
    }

    /// Puts it on. iOS shows its own alert for an app icon, and tells us later whether it worked.
    func equip(in store: GameStore, onIcon: @escaping @MainActor () -> Void = {}) {
        switch self {
        case .line: store.equipTrail(key)
        case .daemons: store.equipGlyphs(key)
        case .core: store.equipCore(key)
        case .palette: store.equipPalette(key)
        case let .icon(style):
            guard UIApplication.shared.supportsAlternateIcons else { return }
            UIApplication.shared.setAlternateIconName(style.iconName) { _ in Task { @MainActor in onIcon() } }
        }
        Self.applyEquipped(from: store)
    }
}

/// What the scene needs to know about the line, the daemons and the core.
struct Wear: Equatable {
    var line = 0
    var set = 0
    var core = CoreSkin.Look.data

    static func equipped() -> Wear {
        Wear(line: TrailSkins.equipped.style, set: GlyphSets.equipped.style, core: CoreSkins.equipped.look)
    }
}

/// The eye of ARGUS as a core: it looks at your finger, and shuts when it is hit.
struct CoreLook {
    private(set) var gaze = Vec.zero
    private(set) var lid: Float = 1

    /// `finger`: from the core, in boards.
    mutating func follow(_ finger: Vec?, hit: Float, time: Float, _ dt: Float) {
        lid += ((hit > 0.55 ? 0.12 : 1) - lid) * min(1, dt * 16)
        let goal = finger.map { simd_clamp($0 * 1.2, Vec(-1, -1), Vec(1, 1)) } ?? Vec(sin(time * 0.7) * 0.4, 0.3)
        gaze += (goal - gaze) * min(1, dt * 9)
    }
}

extension GridNode {
    /// Has a number or a symbol of its own on top, so it stays a plain crystal in every set.
    var hasOwnSign: Bool { setOrder != nil || type == .powerUp || type == .intrusion }
}

/// The signs of Runes and Neo-Tokyo as one small texture: a column per kind, a row per set.
enum GlyphAtlas {
    private static let cell = 192

    static func make(_ device: MTLDevice) -> MTLTexture? {
        let sets = [2, 3].map { style in GlyphSets.all.first { $0.style == style }?.signs ?? [] }
        let width = cell * 5, height = cell * sets.count
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        d.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: d),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (row, signs) in sets.enumerated() {
            for (column, sign) in signs.enumerated() {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: sign, attributes: [
                    .font: UIFont.systemFont(ofSize: CGFloat(cell) * 0.72, weight: .heavy), .foregroundColor: UIColor.white,
                    .strokeColor: UIColor.white, .strokeWidth: row == 0 ? -7 : 0,     // runes only come in one, thin weight
                ]))
                // Centred on its ink, not on its line: runes sit low in theirs. The first row is at the top.
                context.textPosition = .zero
                let ink = CTLineGetImageBounds(line, context)
                context.textPosition = CGPoint(x: (CGFloat(column) + 0.5) * CGFloat(cell) - ink.midX,
                                               y: CGFloat(height) - (CGFloat(row) + 0.5) * CGFloat(cell) - ink.midY)
                CTLineDraw(line, context)
            }
        }
        guard let bytes = context.data else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: context.bytesPerRow)
        return texture
    }
}

// MARK: Samples on the stage

extension BreachScene {
    /// A taste of a look on the card that sells it, drawn by the very shaders the game uses.
    func drawSample(_ kind: StageProp.Kind, _ p: Vec, _ r: Float, alpha: Float) {
        func node(_ kind: BreachKind, _ at: Vec, _ size: Float, _ tint: Tint, _ set: Int) {
            put(.node, p + at * r, Vec(repeating: r * size), tint, alpha: alpha, seed: Float(kind.rawValue) * 2 + 1, extra: 0,
                kind.look(in: set), -1, 0, 1)
        }
        switch kind {
        case let .line(skin):
            let a = p + Vec(-1.15, 0.38) * r, b = p + Vec(-0.05, -0.42) * r, c = p + Vec(1.15, 0.30) * r
            for (i, part) in [(a, b), (b, c)].enumerated() {
                putSegment(.wire, part.0, part.1, width: 22 * min(1.2, r / 34), pad: 3, colors.wire(of: skin), alpha: alpha,
                           seed: Float(i + 1), 1.6, 0.7, Float(skin.style))
            }
        case let .daemons(set):
            node(.daemon, Vec(-0.62, -0.12), 0.78, colors.primary, set)
            node(.firewall, Vec(0.66, 0.22), 0.62, Colors.danger, set)
        case let .core(look):
            drawSkin(p, r * (look == .singularity ? 0.62 : 0.72), colors.primary, alpha: alpha,
                     shape: floor(time / 2).truncatingRemainder(dividingBy: 4), damage: 0.18, hit: 0, wearing: look)
        case let .palette(palette):
            let c = Colors.of(palette, TrailSkins.none)
            node(.daemon, Vec(-0.80, 0.10), 0.62, c.primary, 0)
            node(.armored, Vec(0, -0.12), 0.62, c.armored, 0)
            node(.cache, Vec(0.80, 0.10), 0.62, c.cache, 0)
        case .boss, .piece:
            break
        }
    }
}

extension BreachScene.Colors {
    @MainActor func wire(of skin: TrailSkin) -> Tint {
        switch skin.tint {
        case .primary:   return primary
        case .secondary: return secondary
        case .accent:    return accent
        case .chrome:    return skin.color().tint
        }
    }
}

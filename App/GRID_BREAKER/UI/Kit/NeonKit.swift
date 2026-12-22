import SwiftUI

// The shared look of every screen: chamfered glass over the live tunnel, slanted
// headings, one bright action per screen. BREACH and the menus use the same parts.

/// A rectangle with its top-left and bottom-right corners cut off. The silhouette of
/// everything you can press.
struct CutCorner: Shape {
    var cut: CGFloat = 12

    init(_ cut: CGFloat = 12) { self.cut = cut }

    func path(in rect: CGRect) -> Path {
        let c = min(cut, min(rect.width, rect.height) / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
        p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
        p.closeSubpath()
        return p
    }
}

/// A bar with slanted ends, for RAM, heat and progress.
struct SlantBar: Shape {
    var fraction: Double = 1
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let lean = rect.height * 0.45
        let end = lean + (rect.width - lean) * min(1, max(0, fraction))
        guard fraction > 0.002 else { return Path() }
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + lean, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + end, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + end - lean, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

extension Font {
    /// Headings, numbers and actions: heavy, slanted, monospaced.
    static func neonTitle(_ size: CGFloat) -> Font {
        .system(size: size, weight: .black, design: .monospaced).italic()
    }
    static func neonBody(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension NeonTheme {
    /// Dark glass: opaque enough to read on, thin enough to feel the tunnel move behind it.
    static var panel: LinearGradient {
        LinearGradient(colors: [Color.blend(background, cyan, 0.16).opacity(0.90), background.opacity(0.88)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension View {
    /// Glass card with a lit left edge. `lit` marks the thing that is selected or next.
    func neonPanel(_ tint: Color = NeonTheme.cyan, lit: Bool = false, cut: CGFloat = 12) -> some View {
        background {
            ZStack(alignment: .leading) {
                CutCorner(cut).fill(NeonTheme.panel)
                if lit { CutCorner(cut).fill(tint.opacity(0.14)) }
                Rectangle().fill(tint.opacity(lit ? 1 : 0.65)).frame(width: 3)
                CutCorner(cut).stroke(tint.opacity(lit ? 0.9 : 0.22), lineWidth: lit ? 1.5 : 1)
            }
            .clipShape(CutCorner(cut))
        }
    }
}

/// Title row of every menu screen, with an optional fact on the right.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var tint: Color
    let trailing: Trailing

    init(_ title: String, tint: Color = NeonTheme.cyan, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.tint = tint
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.neonTitle(30))
                .foregroundStyle(NeonTheme.textPrimary)
                .shadow(color: tint, radius: 12)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            trailing
        }
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(_ title: String, tint: Color = NeonTheme.cyan) { self.init(title, tint: tint) { EmptyView() } }
}

/// The one thing to do on a screen: a solid neon slab.
struct NeonCTA: View {
    let title: String
    var detail: String?
    var tint: Color = NeonTheme.cyan
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).font(.neonTitle(25))
                Spacer(minLength: 8)
                if let detail {
                    Text(detail).font(.neonBody(13, .bold)).opacity(0.75)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color(red: 0.01, green: 0.02, blue: 0.05))
            .padding(.horizontal, 22).padding(.vertical, 20)
            .frame(maxWidth: .infinity)
            .background(CutCorner(16).fill(tint))
            .shadow(color: tint.opacity(0.55), radius: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Secondary actions: dark glass with a coloured edge.
struct TerminalButton: View {
    let title: String
    let color: Color
    var wide: Bool = false        // fill the container width (uniform menu buttons)
    let action: () -> Void

    var body: some View {
        Button(action: action) { TerminalButtonLabel(title: title, color: color, wide: wide) }
            .buttonStyle(TerminalButtonStyle())
    }
}

struct TerminalButtonLabel: View {
    let title: String
    let color: Color
    var wide = false

    var body: some View {
        Text(title)
            .font(.neonBody(15, .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(color == NeonTheme.textDim ? NeonTheme.textPrimary : color)
            .padding(.horizontal, 14).padding(.vertical, 14)
            .frame(maxWidth: wide ? .infinity : nil)
            .neonPanel(color, cut: 10)
            .contentShape(Rectangle())
    }
}

/// Small outlined label at the end of a row: a price, an action, a state.
struct NeonTag: View {
    let text: String
    let tint: Color
    var filled = false

    var body: some View {
        Text(text)
            .font(.neonBody(13, .bold))
            .foregroundStyle(filled ? NeonTheme.background : tint)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(CutCorner(7).fill(filled ? tint : tint.opacity(0.08)))
            .overlay(CutCorner(7).stroke(tint, lineWidth: filled ? 0 : 1.5))
    }
}

struct CreditsLabel: View {
    let credits: Int

    var body: some View {
        Label("\(credits.formatted()) CR", systemImage: "bitcoinsign.circle.fill")
            .font(.neonBody(16, .bold))
            .foregroundStyle(NeonTheme.gold)
            .fixedSize()
    }
}

/// Darkens the lower part of the stage so words read, and leaves the core visible.
struct Scrim: View {
    var body: some View {
        LinearGradient(stops: [.init(color: NeonTheme.background.opacity(0), location: 0),
                               .init(color: NeonTheme.background.opacity(0.92), location: 0.55)],
                       startPoint: .top, endPoint: .bottom)
            .padding(.vertical, -80)
    }
}

/// The last row of a scrolling text fades out: there is more below.
struct FadesOut: ViewModifier {
    func body(content: Content) -> some View {
        content.mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 34)
            }
        }
    }
}

struct RunStat: View {
    let label: String
    let value: Int

    init(_ label: String, _ value: Int) {
        self.label = label
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(.neonTitle(25)).foregroundStyle(NeonTheme.textPrimary)
            Text(label).font(.neonBody(12)).foregroundStyle(NeonTheme.textDim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

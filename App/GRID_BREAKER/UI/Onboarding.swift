import SwiftUI

// What helps a player find the way: one page for whoever comes from an older version, a short
// word before the tap mode, and the pointer to the next thing to try. The opening itself is
// part of the first run (BreachModel).

/// Shown once to players from before BREACH. The game they knew has moved, not gone.
struct WhatsNewView: View {
    let credits: Int
    let onShow: () -> Void
    let onMenu: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Version 2.0").font(.neonBody(14, .semibold)).foregroundStyle(NeonTheme.magenta)
            Text("Draw,\ndon't tap").font(.neonTitle(46)).foregroundStyle(NeonTheme.textPrimary)
                .shadow(color: NeonTheme.cyan, radius: 18)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .vertical) {
                news
                ScrollView { news.padding(.bottom, 30) }
                    .scrollIndicatorsFlash(onAppear: true)
                    .modifier(FadesOut())
            }
            .frame(maxHeight: .infinity, alignment: .top)
            NeonCTA(title: "Show me", detail: "1 minute", action: onShow)
            TerminalButton(title: "Menu", color: NeonTheme.textDim, wide: true, action: onMenu)
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    private var news: some View {
        VStack(alignment: .leading, spacing: 16) {
            row("scribble", NeonTheme.cyan, "Breach",
                "Pull one line through the daemons, let go and break the core. This is the main game now.")
            row("flag.fill", NeonTheme.magenta, "A new campaign",
                "Four megacorps, twelve jobs and four bosses. The map starts fresh.")
            row("infinity", NeonTheme.cyan, "Endless is called Classic",
                "Same rules, same scores. You find it at the bottom of the menu.")
            row("checkmark.circle.fill", NeonTheme.gold, "What you earned is still yours",
                credits > 0 ? "Your \(credits.formatted()) Credits, your upgrades and your looks. Achievements moved to your rap sheet."
                            : "Your upgrades and your looks. Achievements moved to your rap sheet.")
        }
        .padding(.top, 6)
    }

    private func row(_ symbol: String, _ tint: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(tint)
                .shadow(color: tint, radius: 7)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.neonBody(16, .bold)).foregroundStyle(NeonTheme.textPrimary)
                Text(text).font(.neonBody(14)).foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Before the first Classic run. Whoever learned to draw lines would draw them there too.
struct ClassicIntro: View {
    static let id = "intro.classic"
    let onPlay: () -> Void
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader("Classic")
            Text("The original game. Here you tap, you don't draw.")
                .font(.neonBody(16)).foregroundStyle(NeonTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            JobSteps(steps: ["Tap a daemon before it fades. Every hit refills your RAM.",
                             "Never tap a red firewall. It ends the run at once.",
                             "Keep hitting without a miss to start Fever: double points."],
                     tint: NeonTheme.cyan)
            Spacer(minLength: 0)
            NeonCTA(title: "Jack in", action: onPlay)
            TerminalButton(title: "Back", color: NeonTheme.textDim, wide: true, action: onBack)
        }
        .padding(24)
    }
}

/// On a recap: the one thing to try next.
struct GuideRow: View {
    let step: GuideStep
    let action: () -> Void

    private var look: (title: String, symbol: String, tint: Color) {
        switch step {
        case .upgrade:   return ("Cyberdeck", "cpu.fill", NeonTheme.gold)
        case .campaign:  return ("Campaign", "flag.fill", NeonTheme.cyan)
        case .daily:     return ("Daily hack", "calendar", NeonTheme.magenta)
        case .look:      return ("Loadout", "paintpalette.fill", NeonTheme.gold)
        case .modifiers: return ("Modifiers", "slider.horizontal.3", NeonTheme.cyan)
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: look.symbol)
                    .font(.system(size: 19, weight: .bold)).foregroundStyle(look.tint)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next: \(look.title)").font(.neonBody(15, .bold)).foregroundStyle(NeonTheme.textPrimary)
                    Text(step.pitch).font(.neonBody(13)).foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(look.tint)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .neonPanel(look.tint, lit: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Sits in the corner of the menu tile that is up next.
struct NextTag: View {
    let tint: Color

    var body: some View {
        Text("Next")
            .font(.neonBody(11, .heavy))
            .foregroundStyle(NeonTheme.background)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(tint)
    }
}

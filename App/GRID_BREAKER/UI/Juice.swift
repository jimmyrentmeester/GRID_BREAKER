import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Haptics

/// Thin wrapper over UIKit feedback generators. Haptics replace the missing
/// physical resistance of a touchscreen (brief §10.6). No-op where UIKit is
/// absent so the Core/UI stays portable.
@MainActor
final class Haptics {
    /// Global on/off (player preference), set at launch + from Settings. Mirrors
    /// `AudioEngine.enabled` / `NeonTheme.current` — a simple shared switch.
    static var enabled = true

    #if canImport(UIKit)
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let notify = UINotificationFeedbackGenerator()
    #endif

    func prepare() {
        #if canImport(UIKit)
        light.prepare(); medium.prepare(); rigid.prepare()
        #endif
    }

    enum Tap { case light, medium, rigid, soft }

    func impact(_ tap: Tap) {
        guard Haptics.enabled else { return }
        #if canImport(UIKit)
        switch tap {
        case .light:  light.impactOccurred()
        case .medium: medium.impactOccurred(intensity: 0.9)
        case .rigid:  rigid.impactOccurred()
        case .soft:   soft.impactOccurred(intensity: 0.6)
        }
        #endif
    }

    /// Fire a tap at an explicit intensity (0…1). Used to ramp feel with a streak.
    func impact(_ tap: Tap, intensity: Double) {
        guard Haptics.enabled else { return }
        #if canImport(UIKit)
        let i = CGFloat(max(0, min(1, intensity)))
        switch tap {
        case .light:  light.impactOccurred(intensity: i)
        case .medium: medium.impactOccurred(intensity: i)
        case .rigid:  rigid.impactOccurred(intensity: i)
        case .soft:   soft.impactOccurred(intensity: i)
        }
        #endif
    }

    /// A nimble decode's tactile weight, ramped by the clean-hit `streak` toward the
    /// fever `threshold` (mirrors the rising decode arpeggio). The chain climbs through
    /// generator *bands* (light → medium → rigid) so milestones land as felt "notches",
    /// with a smooth intensity ramp inside each band. Fever decodes hit sharp + full.
    func decodeStreak(_ streak: Int, threshold: Int, fever: Bool) {
        guard Haptics.enabled else { return }
        let denom = threshold > 0 ? Double(threshold) : 8
        let t = min(1, Double(max(0, streak)) / denom)
        if fever {
            impact(.rigid, intensity: 1.0)            // fever: every hit sharp + full
        } else if t >= 0.75 {
            impact(.rigid, intensity: 0.7 + 0.3 * t)  // near fever: sharp notch
        } else if t >= 0.40 {
            impact(.medium, intensity: 0.55 + 0.45 * t)
        } else {
            impact(.light, intensity: 0.5 + 0.4 * t)
        }
    }

    func error() {
        guard Haptics.enabled else { return }
        #if canImport(UIKit)
        notify.notificationOccurred(.error)
        #endif
    }

    func success() {
        guard Haptics.enabled else { return }
        #if canImport(UIKit)
        notify.notificationOccurred(.success)
        #endif
    }
}

// MARK: - Colour

extension Color {
    /// Linear RGB blend a→b at t∈0…1 (for the streak's cyan→gold "heating up" shift).
    static func blend(_ a: Color, _ b: Color, _ t: Double) -> Color {
        #if canImport(UIKit)
        let f = CGFloat(max(0, min(1, t)))
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        UIColor(a).getRed(&ar, green: &ag, blue: &ab, alpha: &aa)
        UIColor(b).getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return Color(red: ar + (br - ar) * f, green: ag + (bg - ag) * f, blue: ab + (bb - ab) * f)
        #else
        return t < 0.5 ? a : b
        #endif
    }
}

// MARK: - Button feel

/// Micro press-response for terminal buttons (skill §2: every tap a 0.06 s dip).
struct TerminalButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.55),
                       value: configuration.isPressed)
    }
}

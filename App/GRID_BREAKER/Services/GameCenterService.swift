import Foundation
import GameKit
import UIKit

// MARK: - Game Center IDs (must match App Store Connect exactly)
//
// Configure these under App Store Connect → GRID_BREAKER → Game Center before
// they will accept submissions. Until then, reporting fails silently — by
// design, Game Center is *report-only* and can never affect a session.

/// Leaderboards. `endless` is classic (all-time); `daily` should be created as a
/// recurring leaderboard (daily reset) so it mirrors the in-game daily challenge.
enum GCLeaderboard: String {
    case breach  = "nl.gridbreaker.lb.breach"
    case endless = "nl.gridbreaker.lb.endless"
    /// Not the board of v1.3 (`nl.gridbreaker.lb.daily`): those are tap scores, far lower than these.
    case daily   = "nl.gridbreaker.lb.dailybreach"
}

// MARK: - Diagnostics

/// Lightweight console trace for Game Center wiring (Debug only). Game Center is
/// report-only and fails silently by design in Release; this makes auth/submit
/// outcomes visible while debugging "scores don't show up" — without changing any
/// shipping behavior. View it in the Xcode console (or Console.app for a device run).
@inline(__always)
func gcLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    print("🎮 [GameCenter] \(message())")
    #endif
}

// MARK: - Service

/// Report-only bridge to Game Center. The engine stays the sole authority
/// (ground-truth Part 1.1): this type *observes* finished snapshots and engine
/// events and forwards them — it never feeds anything back into a session, and
/// every call is a no-op when the player declined Game Center.
///
/// Auth is optional by design: the local save (`GameStore`) remains the offline
/// source of truth; Game Center only mirrors results for global boards/badges.
@MainActor
@Observable
final class GameCenterService {
    static let shared = GameCenterService()
    private init() {}

    private(set) var isAuthenticated = false
    /// How far each achievement was reported this launch, in percent, so nothing goes out twice.
    @ObservationIgnored private var reported: [String: Double] = [:]
    /// Whether the menu hub is on screen (drives the floating access point).
    var menuVisible = false { didSet { updateAccessPoint() } }

    // MARK: Authentication

    /// Kick off Game Center auth. Safe to call once at launch: presents Apple's
    /// sheet if needed; if the player declines (or the account is restricted),
    /// the game continues untouched and every report below becomes a no-op.
    func authenticate(onAuthenticated: (@MainActor () -> Void)? = nil) {
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let error { gcLog("Auth error: \(error.localizedDescription)") }
                if let viewController {
                    Self.present(viewController)
                    return
                }
                self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                gcLog(self.isAuthenticated
                      ? "Authenticated as \(GKLocalPlayer.local.alias)"
                      : "Not authenticated (player declined or account restricted) — reports are no-ops")
                self.updateAccessPoint()
                if self.isAuthenticated {
                    self.verifyLeaderboards()   // surfaces missing/misnamed boards (Debug)
                    onAuthenticated?()
                }
            }
        }
    }

    /// Debug diagnostic: ask Game Center which of our leaderboard IDs actually exist
    /// in App Store Connect. The #1 cause of "leaderboards don't work in production"
    /// is the boards not being created — or not yet live — under the *exact* IDs the
    /// code uses. This surfaces that in the console instead of failing silently.
    /// No-op in Release (the body is Debug-only).
    func verifyLeaderboards() {
        #if DEBUG
        let ids = [GCLeaderboard.breach, .endless, .daily].map(\.rawValue)
        Task {
            do {
                let boards = try await GKLeaderboard.loadLeaderboards(IDs: ids)
                let found = Set(boards.map(\.baseLeaderboardID))
                for id in ids {
                    gcLog(found.contains(id)
                          ? "Leaderboard OK: \(id)"
                          : "Leaderboard MISSING in App Store Connect: \(id)")
                }
            } catch {
                gcLog("Leaderboard lookup failed: \(error.localizedDescription)")
            }
        }
        #endif
    }

    /// Present Apple's auth sheet over whatever is frontmost.
    private static func present(_ viewController: UIViewController) {
        let root = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .first
        var top = root
        while let presented = top?.presentedViewController { top = presented }
        top?.present(viewController, animated: true)
    }

    /// Apple's floating Game Center widget — menu hub only, never in a session
    /// (nothing may overlay the grid mid-run).
    private func updateAccessPoint() {
        GKAccessPoint.shared.location = .topTrailing
        GKAccessPoint.shared.showHighlights = false
        GKAccessPoint.shared.isActive = isAuthenticated && menuVisible
    }

    // MARK: Reporting (all fire-and-forget, all gated on auth)

    /// Submit a final score to a leaderboard.
    func submit(score: Int, to board: GCLeaderboard) {
        guard isAuthenticated, score > 0 else { return }
        Task {
            do {
                try await GKLeaderboard.submitScore(score, context: 0,
                                                    player: GKLocalPlayer.local,
                                                    leaderboardIDs: [board.rawValue])
                gcLog("Submitted \(score) → \(board.rawValue)")
            } catch {
                gcLog("Submit FAILED \(score) → \(board.rawValue): \(error.localizedDescription)")
            }
        }
    }

    /// Re-submit the player's existing local bests right after auth, so scores earned
    /// before Game Center was reachable (player declined earlier, was offline, or the
    /// boards only just went live) show up retroactively. Game Center keeps only a
    /// player's *highest* score per board, so re-submitting an already-present score is
    /// harmless. `dailyBest` should already be 0 unless it belongs to today's recurring
    /// period (GameStore filters it), so it's only pushed when still relevant.
    func submitBacklog(breachBest: Int, endlessBest: Int, dailyBest: Int) {
        guard isAuthenticated else { return }
        if breachBest > 0 { gcLog("Backlog breach best \(breachBest)"); submit(score: breachBest, to: .breach) }
        if endlessBest > 0 { gcLog("Backlog endless best \(endlessBest)"); submit(score: endlessBest, to: .endless) }
        if dailyBest > 0 { gcLog("Backlog daily best \(dailyBest)"); submit(score: dailyBest, to: .daily) }
    }

    /// Copy the rap sheet to Game Center: what was filed, and how far along the rest is. The game shows its own
    /// banner, so Apple's stays away. A sealed charge only shows up once it is open.
    func mirror(_ sheet: RapSheet) {
        guard isAuthenticated else { return }
        let news = Charge.all.compactMap { charge -> GKAchievement? in
            let percent = sheet.isFiled(charge) ? 100 : charge.isSealed ? 0 : (sheet.fraction(charge) * 100).rounded(.down)
            guard percent > reported[charge.id] ?? 0 else { return nil }
            reported[charge.id] = percent
            let achievement = GKAchievement(identifier: charge.gameCenterID)
            achievement.percentComplete = percent
            achievement.showsCompletionBanner = false
            return achievement
        }
        guard !news.isEmpty else { return }
        Task {
            do {
                try await GKAchievement.report(news)
                gcLog("Reported \(news.count) achievements")
            } catch {
                // Offline, or not made in App Store Connect yet: the sheet has it, the next mirror tries again.
                gcLog("Achievement report FAILED: \(error.localizedDescription)")
                for achievement in news { reported[achievement.identifier.components(separatedBy: ".").last ?? ""] = nil }
            }
        }
    }

    /// Ids of the achievements this player has completed, also with an older version or on another device.
    func completed() async -> Set<String>? {
        guard isAuthenticated, let all = try? await GKAchievement.loadAchievements() else { return nil }
        return Set(all.filter(\.isCompleted).map(\.identifier))
    }
}

import SwiftUI

/// Top-level menu hub. Owns the persistent `GameStore` and routes between the
/// title, a session, the Cyberdeck upgrade screen and the high-score table
/// (ground-truth Part 1.5: always a clear way to begin, never an empty opening).
struct RootView: View {
    @State private var store = GameStore()
    @State private var screen: Screen = .menu
    @State private var activeCore: DataCore?
    @State private var guidedTour: GuidedStep = .none   // meta-loop guided shop tour
    @State private var showBoot = true            // animated boot splash on cold launch

    private enum Screen { case menu, breach, endlessSetup, endless, daily, protocolMode, campaign, core, cyberdeck, cosmetics, scores, tutorial, codex, settings }
    /// The guided onboarding tour through the shops (Phase C): buy → equip → done.
    private enum GuidedStep { case none, cyberdeck, cosmetics }

    /// Newly-earned prestige cosmetics awaiting their celebration toast (Cosmetics 2.0).
    @State private var prestigeToast: [String] = []
    @State private var prestigeToastTask: Task<Void, Never>?
    /// Palette being live-previewed in the shop (transient, never persisted). Owned
    /// here so the full-screen backdrop below re-renders when the preview changes.
    @State private var shopPreviewPaletteID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// These screens bring their own stage, so the menu's one stops.
    private var isPlaying: Bool {
        switch screen {
        case .breach, .tutorial, .endless, .daily, .protocolMode, .core: return true
        default: return false
        }
    }

    /// Any change makes the camera dive a little.
    private var placeInMenus: Int { showBoot ? -1 : screen.hashValue }

    private func tap() { AudioEngine.shared.play(.uiTap) }

    /// Sweep the prestige unlocks and celebrate anything new. Runs at launch
    /// (retroactive: a player who already has the stars is granted immediately) and
    /// on every return to the menu (a run may have just earned stars / streak days).
    /// Grants are permanent and idempotent, so calling this often is safe.
    private func syncPrestige() {
        let new = PrestigeUnlocks.sync(store: store)
        guard !new.isEmpty else { return }
        AudioEngine.shared.play(.record)         // the celebration sting
        Haptics().success()
        withAnimation(.easeOut(duration: 0.3)) { prestigeToast = new }
        prestigeToastTask?.cancel()
        prestigeToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.5)) { prestigeToast = [] }
        }
    }

    /// Today's deterministic daily challenge: a day key ("yyyy-MM-dd") shared by all
    /// players, a seed derived from it (the engine's SplitMix64 mixes it well), and the day
    /// before for the streak. All from one instant, so a run across midnight stays one day.
    private static func today() -> (key: String, yesterday: String, seed: UInt64) {
        let calendar = Calendar.current, now = Date()
        func parts(_ date: Date) -> (key: String, number: Int) {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            let y = c.year ?? 2000, m = c.month ?? 1, d = c.day ?? 1
            return (String(format: "%04d-%02d-%02d", y, m, d), y * 10000 + m * 100 + d)
        }
        let today = parts(now), before = parts(calendar.date(byAdding: .day, value: -1, to: now) ?? now)
        return (today.key, before.key, UInt64(today.number))
    }

    var body: some View {
        ZStack {
            // NeonTheme's statics aren't observable — these tracked reads make the
            // full-screen backdrop re-theme LIVE on an equip or a shop preview
            // (without them it only re-rendered on the next screen change).
            let _ = store.equippedPaletteID
            let _ = shopPreviewPaletteID
            NeonTheme.background.ignoresSafeArea()
            if !isPlaying {
                NeonBackdrop(coreHeight: 0.31, showsCore: screen == .menu && !showBoot, place: placeInMenus,
                             palette: NeonTheme.current.id, calm: reduceMotion)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                // Lists and small print need a calmer tunnel than the title does.
                if screen != .menu {
                    NeonTheme.background.opacity(0.6).ignoresSafeArea().transition(.opacity)
                }
            }

            switch screen {
            case .menu:
                titleScreen.playColumn().opacity(showBoot ? 0 : 1).transition(.opacity)
            case .breach:
                BreachView(deck: store.cyberdeck, teaching: store.breachBestScore == 0,
                           known: store.breachSeenKinds, onMeet: { store.meetBreachKind($0) },
                           onExit: { screen = .menu }) { run in
                    let isBest = run.score > store.breachBestScore
                    let earned = store.recordBreach(score: run.score, layer: run.layer)
                    return BreachOutcome(creditsEarned: earned, isBest: isBest, best: store.breachBestScore)
                }
                .transition(.opacity)
            case .endlessSetup:
                EndlessView(store: store, onPlay: { tap(); screen = .endless },
                            onBack: { screen = .menu }).playColumn().transition(.opacity)
            case .endless:
                GameView(deck: store.cyberdeck,
                         modifiers: store.enabledModifiers,
                         bestScore: store.highScores.first?.score ?? 0,
                         onExit: { screen = .menu },
                         recordSession: { score, _, _ in
                             let isHigh = store.isHighScore(score)
                             let earned = store.recordSession(score: score, on: Date(),
                                                              creditMultiplier: store.runCreditMultiplier)
                             return SessionOutcome(creditsEarned: earned, isHighScore: isHigh)
                         })
                    .transition(.opacity)
            case .daily:
                // Daily challenge — endless rules on today's shared seed; its own best.
                let today = Self.today()
                GameView(deck: store.cyberdeck, seed: today.seed, daily: true,
                         bestScore: store.dailyBest(forDay: today.key),
                         onExit: { screen = .menu },
                         recordSession: { score, _, snap in
                             let out = store.recordDaily(score: score, day: today.key,
                                                         yesterday: today.yesterday)
                             let share = GameStore.dailyShareText(
                                 day: today.key, score: score,
                                 bestStreak: snap.bestCleanStreak, fevers: snap.feversTriggered,
                                 dayStreak: out.dailyStreak ?? 0)
                             return SessionOutcome(creditsEarned: out.creditsEarned,
                                                   isHighScore: out.isHighScore,
                                                   dailyStreak: out.dailyStreak, shareText: share)
                         })
                    .transition(.opacity)
            case .protocolMode:
                // PROTOCOL — objective-driven challenge mode (replaces Flow). Pays Credits
                // but keeps its score off the Endless leaderboard (own character).
                GameView(deck: store.cyberdeck, protocolMode: true,
                         onExit: { screen = .menu },
                         recordSession: { score, _, _ in
                             let earned = store.recordProtocolRun(score: score)
                             return SessionOutcome(creditsEarned: earned, isHighScore: false)
                         })
                    .transition(.opacity)
            case .campaign:
                CampaignView(store: store,
                             onPlay: { core in activeCore = core; screen = .core },
                             onBack: { screen = .menu })
                    .playColumn()
                    .transition(.opacity)
            case .core:
                if let core = activeCore {
                    GameView(core: core, deck: store.cyberdeck,
                             briefing: store.isCleared(core) ? nil : core.briefing,
                             onExit: { screen = .campaign },
                             onNext: Campaign.core(id: core.id + 1).map { next in { activeCore = next } },
                             recordSession: { score, won, snap in
                                 let st = core.stars(ramRemaining: snap.ramRemaining,
                                                     mistakes: snap.mistakes, won: won)
                                 let prev = store.stars(for: core)
                                 let earned = store.recordCore(core, won: won, score: score,
                                                              stars: st, on: Date())
                                 return SessionOutcome(creditsEarned: earned, isHighScore: false,
                                                       stars: st, newBestStars: won && st > prev)
                             })
                        .id(core.id)          // fresh session when advancing cores
                        .transition(.opacity)
                }
            case .cyberdeck:
                CyberdeckView(store: store,
                              guided: guidedTour == .cyberdeck,
                              onGuidedDone: { guidedTour = .cosmetics; screen = .cosmetics },
                              onBack: { guidedTour = .none; screen = .menu }).playColumn().transition(.opacity)
            case .cosmetics:
                CosmeticsView(store: store,
                              previewPaletteID: $shopPreviewPaletteID,
                              guided: guidedTour == .cosmetics,
                              onGuidedDone: { guidedTour = .none; screen = .menu },
                              onBack: { guidedTour = .none; screen = .menu }).playColumn().transition(.opacity)
            case .scores:
                HighScoresView(breachBest: store.breachBestScore,
                               breachLayer: store.breachBestLayer,
                               scores: store.highScores,
                               dailyBest: store.dailyBest(forDay: Self.today().key),
                               campaignProgress: store.campaignProgress,
                               campaignTotal: Campaign.count,
                               onBack: { screen = .menu }).playColumn().transition(.opacity)
            case .tutorial:
                BreachView(training: store.cyberdeck,
                           onPlay: { tap(); screen = .breach },
                           onCyberdeck: { tap(); guidedTour = .cyberdeck; screen = .cyberdeck },
                           onCosmetics: { tap(); guidedTour = .cosmetics; screen = .cosmetics },
                           onExit: { screen = .menu })
                    .transition(.opacity)
            case .codex:
                CodexView(onBack: { screen = .menu }).playColumn().transition(.opacity)
            case .settings:
                SettingsView(store: store,
                             onTutorial: { tap(); screen = .tutorial },
                             onCodex: { tap(); screen = .codex },
                             onBack: { screen = .menu }).playColumn().transition(.opacity)
            }

            // Over the menu's core, the one spot with nothing to read or press.
            if !prestigeToast.isEmpty, screen == .menu, !showBoot {
                GeometryReader { geo in
                    PrestigeUnlockToast(names: prestigeToast)
                        .position(x: geo.size.width / 2, y: geo.size.height * 0.31)
                }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .zIndex(2)
            }

            if showBoot {
                BootSplash { withAnimation(.easeInOut(duration: 0.4)) { showBoot = false } }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: screen)
        .onAppear {
            NeonTheme.current = Palettes.byID(store.equippedPaletteID)   // apply cosmetics
            TrailSkins.equipped = TrailSkins.byID(store.equippedTrailID)
            GlyphSets.equipped = GlyphSets.byID(store.equippedGlyphID)
            Haptics.enabled = store.hapticsEnabled
            AudioEngine.shared.musicVolume = store.musicVolume
            AudioEngine.shared.sfxVolume = store.sfxVolume
            AudioEngine.shared.enabled = store.soundEnabled
            // Each launch starts somewhere else in the list, or a short visit always hears the same track.
            AudioEngine.shared.playlist = store.playlist(seed: .random(in: .min ... .max), turn: .random(in: 0..<4))
            AudioEngine.shared.score.sector = AudioEngine.shared.playlist.track()
            // Debug-only escape hatch (Q10): the iOS 27.0 *simulator* has a CoreAudio
            // AURemoteIO regression that aborts the process with an RPC timeout during
            // AVAudioEngine init/cleanup (see docs/QUESTIONS.md Q10) — reproduced even
            // with engine.start() deferred a runloop turn, so it's not a startup race
            // in this code, it's the simulator's audio daemon. No effect on normal
            // launches (device or simulator) since the env var is never set by
            // default; only lets a maintainer skip audio to unblock UI-only checks
            // (e.g. Liquid Glass) on an affected simulator without editing code.
            if ProcessInfo.processInfo.environment["GB_SKIP_AUDIO_INIT"] != "1" {
                AudioEngine.shared.start()
            }
            // First launch: grant the starter Credits up front and leave the player on the
            // menu. The first BREACH run shows the verb by itself; the full tutorial stays
            // in Settings. `starterCreditsGranted` is the reliable "new player" flag.
            if !store.starterCreditsGranted {
                _ = store.grantStarterCredits()
                store.markTutorialSeen()   // never auto-launch the practice tutorial
            }
            // Game Center (optional, report-only): auth once, then mirror any
            // already-earned meta progress (campaign clears, maxed deck tracks).
            GameCenterService.shared.menuVisible = (screen == .menu)
            GameCenterService.shared.authenticate {
                GameCenterService.shared.syncMeta(campaignProgress: store.campaignProgress,
                                                  deck: store.cyberdeck)
                // Retroactively push already-earned scores onto the boards (covers runs
                // played before GC was reachable / before the boards went live).
                GameCenterService.shared.submitBacklog(
                    endlessBest: store.highScores.first?.score ?? 0,
                    dailyBest: store.dailyBest(forDay: Self.today().key))
            }
            // Prestige cosmetics: grant anything already earned (retroactive sweep).
            syncPrestige()
        }
        .onChange(of: screen) { _, new in
            // Apple's floating Game Center widget lives on the menu hub only —
            // nothing may overlay the grid (or the shops) mid-flow.
            GameCenterService.shared.menuVisible = (new == .menu)
            if new == .menu {   // returning from a run/shop may have advanced meta
                GameCenterService.shared.syncMeta(campaignProgress: store.campaignProgress,
                                                  deck: store.cyberdeck)
                syncPrestige()  // a run may have just earned stars / streak days
            }
        }
    }

    private var titleScreen: some View {
        let today = Self.today()
        let streak = store.dailyStreak(today: today.key, yesterday: today.yesterday)
        return VStack(spacing: 10) {
            HStack(alignment: .top) {
                Wordmark(size: 32)
                Spacer(minLength: 8)
                CreditsLabel(credits: store.cyberdeck.credits).padding(.top, 8)
            }

            Spacer(minLength: 120)       // the core lives here

            NeonCTA(title: "Jack in",
                    detail: store.breachBestScore > 0 ? "Best \(store.breachBestScore.formatted())" : "Breach") {
                tap(); screen = .breach
            }
            .padding(.bottom, 4)

            HStack(spacing: 10) {
                MenuTile(label: "Campaign", detail: "\(store.campaignProgress)/\(Campaign.count)",
                         systemImage: "flag.fill", color: NeonTheme.cyan) { tap(); screen = .campaign }
                MenuTile(label: "Endless", detail: store.highScores.first.map { $0.score.formatted() } ?? "Tap mode",
                         systemImage: "infinity", color: NeonTheme.cyan) { tap(); screen = .endlessSetup }
            }
            HStack(spacing: 10) {
                MenuTile(label: "Daily hack", detail: streak > 0 ? "\(streak) day\(streak == 1 ? "" : "s")" : "Today",
                         systemImage: "calendar", color: NeonTheme.magenta) { tap(); screen = .daily }
                MenuTile(label: "Protocol", detail: "Orders",
                         systemImage: "scope", color: NeonTheme.magenta) { tap(); screen = .protocolMode }
            }
            HStack(spacing: 10) {
                MenuTile(label: "Cyberdeck", detail: "Upgrade", systemImage: "cpu.fill",
                         color: NeonTheme.gold) { tap(); screen = .cyberdeck }
                MenuTile(label: "Cosmetics", detail: "Restyle", systemImage: "paintpalette.fill",
                         color: NeonTheme.gold) { tap(); screen = .cosmetics }
            }
            HStack(spacing: 0) {
                utilityButton("Top runs", "trophy.fill") { tap(); screen = .scores }
                utilityButton("Codex", "book.closed.fill") { tap(); screen = .codex }
                utilityButton("Settings", "gearshape.fill") { tap(); screen = .settings }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func utilityButton(_ label: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: symbol)
                .font(.neonBody(13, .semibold))
                .foregroundStyle(NeonTheme.textPrimary.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(TerminalButtonStyle())
    }
}

private struct Wordmark: View {
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: -size * 0.12) {
            Text("GRID_").foregroundStyle(NeonTheme.textPrimary)
            Text("BREAKER").foregroundStyle(NeonTheme.cyan)
        }
        .font(.neonTitle(size))
        .shadow(color: NeonTheme.cyan.opacity(0.8), radius: size * 0.35)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("GRID_BREAKER")
        .accessibilityAddTraits(.isHeader)
    }
}

/// One way into a mode or shop: icon, name, and the one fact worth knowing about it.
private struct MenuTile: View {
    let label: String
    let detail: String
    let systemImage: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.neonBody(15, .bold)).foregroundStyle(NeonTheme.textPrimary)
                    Text(detail).font(.neonBody(12)).foregroundStyle(NeonTheme.textDim)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 10)
            .neonPanel(color)
            .contentShape(Rectangle())
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Cold launch: the camera falls down the tunnel while the wordmark locks together,
/// then the menu takes over the same picture. Tap to skip.
private struct BootSplash: View {
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var split: CGFloat = 26
    @State private var progress = 0.0
    @State private var done = false

    var body: some View {
        ZStack {
            NeonTheme.background.opacity(0.35).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                ZStack(alignment: .leading) {
                    Wordmark(size: 54).colorMultiply(NeonTheme.magenta).offset(x: split).opacity(split > 0.5 ? 0.7 : 0)
                    Wordmark(size: 54).offset(x: -split * 0.4)
                }
                ZStack {
                    SlantBar().fill(.white.opacity(0.1))
                    SlantBar(fraction: progress).fill(NeonTheme.cyan).shadow(color: NeonTheme.cyan, radius: 8)
                }
                .frame(width: 240, height: 8)
                .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .task {
            if reduceMotion {
                split = 0
                progress = 1
            } else {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { split = 0 }
                withAnimation(.easeInOut(duration: 1.1)) { progress = 1 }
            }
            AudioEngine.shared.play(.uiTap)
            try? await Task.sleep(for: .seconds(1.25))
            finish()
        }
    }

    private func finish() {
        guard !done else { return }
        done = true
        onDone()
    }
}

/// Celebration banner for newly-earned prestige cosmetics (Cosmetics 2.0) — quiet,
/// gold, over the core, auto-dismissing. A pure opacity fade (reduce-motion-safe);
/// never blocks input.
private struct PrestigeUnlockToast: View {
    let names: [String]

    var body: some View {
        VStack(spacing: 4) {
            Label("Prestige unlocked", systemImage: "star.fill")
                .font(.neonTitle(17))
                .foregroundStyle(NeonTheme.gold)
                .neonGlow(NeonTheme.gold, radius: 8)
            Text(names.joined(separator: " · "))
                .font(.neonBody(13, .semibold))
                .foregroundStyle(NeonTheme.textPrimary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .neonPanel(NeonTheme.gold, lit: true)
        .padding(.horizontal, 24)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    RootView().preferredColorScheme(.dark)
}

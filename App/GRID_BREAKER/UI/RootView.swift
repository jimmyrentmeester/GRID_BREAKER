import SwiftUI

/// Top-level menu hub. Owns the persistent `GameStore` and routes between the
/// title, a session, the Cyberdeck upgrade screen and the high-score table
/// (ground-truth Part 1.5: always a clear way to begin, never an empty opening).
struct RootView: View {
    @State private var store = GameStore()
    @State private var screen: Screen = .menu
    @State private var guidedTour: GuidedStep = .none   // meta-loop guided shop tour
    /// The day the daily page was opened on.
    @State private var day = DailyHack()
    /// Game Center may put a sheet over the screen, so it waits until the opening is over.
    @State private var gameCenterStarted = false
    /// The PROTOCOL run on its page, so the job shown there is the one that opens it.
    @State private var protocolSeed: UInt64 = 1
    @State private var showBoot = true            // animated boot splash on cold launch
    /// Where the menu leaves room for its core, as a fraction of the height.
    @State private var coreHeight: CGFloat = 0.4

    private enum Screen { case menu, whatsNew, breach, modifiers, classicIntro, endless, dailySetup, daily, protocolSetup, protocolRun, campaign, cyberdeck, cosmetics, scores, rapSheet, tutorial, codex, settings }
    /// The guided onboarding tour through the shops (Phase C): buy → equip → done.
    private enum GuidedStep { case none, cyberdeck, cosmetics }

    /// Newly-earned prestige cosmetics awaiting their celebration toast (Cosmetics 2.0).
    @State private var prestigeToast: [LoadoutItem] = []
    @State private var prestigeToastTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// These screens bring their own stage, so the menu's one stops.
    private var isPlaying: Bool {
        switch screen {
        case .breach, .tutorial, .endless, .daily, .protocolRun, .campaign, .cosmetics: return true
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

    /// Once, as soon as the boot screen is gone: where does this player start?
    private func greet() {
        switch store.arrival {
        case .newcomer:  screen = .breach       // it begins with the opening
        case .returning: screen = .whatsNew
        case .regular:   break
        }
        store.markGreeted()
        _ = store.grantStarterCredits()     // also reaches old players who never got them
    }

    /// Game Center (optional, report-only): auth once, then mirror the
    /// rap sheet and the best scores.
    private func startGameCenter() {
        guard !gameCenterStarted else { return }
        gameCenterStarted = true
        GameCenterService.shared.authenticate {
            RapDesk.shared.review()
            Task {
                // Earned with an older version: take it over, once.
                if !store.rapSheet.imported, let old = await GameCenterService.shared.completed() { RapDesk.shared.adopt(old) }
            }
            // Retroactively push already-earned scores onto the boards (covers runs
            // played before GC was reachable / before the boards went live).
            GameCenterService.shared.submitBacklog(
                breachBest: store.breachBestScore,
                endlessBest: store.highScores.first?.score ?? 0,
                dailyBest: store.dailyBest(forDay: DailyHack().key))
        }
    }

    /// Follow the guide, from the menu or from a recap.
    private func open(_ step: GuideStep) {
        tap()
        store.teach(step.id)
        switch step {
        case .upgrade:
            guidedTour = .cyberdeck
            screen = .cyberdeck
        case .campaign:  screen = .campaign
        case .daily:
            day = DailyHack()
            screen = .dailySetup
        case .look:      screen = .cosmetics
        case .modifiers: screen = .modifiers
        }
    }

    var body: some View {
        ZStack {
            // NeonTheme's statics aren't observable — these tracked reads make the
            // full-screen backdrop re-theme LIVE on an equip
            // (without them it only re-rendered on the next screen change).
            let _ = store.equippedPaletteID
            NeonTheme.background.ignoresSafeArea()
            if !isPlaying {
                NeonBackdrop(coreHeight: coreHeight, showsCore: screen == .menu && !showBoot, place: placeInMenus,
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
                BreachView(deck: store.cyberdeck, modifiers: store.enabledModifiers, opening: store.needsOpening,
                           teaching: store.breachBestScore == 0, coaching: store.breachBestLayer < 5,
                           known: store.breachSeenKinds, onMeet: { store.meetBreachKind($0) },
                           taught: store.campaign.taught, onTeach: { store.teach($0) },
                           onGuide: open, onExit: { screen = .menu },
                           onEquip: { $0.equip(in: store) }) { run in
                    let isBest = run.score > store.breachBestScore
                    let pays = store.runCreditMultiplier
                    let earned = store.recordBreach(score: run.score, layer: run.layer, creditMultiplier: pays)
                    GameCenterService.shared.submit(score: run.score, to: .breach)
                    let charges = RapDesk.shared.close()
                    let unlocked = PrestigeUnlocks.sync(store: store), best = store.breachBestLayer
                    if !unlocked.isEmpty { AudioEngine.shared.play(.record) }
                    return BreachOutcome(creditsEarned: earned, isBest: isBest, best: store.breachBestScore, unlocked: unlocked,
                                         next: PrestigeUnlocks.next(after: best).map { NextLook(item: $0.item, layer: $0.layer, best: best) },
                                         charges: charges, multiplier: pays, guide: store.guideStep)
                }
                .transition(.opacity)
            case .modifiers:
                ModifiersView(store: store, onPlay: { tap(); screen = .breach },
                              onBack: { screen = .menu }).playColumn().transition(.opacity)
            case .whatsNew:
                WhatsNewView(credits: store.cyberdeck.credits,
                             onShow: { tap(); screen = .breach },
                             onMenu: { tap(); screen = .menu }).playColumn().transition(.opacity)
            case .classicIntro:
                ClassicIntro(onPlay: { tap(); store.teach(ClassicIntro.id); screen = .endless },
                             onBack: { screen = .menu }).playColumn().transition(.opacity)
            case .endless:
                GameView(deck: store.cyberdeck,
                         bestScore: store.highScores.first?.score ?? 0,
                         onExit: { screen = .menu },
                         recordSession: { score, _, run in
                             let isHigh = store.isHighScore(score)
                             let earned = store.recordSession(score: score, on: Date())
                             let desk = RapDesk.shared
                             desk.note(.fevers, run.feversTriggered)
                             if run.feversTriggered >= Tally.classicRush { desk.note(.feverRush) }
                             desk.note(.classicStreak, run.bestCleanStreak)
                             desk.note(.classicScore, score)
                             return SessionOutcome(creditsEarned: earned, isHighScore: isHigh, charges: desk.close())
                         })
                    .transition(.opacity)
            case .dailySetup:
                DailyView(day: day, best: store.dailyBest(forDay: day.key),
                          streak: store.dailyStreak(today: day.key, yesterday: day.yesterday),
                          onPlay: { tap(); screen = .daily },
                          onBack: { screen = .menu }).playColumn().transition(.opacity)
            case .daily:
                let day = day       // a run past midnight still counts for the day it started
                BreachView(deck: store.cyberdeck, daily: day,
                           teaching: store.breachBestScore == 0 && store.dailyBest(forDay: day.key) == 0,
                           known: store.breachSeenKinds, onMeet: { store.meetBreachKind($0) },
                           taught: store.campaign.taught, onTeach: { store.teach($0) },
                           onExit: { screen = .menu },
                           onEquip: { $0.equip(in: store) }) { run in
                    let result = store.recordDaily(score: run.score, on: day)
                    GameCenterService.shared.submit(score: run.score, to: .daily)
                    let charges = RapDesk.shared.close()
                    let unlocked = PrestigeUnlocks.sync(store: store)
                    if !unlocked.isEmpty { AudioEngine.shared.play(.record) }
                    return BreachOutcome(
                        creditsEarned: result.credits, isBest: result.isBest,
                        best: store.dailyBest(forDay: day.key), unlocked: unlocked, days: result.streak,
                        share: day.shareText(score: run.score, layer: run.layer, longest: run.stats.bestChain,
                                             streak: result.streak, link: GameStore.shareURL),
                        charges: charges)
                }
                .transition(.opacity)
            case .protocolSetup:
                ProtocolView(cleared: store.clearedJobs, seed: protocolSeed, best: store.protocolBestScore, layer: store.protocolBestLayer,
                             onPlay: { tap(); screen = .protocolRun },
                             onBack: { screen = .menu }).playColumn().transition(.opacity)
            case .protocolRun:
                BreachView(protocolRun: store.clearedJobs, deck: store.cyberdeck, seed: protocolSeed,
                           known: store.breachSeenKinds, onMeet: { store.meetBreachKind($0) },
                           taught: store.campaign.taught, onTeach: { store.teach($0) },
                           onExit: { screen = .menu },
                           onEquip: { $0.equip(in: store) }) { run in
                    let isBest = run.score > store.protocolBestScore
                    let earned = store.recordProtocol(score: run.score, layer: run.layer)
                    let charges = RapDesk.shared.close()
                    let unlocked = PrestigeUnlocks.sync(store: store)
                    if !unlocked.isEmpty { AudioEngine.shared.play(.record) }
                    return BreachOutcome(creditsEarned: earned, isBest: isBest, best: store.protocolBestScore, unlocked: unlocked,
                                         charges: charges)
                }
                .transition(.opacity)
            case .campaign:
                CampaignView(store: store, onBack: { screen = .menu }).transition(.opacity)
            case .cyberdeck:
                CyberdeckView(store: store,
                              guided: guidedTour == .cyberdeck,
                              onGuidedDone: { guidedTour = .cosmetics; store.teach(GuideStep.look.id); screen = .cosmetics },
                              onBack: { guidedTour = .none; screen = .menu }).playColumn().transition(.opacity)
            case .cosmetics:
                LoadoutView(store: store,
                            guided: guidedTour == .cosmetics,
                            onGuidedDone: { guidedTour = .none; screen = .menu },
                            onBack: { guidedTour = .none; screen = .menu }).transition(.opacity)
            case .scores:
                HighScoresView(breachBest: store.breachBestScore,
                               breachLayer: store.breachBestLayer,
                               scores: store.highScores,
                               dailyBest: store.dailyBest(forDay: DailyHack().key),
                               protocolBest: store.protocolBestScore,
                               protocolLayer: store.protocolBestLayer,
                               campaignProgress: store.campaignProgress,
                               campaignTotal: TakedownJob.all.count,
                               onBack: { screen = .menu }).playColumn().transition(.opacity)
            case .rapSheet:
                RapSheetView(store: store, onBack: { screen = .menu }).playColumn().transition(.opacity)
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
                    PrestigeUnlockToast(items: prestigeToast)
                        .position(x: geo.size.width / 2, y: geo.size.height * coreHeight)
                }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .zIndex(2)
            }

            // An update can file a whole list at once; the page about that update goes first.
            if !showBoot && screen != .whatsNew { RapBanner().zIndex(3) }

            if showBoot {
                BootSplash { withAnimation(.easeInOut(duration: 0.4)) { showBoot = false; greet() } }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: screen)
        .onAppear {
            LoadoutItem.applyEquipped(from: store)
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
            // The rap sheet first: a threat level can bring a look too.
            RapDesk.shared.open(store)
            GameCenterService.shared.menuVisible = (screen == .menu)
            if store.arrival == .regular { startGameCenter() }
            // Prestige cosmetics: grant anything already earned (retroactive sweep).
            syncPrestige()
        }
        .onChange(of: scenePhase) { _, phase in
            // Left open overnight: show the new day.
            if phase == .active, screen == .dailySetup { day = DailyHack() }
        }
        .onChange(of: screen) { _, new in
            // Apple's floating Game Center widget lives on the menu hub only —
            // nothing may overlay the grid (or the shops) mid-flow.
            GameCenterService.shared.menuVisible = (new == .menu)
            if new == .menu {   // returning from a run/shop may have advanced meta
                startGameCenter()
                RapDesk.shared.review()
                syncPrestige()  // a run may have just earned stars / streak days
            }
        }
    }

    private var titleScreen: some View {
        let today = DailyHack()
        let next = store.guideStep
        let streak = store.dailyStreak(today: today.key, yesterday: today.yesterday)
        return VStack(spacing: 10) {
            // All on the left: Game Center floats its own icon in the top right corner.
            VStack(alignment: .leading, spacing: 6) {
                Wordmark(size: 32)
                CreditsLabel(credits: store.cyberdeck.credits)
                RapSheetChip(sheet: store.rapSheet) { tap(); screen = .rapSheet }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 120)       // the core lives here
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY } action: { middle in
                    coreHeight = middle / UIScreen.main.bounds.height
                }

            NeonCTA(title: "Jack in",
                    detail: store.breachBestScore > 0 ? "Best \(store.breachBestScore.formatted())" : "Breach") {
                tap(); screen = .breach
            }
            .padding(.bottom, 4)

            HStack(spacing: 10) {
                MenuTile(label: "Campaign", detail: "\(store.campaignProgress)/\(TakedownJob.all.count)",
                         systemImage: "flag.fill", color: NeonTheme.cyan,
                         next: next == .campaign ? next : nil) { open(.campaign) }
                MenuTile(label: "Modifiers",
                         detail: store.enabledModifiers.isEmpty ? "Off" : "\(store.enabledModifiers.count) on",
                         systemImage: "slider.horizontal.3", color: NeonTheme.cyan,
                         next: next == .modifiers ? next : nil) { open(.modifiers) }
            }
            HStack(spacing: 10) {
                MenuTile(label: "Daily hack", detail: streak > 0 ? "\(streak) day\(streak == 1 ? "" : "s")" : "Today",
                         systemImage: "calendar", color: NeonTheme.magenta,
                         next: next == .daily ? next : nil) { open(.daily) }
                MenuTile(label: "Protocol", detail: store.protocolBestScore > 0 ? store.protocolBestScore.formatted() : "Job run",
                         systemImage: "scope", color: NeonTheme.magenta) { tap(); protocolSeed = .random(in: .min ... .max); screen = .protocolSetup }
            }
            HStack(spacing: 10) {
                MenuTile(label: "Cyberdeck", detail: "Upgrade", systemImage: "cpu.fill",
                         color: NeonTheme.gold, next: next == .upgrade ? next : nil) {
                    if next == .upgrade { open(.upgrade) } else { tap(); screen = .cyberdeck }
                }
                MenuTile(label: "Loadout", detail: "Your look", systemImage: "paintpalette.fill",
                         color: NeonTheme.gold, next: next == .look ? next : nil) { open(.look) }
            }
            HStack(spacing: 0) {
                utilityButton("Classic", "infinity") {
                    tap()
                    screen = store.highScores.isEmpty && !store.campaign.taught.contains(ClassicIntro.id) ? .classicIntro : .endless
                }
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

/// The way to the achievements, with who you are by now.
private struct RapSheetChip: View {
    let sheet: RapSheet
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "person.text.rectangle.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(NeonTheme.gold)
                Text("Rap sheet").foregroundStyle(NeonTheme.textPrimary)
                Text("\(sheet.count)/\(Charge.all.count)").foregroundStyle(NeonTheme.textDim)
                if !sheet.unread.isEmpty {
                    Text("\(sheet.unread.count) new").foregroundStyle(NeonTheme.gold)
                }
            }
            .font(.neonBody(13, .bold))
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .neonPanel(NeonTheme.gold, lit: !sheet.unread.isEmpty, cut: 9)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(TerminalButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rap sheet, achievements. \(sheet.count) of \(Charge.all.count), \(sheet.unread.count) new")
        .accessibilityAddTraits(.isButton)
    }
}

/// One way into a mode or shop: icon, name, and the one fact worth knowing about it.
private struct MenuTile: View {
    let label: String
    let detail: String
    let systemImage: String
    let color: Color
    /// Set when this is the thing to try next.
    var next: GuideStep?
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
                    Text(next?.invite ?? detail).font(.neonBody(12, next == nil ? .medium : .bold))
                        .foregroundStyle(next == nil ? NeonTheme.textDim : color)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 10)
            .neonPanel(color, lit: next != nil)
            // Rides on the top edge, above the text: beside it there is no room on an iPhone SE.
            .overlay(alignment: .topTrailing) { if next != nil { NextTag(tint: color).offset(x: -10, y: -9) } }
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
    let items: [LoadoutItem]

    /// An update can bring a whole row at once.
    private var names: String {
        items.prefix(3).map(\.fullName).joined(separator: " · ") + (items.count > 3 ? " and \(items.count - 3) more" : "")
    }

    var body: some View {
        VStack(spacing: 4) {
            Label("Unlocked in Loadout", systemImage: "star.fill")
                .font(.neonTitle(17))
                .foregroundStyle(NeonTheme.gold)
                .neonGlow(NeonTheme.gold, radius: 8)
            Text(names)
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

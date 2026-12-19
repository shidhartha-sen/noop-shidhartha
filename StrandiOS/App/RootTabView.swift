#if os(iOS)
import SwiftUI
import StrandDesign

/// iOS navigation shell. macOS uses a `NavigationSplitView` sidebar (`RootView`); on iPhone the
/// natural analogue is a `TabView` with the most-used screens as tabs and everything else under a
/// "More" list. Every screen is the same `StrandDesign`-built view the macOS app uses.
struct RootTabView: View {
    /// #1841: shared with Android by NAME and meaning, not by storage — the two platforms keep their own
    /// stores, exactly as the Clock format setting does.
    ///
    /// Default TRUE, as on Android. On iOS 26 this is what tucks the Coach accessory inline beside the
    /// minimised bar while the wearer scrolls (the Bevel layout: stacked above the tabs at rest, inline
    /// once scrolled). Apple's forums have reported `.tabBarMinimizeBehavior(.onScrollDown)` not
    /// triggering in tabs built on `NavigationStack(path:)`, which every primary tab here is; if that
    /// holds on device, the bar simply stays full size with the accessory above it.
    /// The Coach master switch, under the same `noop.` key Android writes. Default ON, so every install
    /// that shipped with the tab is unchanged.
    ///
    /// Not tab chrome: with this off the AI is off. The tab goes, the Today launcher card goes, and the
    /// daily brief is cancelled, because the brief calls a provider from the BACKGROUND with no UI
    /// attached and would otherwise keep posting AI notifications for a feature the wearer switched off.
    @AppStorage("noop.coachEnabled") private var coachEnabled = true
    @AppStorage("noop.bottomBarAutoHide") private var bottomBarAutoHide = true

    /// The live gym session, owned at the app root — see `LiftSessionController`.
    @EnvironmentObject private var liftSession: LiftSessionController
    /// External entry points must wait until the mandatory first-run gates have completed. The root owns
    /// that state; keeping it explicit here prevents this shell's window-level sheet from covering a gate.
    let homeScreenQuickActionsEnabled: Bool

    @EnvironmentObject private var repo: Repository
    /// Cross-screen navigation requests (e.g. Live → "Manage devices"). Devices isn't a tab — it lives
    /// behind the More list — so a request presents it as a sheet, matching the quick-action screens.
    @EnvironmentObject private var router: NavRouter
    /// The scene-local receiver for actions chosen from NOOP's Home Screen icon menu.
    @EnvironmentObject private var homeScreenQuickActions: HomeScreenQuickActionSceneDelegate

    /// Which quick-action screen the centre FAB is presenting (nil = sheet closed).
    @State private var quickAction: QuickAction?
    /// iOS 26: the quick-action panel above the tab bar, opened by the bar's round "+" (which turns into
    /// an X while it is open).
    @State private var quickPanelOpen = false
    /// Presents the Devices manager (pair / switch bands) when a screen asks the shell to open it.
    @State private var showDevices = false
    /// A routed v5 pillar screen (Insights hub / Lab Book / fused record / Rhythm) presented as a sheet
    /// when a hub row deep-links to it via NavRouter. nil = closed.
    @State private var routedPillar: NavRouter.Destination?
    /// The tab the wearer was on before opening Coach, which Coach's X returns them to.
    @State private var tabBeforeCoach = 0
    /// Coach presented over everything, zooming out of the bar's Coach accessory (iOS 26).
    @State private var showCoach = false
    /// Where that zoom starts: the Coach accessory in the tab bar.
    @Namespace private var coachZoom
    /// Selected tab — bound so tab switches can crossfade (README §Motion: ~240ms opacity swap
    /// between tab roots, calm easing). Defaults to Today.
    @State private var selectedTab: Int = 0
    /// One `NavigationPath` per tab, indexed by tab tag. Re-tapping the already-active tab pops
    /// that tab's stack to its root (#135) by clearing its path — an animated pop that leaves the
    /// root view alive, so an at-root re-tap keeps scroll position and never re-runs `.task`
    /// (#198; the #197 resetID/`.id()` rebuild reset both). Requires the tab roots' first-hop
    /// links to push `TabRoute`/`MoreDestination` VALUES — closure-destination links bypass the path.
    @State private var tabPaths: [NavigationPath] = Array(repeating: NavigationPath(), count: 7)
    /// One scroll-to-top token per tab. Bumped when the user re-taps the active tab while it's ALREADY
    /// at its root — the other half of the iOS convention #197/#198 left unserved (an at-root re-tap was
    /// a no-op). Threaded into each tab's root via `\.scrollToTopSignal`; ScreenScaffold / LiquidTodayView
    /// scroll to their top anchor when their tab's token changes.
    @State private var scrollTop: [Int] = Array(repeating: 0, count: 7)
    /// Which More-tab groups are expanded (S2). Insights + Body stay open at rest; Data + App collapse to
    /// just their header until tapped. Persisted (#860 item 2): the user's open/closed choice must SURVIVE
    /// leaving and re-entering the More tab (and relaunch), not reset to the seed every visit. Backed by an
    /// `@AppStorage` CSV string (keyed identically to the Android `MoreSectionPrefs`), bridged to a
    /// `Set<String>` through `MoreSectionPrefs` so the section logic below is unchanged.
    @AppStorage(MoreSectionPrefs.storageKey) private var expandedMoreSectionsCSV = MoreSectionPrefs.defaultCSV
    private var expandedMoreSections: Set<String> { MoreSectionPrefs.decode(expandedMoreSectionsCSV) }

    /// V8 liquid redesign is the default Today; the Settings toggle lets a user fall back to the classic
    /// Today if they prefer it (keyed identically to the SettingsView toggle). Default ON.
    @AppStorage("noop.liquidTodayEnabled") private var liquidTodayEnabled = true

    /// The Today tab root, honouring the liquid/classic preference.
    @ViewBuilder private var todayTabRoot: some View {
        if liquidTodayEnabled { LiquidTodayView() } else { TodayView() }
    }

    private func reselectTab(_ tag: Int) {
        Task { await repo.refresh() }
        if !tabPaths[tag].isEmpty {
            tabPaths[tag] = NavigationPath()
        } else {
            scrollTop[tag] += 1
        }
    }

    var body: some View {
        // The platform tab bar, fully native: iOS 26 draws it in Liquid Glass. On iOS 26 Coach is not a
        // tab: it is the bar's bottom ACCESSORY ("Ask Coach anything"), a view the app owns inside
        // Apple's own tab bar (above the tabs, or inline beside them when the bar is minimised). Being
        // the app's own view, it can be the zoom transition's source, so Coach grows out of it and
        // shrinks back into it. This is the same structure Bevel uses for its chat. Before iOS 26 there
        // is no accessory, and Coach is an ordinary tab whose page is Coach itself.
        tabShell
            .tint(StrandPalette.accent)
            .coachShellModifiers(self)
    }

    /// Tab switches through one binding: re-tapping the current tab pops or scrolls it to the top, and
    /// opening Coach's tab (before iOS 26) remembers where the wearer came from.
    private var tabSelection: Binding<Int> {
        Binding(
            get: { selectedTab },
            set: { tag in
                // The round "+" beside the bar is a button, not a page: it toggles the quick-action panel
                // and never becomes the selected tab.
                if tag == Self.quickActionsTag {
                    // The "+" never changes `selectedTab`, so the tab-change tick below never reaches it.
                    StrandHaptic.selection.play()
                    withAnimation(Self.panelSpring) { quickPanelOpen.toggle() }
                    return
                }
                if quickPanelOpen { withAnimation(Self.panelSpring) { quickPanelOpen = false } }
                if tag == selectedTab {
                    if tag != 3 { reselectTab(tag) }
                } else {
                    if tag == 3 { tabBeforeCoach = selectedTab }
                    selectedTab = tag
                }
            }
        )
    }

    /// Show Trends where it lives on iPhone: the More tab, with Trends pushed onto that tab's stack as
    /// if its row had been tapped. Replaces whatever More was showing, so the wearer lands on Trends
    /// itself and More's Back returns to the list.
    private func openTrendsInMore() {
        var path = NavigationPath()
        path.append(MoreDestination.trends)
        tabPaths[4] = path
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) { selectedTab = 4 }
    }

    /// Open Coach: zoomed out of the bar's accessory on iOS 26, its tab page before that.
    private func openCoach() {
        if #available(iOS 26.0, *) {
            showCoach = true
        } else if selectedTab != 3 {
            tabBeforeCoach = selectedTab
            selectedTab = 3
        }
    }

    /// Coach as a tab page (before iOS 26): full screen, the bar hidden, the X back to the previous tab.
    private var coachTabRoot: some View {
        // In a stack (its bar hidden) so the tab bar's visibility applies, as on the other tabs.
        NavigationStack {
            CoachView(onClose: { selectedTab = tabBeforeCoach })
                .toolbar(.hidden, for: .navigationBar)
                .toolbar(.hidden, for: .tabBar)
        }
    }

    @ViewBuilder private var tabShell: some View {
        if #available(iOS 26.0, *) {
            TabView(selection: tabSelection) {
                Tab("Today", systemImage: "square.grid.2x2", value: 0) {
                    tabRoot(todayTabRoot, path: $tabPaths[0], scrollSignal: scrollTop[0])
                }
                // Trends is not a tab: it is the first row of More (tag 1 is retired, like tag 2). With
                // Trends here the bar held five tabs plus the round "+", one more than an iPhone bar fits,
                // so iOS moved the overflow behind its OWN system More controller, which stacked a second
                // back button over this app's More page. The routes that opened tag 1 now push Trends onto
                // the More tab's stack instead (`openTrendsInMore`).
                // Journal is a tab on iOS 26, where Coach lives in the accessory rather than the bar. Tag 5
                // (not 3) keeps Coach's tag and the per-tab paths stable across versions. Tag 2 was the Sleep
                // tab; Sleep now opens from Today's Rest gauge and sleep card, and the tag is left unused so
                // the other tabs keep their indices.
                Tab("Journal", systemImage: "book.closed", value: 5) {
                    tabRoot(JournalView(), path: $tabPaths[5], scrollSignal: scrollTop[5])
                }
                // Fitness takes tag 6, the next unused one, so every other tab keeps its tag and path.
                Tab("Fitness", systemImage: "figure.run", value: 6) {
                    tabRoot(FitnessView(openCoach: openCoach), path: $tabPaths[6], scrollSignal: scrollTop[6])
                }
                Tab("More", systemImage: "ellipsis", value: 4) {
                    moreTabRoot(path: $tabPaths[4], scrollSignal: scrollTop[4])
                }
                // Quick actions as the bar's separate round Liquid Glass button (the search-role slot iOS
                // draws apart from the tabs). Selecting it is intercepted in `tabSelection`, so this page
                // is never shown; the icon swaps to an X while the panel is open.
                Tab(quickPanelOpen ? LocalizedStringKey("Close") : LocalizedStringKey("Add"), systemImage: quickPanelOpen ? "xmark" : "plus",
                    value: Self.quickActionsTag, role: .search) {
                    Color.clear
                }
            }
            .coachAccessory(enabled: coachEnabled, namespace: coachZoom) { openCoach() }
            .overlay { quickActionPanelLayer }
        } else if #available(iOS 18.0, *) {
            TabView(selection: tabSelection) {
                Tab("Today", systemImage: "square.grid.2x2", value: 0) {
                    tabRoot(todayTabRoot, path: $tabPaths[0], scrollSignal: scrollTop[0])
                }
                // Trends lives under More here too, so every iOS version shows the same bar.
                Tab("Fitness", systemImage: "figure.run", value: 6) {
                    tabRoot(FitnessView(openCoach: openCoach), path: $tabPaths[6], scrollSignal: scrollTop[6])
                }
                if coachEnabled {
                    Tab("Coach", systemImage: "sparkles", value: 3) {
                        coachTabRoot
                    }
                }
                Tab("More", systemImage: "ellipsis", value: 4) {
                    moreTabRoot(path: $tabPaths[4], scrollSignal: scrollTop[4])
                }
            }
        } else {
            // iOS 17: the classic bar, Coach in line with the others, Trends under More as on the newer
            // bars. The tags stay literal so `tabPaths` / `scrollTop` keep their indices whether or not
            // Coach is shown.
            TabView(selection: tabSelection) {
                tabRoot(todayTabRoot, path: $tabPaths[0], scrollSignal: scrollTop[0])
                    .tabItem { Label("Today", systemImage: "square.grid.2x2") }.tag(0)
                tabRoot(FitnessView(openCoach: openCoach), path: $tabPaths[6], scrollSignal: scrollTop[6])
                    .tabItem { Label("Fitness", systemImage: "figure.run") }.tag(6)
                if coachEnabled {
                    coachTabRoot
                        .tabItem { Label("Coach", systemImage: "sparkles") }.tag(3)
                }
                moreTabRoot(path: $tabPaths[4], scrollSignal: scrollTop[4])
                    .tabItem { Label("More", systemImage: "ellipsis") }.tag(4)
            }
        }
    }

    /// Everything the shell hangs off the bar (sheets, routing, the Coach cover). Split from `body` so
    /// the bar itself can differ by iOS version.
    fileprivate func shellModifiers<Content: View>(_ content: Content) -> some View {
        content
        // A selection tick on every tab change (2026-11-28 haptics pass).
        .liquidSelectionHaptic(trigger: selectedTab)
        // Switching Coach off while STANDING on it leaves `selectedTab` pointing at a tag no tab claims
        // any more, which renders as an empty tab rather than as an error. Send that wearer to Today, and
        // only in that case, so a flip made from anywhere else does not move them.
        .onChangeCompat(of: coachEnabled) { enabled in
            if !enabled && selectedTab == 3 { selectedTab = 0 }
            if !enabled { showCoach = false }
        }
        // #1841: the same "Hide bar when scrolling" preference Android drives its own bar with. Here the
        // system owns the behaviour — iOS 26's tab bar MINIMISES to a pill on scroll down rather than
        // sliding away entirely, so this is the platform's read of the same intent, not a copy of ours.
        .noopTabBarAutoHide(bottomBarAutoHide)
            // Tab crossfade — README §Motion: ~240ms opacity swap between tab roots, global calm
            // easing cubic-bezier(0.22,1,0.36,1).
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24), value: selectedTab)
            // No swipe-between-tabs: tabs change only from the tab bar, so a horizontal swipe always belongs
            // to the screen under the finger (Today's day paging, the Coach chat list). The anywhere-swipe
            // (2026-07-02, #519) competed with both and was removed.
        .task {
            await repo.refresh()
            // Backup & Sync: on-launch catch-up (see RootView). Detached + utility priority so a
            // 100MB+ whole-DB ZIP never blocks startup; gated on the auto toggle (default OFF). (Must-fix #4.)
            let backupRepo = repo
            Task.detached(priority: .utility) {
                await FolderBackup.catchUpIfDue(checkpoint: { await backupRepo.checkpointForBackup() })
            }
        }
        // Quick-action sheet presents with the calm easing (~0.42s) per the README sheet spec —
        // the easing is applied where `quickAction` is set (see `presentQuickAction`), keeping the
        // animation scoped to the sheet rather than the whole shell.
        .sheet(item: $quickAction) { action in
            quickActionDestination(action)
        }
        // Live's "Manage devices" affordance (and any future cross-screen link to Devices) routes here:
        // present the Devices manager in its own nav stack, the same way the quick-action screens do.
        .sheet(isPresented: $showDevices) {
            devicesScreen
        }
        // v5 pillar deep-links (Insights hub / Lab Book / fused record / Rhythm) present as a sheet in
        // their own nav stack — the same idiom the quick-action + Devices screens use on iPhone.
        .sheet(item: $routedPillar) { dest in
            pillarScreen(dest)
        }
        // Coach zooming out of the bar's Coach accessory (iOS 26), closed by its X only: the zoom's
        // drag-to-dismiss could leave Coach shrunk part-way over the tab behind it.
        .fullScreenCover(isPresented: $showCoach) {
            CoachView(onClose: { showCoach = false })
                .coachZoomTransition(in: coachZoom)
                .interactiveDismissDisabled()
        }
        // Honour a router request: Devices keeps its dedicated sheet; the v5 pillars route through the
        // shared pillar sheet. Cleared so the same tap can fire again later.
        .onChange(of: router.requestedDestination) { _, dest in
            switch dest {
            case .devices:
                showDevices = true
                router.requestedDestination = nil
            case .insightsHub, .labBook, .fusedRecord, .rhythm, .alarms:
                routedPillar = dest
                router.requestedDestination = nil
            case .coach:
                // Coach opens the way its island opens it (`openCoach`).
                //
                // Guarded on the master switch, because this route is reachable with Coach OFF. A brief
                // notification already sitting in Notification Centre still calls `openCoach()` when it is
                // tapped (StrandApp wires `onCoachBriefTapped` to it), and with no tab claiming tag 3 the
                // wearer would land on a BLANK tab. Dropping the request leaves them where they were, which
                // is the honest answer for a feature that is switched off.
                guard coachEnabled else {
                    router.requestedDestination = nil
                    break
                }
                openCoach()
                router.requestedDestination = nil
            case .trends:
                // Trends is the first row of More on iPhone (not a tab, not a pillar sheet): open it there.
                openTrendsInMore()
                router.requestedDestination = nil
            case .activeWorkout:
                // The Today active-workout indicator opens Live through the quick-action Live sheet; once
                // it's up, LiveView consumes the one-shot `presentActiveWorkout` flag and presents the
                // in-exercise screen. Calm sheet easing, matching the other quick-action presents.
                withAnimation(Self.sheetEase) { quickAction = .live }
                router.requestedDestination = nil
            case .liveSession:
                // Live Sessions is presented from Today's own Start entry (a cover, not a routed sheet),
                // so a deep-link lands on the Today tab where that entry lives.
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) { selectedTab = 0 }
                router.requestedDestination = nil
            case .journal:
                // The #627 Today journal widget opens the journal: its tab on iOS 26, otherwise the
                // quick-action Journal sheet, matching the FAB's "Log journal" action.
                if #available(iOS 26.0, *) {
                    tabPaths[5] = NavigationPath()
                    withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) { selectedTab = 5 }
                } else {
                    withAnimation(Self.sheetEase) { quickAction = .journal }
                }
                router.requestedDestination = nil
            case nil:
                break
            }
        }
        // A screen's top-bar "+" routes here: open the quick-action sheet, then clear the flag.
        .onChange(of: router.quickActionsRequested) { _, req in
            if req {
                if #available(iOS 26.0, *) {
                    withAnimation(Self.panelSpring) { quickPanelOpen = true }
                } else {
                    withAnimation(Self.sheetEase) { quickAction = .menu }
                }
                router.quickActionsRequested = false
            }
        }
        // A cold-launch selection is already pending when this shell appears; a warm selection arrives
        // through the change callback. Both route through the same screens as the centre FAB.
        .onAppear {
            presentPendingHomeScreenQuickActionIfPossible()
        }
        .onChange(of: homeScreenQuickActions.pendingAction) { _, _ in
            presentPendingHomeScreenQuickActionIfPossible()
        }
        .onChange(of: homeScreenQuickActionsEnabled) { _, _ in
            presentPendingHomeScreenQuickActionIfPossible()
        }
        // The running gym session, reachable from ANY tab. It sits above the tab bar rather than
        // inside the Lift Log screen, because a workout outlives whichever screen you wandered to —
        // and because swiping the sheet away must minimise the session, not end it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if liftSession.isActive {
                LiftSessionBar()
                    .padding(.horizontal, 14)
                    // Clear the floating tab bar with the same constant every screen uses, or the
                    // session bar sits on top of the tab labels.
                    .padding(.bottom, NoopMetrics.tabBarClearance)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: liftSession.isActive)
        // A session left running by a previous launch is back before this view exists
        // (`LiftSessionController.resumeSaved`, from `StrandiOSApp.init`), as the BAR — not as a sheet
        // thrown in the user's face; they open it when they want it.
        .sheet(isPresented: $liftSession.isPresented) {
            LiftSessionView { }
        }
    }

    /// Mandatory launch gates defer an external action. Once the shell is available, an explicit Home
    /// Screen choice supersedes any ordinary shell sheet; choosing the already-open destination simply
    /// consumes the request and leaves that screen in place.
    private func presentPendingHomeScreenQuickActionIfPossible() {
        guard homeScreenQuickActionsEnabled,
              let action = homeScreenQuickActions.pendingAction else { return }

        let destination: QuickAction = switch action {
        case .liveHeartRate: .live
        case .startWorkout: .workout
        case .logJournal: .journal
        case .breathe: .breathe
        }
        homeScreenQuickActions.consume(action)
        withAnimation(Self.sheetEase) {
            showDevices = false
            routedPillar = nil
            quickAction = destination
        }
    }

    /// A routed v5 pillar screen wrapped in its own nav stack + Done button (mirrors `quickScreen`).
    @ViewBuilder
    private func pillarScreen(_ dest: NavRouter.Destination) -> some View {
        NavigationStack {
            Group {
                switch dest {
                case .insightsHub: InsightsHubView()
                case .labBook: LabBookView()
                case .fusedRecord: FusedRecordHost()
                case .rhythm: RhythmHost(onClose: { routedPillar = nil })
                case .devices: DevicesView()
                // .trends is never presented as a pillar sheet on iPhone (the requestedDestination
                // handler pushes it onto the More tab's stack instead), but the switch must stay
                // exhaustive. Fall back to Trends inside the sheet host if it ever arrives here.
                case .trends: TrendsView()
                // .activeWorkout routes through the quick-action Live sheet (handled above); this keeps the
                // switch exhaustive and falls back to Live if it ever reaches the pillar host.
                case .activeWorkout: LiveView()
                // .liveSession routes to the Today tab (handled above — its Start entry owns the cover);
                // this keeps the switch exhaustive and falls back to Today if it ever reaches the host.
                case .liveSession: LiquidTodayView()
                // .journal opens through the quick-action Journal sheet (handled above); this keeps the
                // switch exhaustive and falls back to the journal's Insights host if it ever reaches here.
                case .journal: JournalView()
                // .coach switches to the Coach tab (handled above — the morning-brief tap-through and the
                // #1862 launcher both arrive that way, the launcher's question riding on
                // `AICoachEngine.pendingPrompt`); this keeps the switch exhaustive and falls back to Coach if
                // it ever reaches the host.
                case .coach: CoachView()
                case .alarms: SmartAlarmView()
                }
            }
            // The Trends/Today fallbacks above emit TabRoute value pushes (#198), which need a
            // destination registered in THIS sheet's stack to resolve.
            .tabRouteDestinations()
            .background(StrandPalette.surfaceBase.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            // #1027: same fix as quickScreen — the pillar screens draw the full-bleed liquid sky, so a
            // transparent nav bar keeps it edge-to-edge instead of an opaque band clipping the top on scroll.
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { routedPillar = nil }
                        .foregroundStyle(StrandPalette.accent)
                }
            }
        }
    }

    /// Calm-easing curve (cubic-bezier(0.22,1,0.36,1)) at the README sheet-present duration.
    private static let sheetEase = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)

    /// The quick-action panel's open/close spring.
    private static let panelSpring = Animation.spring(response: 0.38, dampingFraction: 0.82)

    /// Tag of the bar's round "+" (iOS 26). Never a selected tab; see `tabSelection`.
    private static let quickActionsTag = 7

    /// The panel over the shell while open: a dimming scrim that closes it on any tap, and the grid of
    /// actions above the tab bar and the Coach accessory.
    @ViewBuilder private var quickActionPanelLayer: some View {
        if quickPanelOpen {
            if #available(iOS 26.0, *) {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation(Self.panelSpring) { quickPanelOpen = false } }
                    .transition(.opacity)
                QuickActionPanel(onPick: pickFromPanel)
                    .padding(.horizontal, NoopMetrics.space3)
                    // Clear the floating bar, and the Coach accessory stacked above it when it is on.
                    .padding(.bottom, NoopMetrics.tabBarClearance + (coachEnabled ? 56 : 0))
                    .transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
            }
            }
        }
    }

    /// Close the panel, then open the chosen screen with the calm sheet easing.
    private func pickFromPanel(_ pick: QuickPanelPick) {
        withAnimation(Self.panelSpring) { quickPanelOpen = false }
        withAnimation(Self.sheetEase) {
            switch pick {
            case .live: quickAction = .live
            case .workout: quickAction = .workout
            case .journal: quickAction = .journal
            case .breathe: quickAction = .breathe
            case .alarms: routedPillar = .alarms
            case .devices: showDevices = true
            }
        }
    }

    // MARK: - Quick-action sheet

    /// Routes a chosen quick action to the existing screen, or shows the action menu itself.
    @ViewBuilder
    private func quickActionDestination(_ action: QuickAction) -> some View {
        switch action {
        case .menu:
            QuickActionSheet { picked in
                // Swap the menu for the chosen destination on the next runloop so the sheet
                // re-presents cleanly (avoids dismiss/re-present races). Calm easing on re-present.
                quickAction = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    withAnimation(Self.sheetEase) { quickAction = picked }
                }
            }
            .presentationDetents([.height(344)])
            .presentationDragIndicator(.hidden)
        case .live:
            quickScreen(LiveView())
        case .workout:
            quickScreen(WorkoutsView())
        case .journal:
            quickScreen(JournalView())
        case .breathe:
            quickScreen(BreathingView())
        }
    }

    /// Wraps a routed quick-action screen in its own nav stack so it has a title bar + the
    /// shared surface background, matching how the More-tab links present these same views.
    private func quickScreen<V: View>(_ view: V) -> some View {
        NavigationStack {
            view
                .background(StrandPalette.surfaceBase.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                // #1027: these screens draw a full-bleed liquid sky (ScreenScaffold topBackground) that runs
                // edge-to-edge under a transparent bar — exactly how the tab roots present it. An OPAQUE
                // surfaceBase toolbar background sat on top of that sky and, as the content scrolled up, its
                // extended status-bar band CLIPPED the sky + the in-content header ("Live Body Console").
                // Hiding the bar background lets the sky stay continuous under the floating Done button.
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { quickAction = nil }
                            .foregroundStyle(StrandPalette.accent)
                    }
                }
        }
    }

    /// The Devices manager wrapped in its own nav stack + Done button (mirrors `quickScreen`, but
    /// dismisses the dedicated `showDevices` sheet rather than the quick-action item).
    private var devicesScreen: some View {
        NavigationStack {
            DevicesView()
                .background(StrandPalette.surfaceBase.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                // #1027: same fix as quickScreen — Devices draws the full-bleed liquid sky, so a transparent
                // nav bar keeps it edge-to-edge instead of an opaque band clipping the top on scroll.
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { showDevices = false }
                            .foregroundStyle(StrandPalette.accent)
                    }
                }
        }
    }

    /// A primary tab's root: its own NavigationStack and scroll-to-top signal.
    private func tabRoot<V: View>(_ view: V, path: Binding<NavigationPath>, scrollSignal: Int) -> some View {
        // Each primary tab gets its OWN NavigationStack so the in-content NavigationLinks (e.g. the Today
        // dashboard card rows) both navigate AND render opaque. An ORPHANED NavigationLink (no
        // NavigationStack ancestor) renders its whole label in a disabled/translucent state — that was
        // washing the Today cards over the hero scene and dimming their text to grey (2026-06-23).
        // The root view hides the system nav bar (each screen draws its own in-content header); pushed
        // detail screens get their own nav bar + back button. The stack is bound to the tab's path so a
        // re-tap of the active tab can pop it to the root (#135/#198); the roots' first-hop links push
        // TabRoute values, registered here ONCE per stack (a double registration double-pushes, #38).
        NavigationStack(path: path) {
            view
                .background(StrandPalette.surfaceBase.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
                .tabRouteDestinations()
        }
        // Drive this tab's root scroll-to-top on an at-root re-tap (#198 follow-up); read by ScreenScaffold
        // / LiquidTodayView inside. Only THIS tab's token changes on its reselect, so the others don't scroll.
        .environment(\.scrollToTopSignal, scrollSignal)
    }

    // The "More" tab is the app's catch-all index, drawn as the Settings hub draws its own landing page:
    // ScreenScaffold for the title1 "More" + subtitle, then one flat `SettingsHubGroup` card per group,
    // each row a `SettingsHubRowLabel` (colour tile, headline title, subhead line, chevron) with
    // `SettingsHubDivider` hairlines, and the cards spaced as the hub spaces them. The group names sit
    // above their cards as the overline the Settings pages use, and still collapse.
    /// The More tab's root.
    private func moreTabRoot(path: Binding<NavigationPath>, scrollSignal: Int) -> some View {
        NavigationStack(path: path) {
            ScreenScaffold(title: "More", subtitle: "Everything else, one tap away",
                           onRefresh: { await repo.refresh() },
                           topBackground: liquidScaffoldSky()) {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    moreSection("Insights", rows: moreInsightsRows)
                    moreSection("Body", rows: [
                        MoreRow("Live", "Heart rate and strap in real time",
                                "waveform.path.ecg", StrandPalette.tileRed, .live),
                        MoreRow("Workouts", "Sessions, effort and heart rate",
                                "figure.run", StrandPalette.tileOrange, .workouts),
                        MoreRow("Lift Log", "Programs, sessions and sets",
                                "dumbbell.fill", StrandPalette.tileAmber, .liftLog),
                        MoreRow("Health", "Live heart rate and vital signs",
                                "heart.text.square.fill", StrandPalette.tilePink, .health),
                        MoreRow("Lab Book", "Bloods, blood pressure and body numbers",
                                "books.vertical.fill", StrandPalette.tileIndigo, .labBook),
                        MoreRow("Stress", "Daytime stress and calm",
                                "bolt.heart.fill", StrandPalette.tileYellow, .stress),
                        MoreRow("Breathe", "Haptic-paced breathing",
                                "wind", StrandPalette.tileSky, .breathe),
                        MoreRow("Intervals", "Silent haptic interval timer",
                                "timer", StrandPalette.tileGreen, .intervals),
                        // Experimental beat-to-beat regularity visualization — self-gates on its own consent.
                        MoreRow("Rhythm", "Beat-to-beat timing, experimental",
                                "waveform.path", StrandPalette.tileViolet, .rhythm),
                    ])
                    moreSection("Data", rows: [
                        MoreRow("Your Data, Fused", "Each metric from its best source",
                                "square.stack.3d.up.fill", StrandPalette.tileIndigo, .fusedRecord),
                        MoreRow("Apple Health", "Your Apple Health data, charted",
                                "heart.fill", StrandPalette.tileRed, .appleHealth),
                        MoreRow("Mi Band", "Your Mi Band data, charted",
                                "figure.walk.motion", StrandPalette.tileAmber, .miBand),
                        MoreRow("Data Sources", "Import your history",
                                "externaldrive.fill", StrandPalette.tileBlue, .dataSources),
                        MoreRow("Backup & Sync", "Backups to a folder you choose",
                                "externaldrive.fill.badge.icloud", StrandPalette.tileOrange, .backupSync),
                        // #155: HealthKit-free Apple Health path for sideloaded installs (Siri Shortcut
                        // reads the opt-in Documents/noop_sync.txt drop file).
                        MoreRow("Shortcuts Export", "Apple Health without HealthKit",
                                "square.and.arrow.up.fill", StrandPalette.tileViolet, .shortcutsExport),
                        // The plain 4.0 vs 5.0/MG capability grid — what NOOP reads live off each strap.
                        MoreRow("NOOP Limitations", "What each WHOOP can read",
                                "list.bullet.rectangle", StrandPalette.tileGray, .noopLimitations),
                    ])
                    // #805/#811: the v7.3.1 #766 alarm consolidation moved Smart Alarm under a single
                    // "Alarms" sidebar entry (RootView .smartAlarm) but the regression dropped the row
                    // from the iPhone More list, leaving Alarms unreachable on iPhone. Restored here
                    // (routes to SmartAlarmView, the cross-platform iOS/macOS surface).
                    //
                    // Notifications (RootView .notifications) is deliberately NOT added: that screen is
                    // macOS-only (it picks which Mac apps tap your wrist via NSWorkspace, imports AppKit,
                    // and project.yml excludes Screens/NotificationSettingsView.swift from the iOS target),
                    // so it can't compile or apply on iPhone. iPhone's wrist-alert controls live on the
                    // Automations screen instead. Its absence from the iPhone More list is correct.
                    //
                    // The Test Centre (the diagnostics + bug-report hub) gets a first-class home here, not
                    // just buried in Settings, so the feedback loop is one tap from the More tab. Power
                    // saving (#477) lives here rather than inside Settings: the strap-battery levers are
                    // the ones people reach for when a strap is running down, so they get their own row.
                    moreSection("App", rows: [
                        MoreRow("Alarms", "Wake alarm and wind-down reminder",
                                "alarm.fill", StrandPalette.tileAmber, .alarms),
                        MoreRow("Automations", "Make the strap do things",
                                "wand.and.stars", StrandPalette.tileViolet, .automations),
                        MoreRow("Test Centre", "Tests, strap log and probes",
                                "stethoscope", StrandPalette.tileYellow, .testCentre),
                        MoreRow("Siri & Shortcuts", "Run NOOP actions hands-free",
                                "mic.fill", StrandPalette.tileIndigo, .siriShortcuts),
                        MoreRow("Power saving", "Ease the load on a low battery",
                                "battery.25", StrandPalette.tileGreen, .powerSaving),
                        MoreRow("Settings", "Profile, strap, units and more",
                                "gearshape.fill", StrandPalette.tileGray, .settings),
                    ])
                }
            }
            // Trends is pushed from this stack now, and its cards push `TabRoute` values, so this stack
            // registers those routes the way every tab root does (once: a second registration in the
            // same stack double-pushes, #38).
            .tabRouteDestinations()
            // The rows push MoreDestination VALUES so a re-tap of the More tab can pop them off the
            // bound path (#135/#198). Each destination keeps the per-screen wrapper the rows used to
            // apply inline (surfaceBase background, inline title bar, hidden bar background):
            // #1027 — a pushed sky-scaffold screen (Live, Workouts, Health, …) draws a full-bleed liquid
            // sky; an opaque surfaceBase nav-bar band sat over it and clipped the top on scroll. A hidden
            // bar background keeps the sky edge-to-edge. On the flat (no-sky) screens this is visually
            // identical at rest — the destination's own surfaceBase background shows through the bar.
            .navigationDestination(for: MoreDestination.self) { route in
                route.destination
                    .background(StrandPalette.surfaceBase.ignoresSafeArea())
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(.hidden, for: .navigationBar)
            }
        }
        // Scroll the More index to the top on an at-root re-tap (#198 follow-up); read by its ScreenScaffold.
        .environment(\.scrollToTopSignal, scrollSignal)
    }

    /// The Insights group, first on the page and led by Trends (no longer a tab). Journal is a tab of its
    /// own on iOS 26; before that the bar has no room for it, so it is listed here. K3: Coach is a
    /// top-level tab and is not listed under More.
    private var moreInsightsRows: [MoreRow] {
        var rows = [
            MoreRow("Trends", "Your metrics over time",
                    "chart.line.uptrend.xyaxis", StrandPalette.tileBlue, .trends),
            MoreRow("What Moves You", "What lifts or lowers your scores",
                    "wand.and.sparkles", StrandPalette.tileViolet, .insightsHub),
            MoreRow("Intelligence", "Your scores, worked out on-device",
                    "brain.head.profile", StrandPalette.tileIndigo, .intelligence),
        ]
        if #unavailable(iOS 26.0) {
            rows.append(MoreRow("Journal", "Your daily checklist",
                                "book.closed.fill", StrandPalette.tileAmber, .journal))
        }
        rows += [
            MoreRow("Insights", "How your habits and metrics relate",
                    "lightbulb.fill", StrandPalette.tileYellow, .insights),
            MoreRow("Explore", "Every metric, one tap deep",
                    "square.grid.2x2.fill", StrandPalette.tileSky, .explore),
            MoreRow("Compare", "Overlay metrics on one chart",
                    "rectangle.split.2x1.fill", StrandPalette.tileGreen, .compare),
        ]
        return rows
    }

    /// One titled, COLLAPSIBLE group in the More index (S2). The name is the overline a Settings page
    /// puts above its card, inset to the rows' edge, with a disclosure chevron; tapping it expands or
    /// collapses the group's card. Insights + Body default open, Data + App default collapsed (the
    /// `expandedMoreSections` seed) so the list is shorter at rest without dropping a single row. The card
    /// is the Settings hub's own `SettingsHubGroup`, with a `SettingsHubDivider` between rows.
    @ViewBuilder
    private func moreSection(_ title: String, rows: [MoreRow]) -> some View {
        let isOpen = expandedMoreSections.contains(title)
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            // A plain Button (not a SwiftUI DisclosureGroup) so the header keeps the exact overline styling
            // and the card below stays the hub's card. `title` stays the persisted key; only the shown
            // label is localized.
            Button {
                withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.24)) {
                    // Persist the toggle via the CSV-backed @AppStorage so the choice survives leaving and
                    // re-entering the More tab and relaunch (#860 item 2). MoreSectionPrefs owns encode/decode.
                    var open = expandedMoreSections
                    if isOpen { open.remove(title) } else { open.insert(title) }
                    expandedMoreSectionsCSV = MoreSectionPrefs.encode(open)
                }
            } label: {
                HStack(spacing: NoopMetrics.space2) {
                    Text(LocalizedStringKey(title)).strandOverline()
                    Spacer(minLength: NoopMetrics.space2)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                }
                .padding(.horizontal, NoopMetrics.space4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .tapButtonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey(title)))
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(Text(isOpen ? String(localized: "Expanded") : String(localized: "Collapsed")))
            .accessibilityHint(Text(isOpen ? String(localized: "Double tap to collapse") : String(localized: "Double tap to expand")))

            if isOpen {
                SettingsHubGroup {
                    ForEach(Array(rows.enumerated()), id: \.element.route) { index, row in
                        if index > 0 { SettingsHubDivider() }
                        row
                    }
                }
            }
        }
    }
}

/// Every screen the More index links to, as a `Hashable` value the tab's `NavigationPath` can carry
/// (#198): a closure-destination push would bypass the path and be un-poppable on tab re-tap. The
/// per-screen chrome the old inline links applied lives at the single `navigationDestination(for:)`
/// registration in `moreTab`.
private enum MoreDestination: Hashable {
    case trends, insightsHub, intelligence, coach, insights, journal, explore, compare
    case live, workouts, liftLog, health, labBook, stress, breathe, intervals, rhythm
    case fusedRecord, appleHealth, miBand, dataSources, backupSync, shortcutsExport, noopLimitations
    case alarms, automations, testCentre, siriShortcuts, powerSaving, settings

    @ViewBuilder var destination: some View {
        switch self {
        case .trends:          TrendsView()
        case .insightsHub:     InsightsHubView()
        case .intelligence:    IntelligenceView()
        case .coach:           CoachView()
        case .insights:        InsightsView()
        case .journal:         JournalView()
        case .explore:         MetricExplorerView()
        case .compare:         CompareView()
        case .live:            LiveView()
        case .workouts:        WorkoutsView()
        case .liftLog:         LiftLogView()
        case .health:          HealthView()
        case .labBook:         LabBookView()
        case .stress:          StressView()
        case .breathe:         BreathingView()
        case .intervals:       IntervalTimerView()
        case .rhythm:          RhythmHost()
        case .fusedRecord:     FusedRecordHost()
        case .appleHealth:     AppleHealthView()
        case .miBand:          XiaomiBandView()
        case .dataSources:     DataSourcesView()
        case .noopLimitations: NoopLimitationsView()
        case .backupSync:      BackupSyncView()
        case .shortcutsExport: ShortcutExportSettingsView()
        case .alarms:          SmartAlarmView()
        case .automations:     AutomationsView()
        case .testCentre:      TestCentreView()
        case .siriShortcuts:   SiriShortcutsSettingsView()
        case .powerSaving:     PowerSavingView()
        case .settings:        SettingsView()
        }
    }
}


/// One tappable destination row in the More index: a `NavigationLink` pushing `route`, labelled with the
/// Settings hub's own row (`SettingsHubRowLabel`: a `tint` tile with a white `icon`, the title, the
/// subtitle line and a chevron) and pressed with the hub's `LiquidPressStyle`, so a More row and a
/// Settings row are the same row.
private struct MoreRow: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let icon: String
    let tint: Color
    let route: MoreDestination

    init(_ title: LocalizedStringKey, _ subtitle: LocalizedStringKey, _ icon: String, _ tint: Color,
         _ route: MoreDestination) {
        self.title = title; self.subtitle = subtitle; self.icon = icon; self.tint = tint; self.route = route
    }

    var body: some View {
        NavigationLink(value: route) {
            SettingsHubRowLabel(systemImage: icon, tint: tint, title: title, subtitle: subtitle)
        }
        .tapButtonStyle(LiquidPressStyle())
    }
}

// MARK: - Quick actions (centre FAB)

/// The destinations the centre FAB can present. `.menu` is the action sheet itself; the rest
/// route to existing screens. `Identifiable` so it drives `.sheet(item:)`.
private enum QuickAction: Int, Identifiable {
    case menu, live, workout, journal, breathe
    var id: Int { rawValue }
}

/// The bottom sheet of quick actions presented by the centre FAB. Spec bottom sheet: surfaceOverlay
/// fill, gold hairline top edge, grab handle, three flat action rows that route to existing screens.
private struct QuickActionSheet: View {
    /// Called with the picked destination (the host swaps the menu for that screen).
    let onPick: (QuickAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Grab handle (36×4) in the slate hairline tone.
            Capsule()
                .fill(StrandPalette.hairlineStrong)
                .frame(width: 36, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 14)

            Text("QUICK ACTIONS")
                .font(StrandFont.overline)
                .tracking(1.6)
                .foregroundStyle(StrandPalette.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

            VStack(spacing: 8) {
                row("Live HR", icon: "waveform.path.ecg", tint: StrandPalette.metricRose) { onPick(.live) }
                row("Start workout", icon: "figure.run", tint: StrandPalette.effortColor) { onPick(.workout) }
                row("Log journal", icon: "square.and.pencil", tint: StrandPalette.accent) { onPick(.journal) }
                row("Breathe", icon: "wind", tint: StrandPalette.restColor) { onPick(.breathe) }
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            NoopChromeSurface()
                .overlay(alignment: .top) {
                    // Gold hairline top edge per the bottom-sheet spec.
                    Rectangle()
                        .fill(StrandPalette.gold.opacity(0.35))
                        .frame(height: 1)
                }
                .ignoresSafeArea()
        )
    }

    /// One flat action row: hued line-icon tile + title, inset surface, hairline border.
    private func row(_ title: LocalizedStringKey, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous).fill(StrandPalette.surfaceInset))
                Text(title)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(NoopPanelSurface(cornerRadius: NoopMetrics.tileRadius))
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
    }
}

/// What the quick-action panel can open.
private enum QuickPanelPick: CaseIterable {
    case live, workout, journal, breathe, alarms, devices
}

/// iOS 26 quick actions: a Liquid Glass panel above the tab bar holding a grid of round glass buttons,
/// each with its label underneath, opened by the bar's round "+". Every action opens an existing screen.
@available(iOS 26.0, *)
private struct QuickActionPanel: View {
    let onPick: (QuickPanelPick) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: NoopMetrics.space2), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: NoopMetrics.space5) {
            item("Live HR", icon: "waveform.path.ecg", .live)
            item("Start workout", icon: "figure.run", .workout)
            item("Log journal", icon: "square.and.pencil", .journal)
            item("Breathe", icon: "wind", .breathe)
            item("Alarms", icon: "alarm", .alarms)
            item("Devices", icon: "applewatch.radiowaves.left.and.right", .devices)
        }
        .padding(.vertical, NoopMetrics.space6)
        .padding(.horizontal, NoopMetrics.space3)
        .frame(maxWidth: 520)
        .glassEffect(.regular, in: .rect(cornerRadius: NoopMetrics.cardRadius))
    }

    private func item(_ title: LocalizedStringKey, icon: String, _ pick: QuickPanelPick) -> some View {
        Button { onPick(pick) } label: {
            VStack(spacing: NoopMetrics.space2) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .frame(width: 60, height: 60)
                    .glassEffect(.regular.interactive(), in: .circle)
                Text(title)
                    .font(StrandFont.subhead.weight(.medium))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
    }
}

private extension View {
    /// Hang the shell's sheets, routing and Coach cover on the tab bar (see `RootTabView.shellModifiers`).
    func coachShellModifiers(_ root: RootTabView) -> some View {
        root.shellModifiers(self)
    }

    /// Coach in the tab bar's bottom accessory (iOS 26), or nothing when Coach is off.
    @available(iOS 26.0, *)
    @ViewBuilder
    func coachAccessory(enabled: Bool, namespace: Namespace.ID, open: @escaping () -> Void) -> some View {
        if enabled {
            self.tabViewBottomAccessory {
                CoachAccessory(namespace: namespace, open: open)
            }
        } else {
            self
        }
    }

    /// The native zoom transition out of the Coach accessory. iOS 26.
    @ViewBuilder
    func coachZoomTransition(in namespace: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) {
            self.navigationTransition(.zoom(sourceID: "coach", in: namespace))
        } else {
            self
        }
    }
}

/// "Ask Coach anything" in the tab bar's accessory slot (iOS 26): a plain button the app owns, so it can
/// be the zoom transition's source. iOS draws the slot's Liquid Glass around it.
@available(iOS 26.0, *)
private struct CoachAccessory: View {
    let namespace: Namespace.ID
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            // The sparkles on their own, in the primary text colour (white on the dark glass) and a little
            // larger (no badge behind them), then the prompt in body-size secondary text.
            HStack(spacing: NoopMetrics.space3) {
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .frame(width: 32, height: 32)
                Text("Ask Coach anything")
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, NoopMetrics.space3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .matchedTransitionSource(id: "coach", in: namespace)
        .accessibilityLabel("Coach")
    }
}

#endif

/// #1841: apply the iOS 26 tab-bar minimise behaviour, doing nothing on older systems.
///
/// The availability branch is deliberately the ONLY branch. `RootTabView` already documents what happens
/// when a condition that flips at runtime wraps this `TabView`: #519 put two states in separate
/// `_ConditionalContent` branches, and every navigation rebuilt the whole subtree, resetting `@State`
/// inside the tab roots — scroll offsets, chart ranges, expanded sections.
///
/// So the preference must NOT select between branches. It selects the modifier's ARGUMENT, while the
/// availability check — fixed for the life of the process — is what picks a branch. Toggling the setting
/// changes a value, never the view's identity.
extension View {
    @ViewBuilder
    func noopTabBarAutoHide(_ enabled: Bool) -> some View {
        if #available(iOS 26.0, *) {
            // `.onScrollDown` minimises to a pill on downward scroll; `.never` pins it fully visible.
            self.tabBarMinimizeBehavior(enabled ? .onScrollDown : .never)
        } else {
            self
        }
    }
}

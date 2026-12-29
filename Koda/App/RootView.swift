import KodaCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @State private var homePath: [Route] = []
    @State private var newPath: [Route] = []
    @State private var radioPath: [Route] = []
    @State private var libraryPath: [Route] = []
    @State private var searchPath: [Route] = []
    @State private var videosPath: [Route] = []
    @State private var subscriptionsPath: [Route] = []
    @State private var watchedPath: [Route] = []
    @State private var videoSearchPath: [Route] = []
    @State private var showsNowPlaying = false
    /// A recap's story asked for from outside a page (its notification, Siri); owned here for the
    /// same reason as Now Playing's, and mirrored from `AppModel.recapStory`.
    @State private var recapStory: RecapPeriod?
    /// This season's "Recap is here" greeting while it is up, and whether it was answered with
    /// See My Recap (opened once the sheet has gone, since a cover can't rise under a sheet).
    @State private var recapSplash: RecapPreview?
    @State private var opensSplashRecap = false
    @Environment(\.scenePhase) private var scenePhase

    private var showsVideoBar: Bool {
        let videos = model.videos
        return videos.current != nil && !videos.isOnItsPage && (model.settings.mode == .video || videos.isPlaying)
    }

    /// The splash due now, if nothing else is in front: in music mode (Recap is the music's),
    /// never over the welcome, a profile, an update notice, Now Playing, a story,
    /// or any sheet or alert the root shows. A second sheet asked for while one
    /// is up is never shown, so it would wait unanswered and hold the update notice back.
    private var dueRecapSplash: RecapPreview? {
        guard !Platform.isMac, model.settings.mode == .music, model.onboarding == nil, !model.isProfilePresented,
              model.updates.offered == nil, !showsNowPlaying, recapStory == nil, model.recapStory == nil,
              model.playlistTarget == nil, model.shareTarget == nil, model.videoDownloadTarget == nil,
              model.spotifyTarget == nil, !model.isAddingProfile, model.linkError == nil
        else { return nil }
        return RecapSplash.due(on: .now, shownYear: model.settings.recapSplashYear(for: model.roster.activeID),
                               years: model.recap.previews[.year] ?? [])
    }

    /// Either answer, a swipe down included, is the answer for this season. See My Recap opens
    /// its page on the current tab with the story over it, so closing the story lands there.
    private func answeredRecapSplash() {
        defer { opensSplashRecap = false }
        guard let year = RecapSplash.year(on: .now) else { return }
        model.settings.setRecapSplashYear(year, for: model.roster.activeID)
        guard opensSplashRecap, let period = model.recap.previews[.year]?.first(where: {
            Calendar.current.component(.year, from: $0.period.start) == year
        })?.period else { return }
        model.open(.recap(period))
        recapStory = period
    }

    var body: some View {
        #if os(iOS)
        phone
        #else
        MacRootView()
        #endif
    }

#if os(iOS)
    @Environment(\.horizontalSizeClass) private var widthClass

    private var hasAccessory: Bool {
        !model.isSelectingSongs && (showsVideoBar || (player.current != nil && model.settings.mode == .music))
    }

    @ViewBuilder private var accessory: some View {
        if showsVideoBar {
            VideoMiniPlayer(playback: model.videos) {
                if let video = model.videos.current { model.open(.video(video)) }
            }
        } else {
            MiniPlayer {
                if canDock { dockCollapsed = false }
                else { showsNowPlaying = true }
            }
        }
    }

    private var homePage: some View {
        NavigationStack(path: $homePath) {
            // A fresh Home for each profile: its own mix, picks and snapshot.
            HomeView().id(model.roster.activeID).routeDestinations().compactProfile()
        }
    }

    private var newMusicPage: some View {
        NavigationStack(path: $newPath) {
            NewMusicView().id(model.roster.activeID).routeDestinations().compactProfile()
        }
    }

    private var radioPage: some View {
        NavigationStack(path: $radioPath) {
            RadioView().routeDestinations().compactProfile()
        }
    }

    private var libraryPage: some View {
        NavigationStack(path: $libraryPath) {
            LibraryView().routeDestinations().compactProfile()
        }
    }

    private var searchPage: some View {
        NavigationStack(path: $searchPath) {
            SearchView().routeDestinations().compactProfile()
        }
    }

    private var safeTab: Binding<AppTab> {
        Binding(get: { available(model.selectedTab) }, set: { model.selectedTab = available($0) })
    }

    private func available(_ tab: AppTab) -> AppTab {
        guard !model.online else { return tab }
        switch tab {
        case .home, .newMusic: return .library
        case .videos: return .watched
        default: return tab
        }
    }

    private var tabs: some View {
        return TabView(selection: safeTab) {
            if model.settings.mode == .music {
                if model.online {
                    Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                        homePage
                    }
                    Tab("New", systemImage: "square.grid.2x2.fill", value: AppTab.newMusic) {
                        newMusicPage
                    }
                }
                Tab("Radio", systemImage: "dot.radiowaves.left.and.right", value: AppTab.radio) {
                    radioPage
                }
                Tab("Library", systemImage: "square.stack.fill", value: AppTab.library) {
                    libraryPage
                }
                Tab(value: AppTab.search, role: .search) {
                    searchPage
                }
            } else {
                if model.online {
                    Tab("Home", systemImage: "play.rectangle.fill", value: AppTab.videos) {
                        NavigationStack(path: $videosPath) {
                            // Each profile's own feed and watched list.
                            VideoHomeView(feed: model.videoFeed(.home)).id(model.roster.activeID).routeDestinations().compactProfile()
                        }
                    }
                }
                if model.roster.active.isSignedIn {
                    Tab("Subscriptions", systemImage: "person.2.crop.square.stack.fill", value: AppTab.subscriptions) {
                        NavigationStack(path: $subscriptionsPath) {
                            VideoHomeView(feed: model.videoFeed(.subscriptions)).id(model.roster.activeID).routeDestinations().compactProfile()
                        }
                    }
                }
                Tab("Library", systemImage: "rectangle.stack.fill", value: AppTab.watched) {
                    NavigationStack(path: $watchedPath) {
                        VideoLibraryView().routeDestinations().compactProfile()
                    }
                }
                Tab(value: AppTab.videoSearch, role: .search) {
                    NavigationStack(path: $videoSearchPath) {
                        VideoSearchView().routeDestinations().compactProfile()
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(.sidebar)
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(MiniPlayerAccessory(isEnabled: hasAccessory) { accessory })
    }

    private func selectTab(_ tab: AppTab) {
        if tab == .library { libraryPath = [] }
        if model.selectedTab == tab {
            switch tab {
            case .home: homePath = []
            case .newMusic: newPath = []
            case .radio: radioPath = []
            case .search: searchPath = []
            default: break
            }
        }
        model.selectedTab = tab
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var windowWidth: CGFloat = 0
    @State private var sidebarVisibility: NavigationSplitViewVisibility = .automatic
    @State private var previousVisibility: NavigationSplitViewVisibility?
    @State private var fillsScreen = false
    @State private var dockCollapsed = false
    @State private var playerPanel: NowPlayingView.Panel = .artwork

    private var canDock: Bool {
        fillsScreen && widthClass == .regular && model.settings.mode == .music &&
            player.current != nil && !showsVideoBar
    }

    private var placement: PlayerPlacement {
        .resolve(canDock: canDock, collapsed: dockCollapsed, expanded: showsNowPlaying)
    }

    private var wideMusic: some View {
        NavigationSplitView(columnVisibility: $sidebarVisibility) {
            MusicSidebar(libraryPath: $libraryPath, select: selectTab)
                .id(model.roster.activeID)
                .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 340)
        } detail: {
            Group {
                switch available(model.selectedTab) {
                case .newMusic: newMusicPage
                case .radio: radioPage
                case .library: libraryPage
                case .search: searchPage
                default: homePage
                }
            }
            .safeAreaInset(edge: .bottom) {
                if hasAccessory && placement == .bottom {
                    accessory
                        .padding(.horizontal, 10)
                        .frame(maxWidth: 660, minHeight: 58)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: placement == .dock && windowWidth < 1060, initial: true) { _, needsSpace in
            if needsSpace {
                if previousVisibility == nil { previousVisibility = sidebarVisibility }
                sidebarVisibility = .detailOnly
            } else if let previousVisibility {
                sidebarVisibility = previousVisibility
                self.previousVisibility = nil
            }
        }
        .inspector(isPresented: Binding(get: { placement == .dock }, set: { shown in
            if !shown && placement == .dock { dockCollapsed = true }
        })) {
            NowPlayingView(presentation: .dock, sharedPanel: $playerPanel, expand: { showsNowPlaying = true })
                .appEnvironment(model)
                .environment(\.closeNowPlaying, { dockCollapsed = true })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .inspectorColumnWidth(min: 320, ideal: min(456, max(328, windowWidth * 0.34)), max: 480)
        }
    }

    private var phone: some View {
        @Bindable var model = model
        return Group {
            if widthClass == .regular && model.settings.mode == .music {
                wideMusic
            } else {
                tabs
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .onChange(of: model.online, initial: true) { _, _ in
            model.selectedTab = available(model.selectedTab)
        }
        .onChange(of: model.selectedTab) { _, tab in
            if tab != available(tab) { model.selectedTab = available(tab) }
        }
        // Each mode opens on its own Home.
        .onChange(of: model.settings.mode) { _, mode in
            if model.selectedTab.mode != mode { model.selectedTab = available(mode == .music ? .home : .videos) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        .background { PlayerWindowProbe(fillsScreen: $fillsScreen).allowsHitTesting(false) }
        .onChange(of: fillsScreen) { _, full in
            dockCollapsed = false
            if !full { showsNowPlaying = false }
        }
        .onChange(of: player.current == nil) { _, empty in
            if empty { dockCollapsed = false }
        }
        .onChange(of: placement) { _, next in
            if next == .bottom { playerPanel = .artwork }
        }
        .accessibilityHidden(showsNowPlaying)
        .allowsHitTesting(!showsNowPlaying)
        .overlay {
            ZStack {
                if placement == .expanded {
                    NowPlayingView(presentation: .phone, sharedPanel: $playerPanel)
                        .appEnvironment(model)
                        .environment(\.closeNowPlaying, { showsNowPlaying = false })
                        .accessibilityAddTraits(.isModal)
                        .transition(reduced ? .opacity : .move(edge: .bottom))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduced ? .linear(duration: 0.12) : .snappy(duration: 0.25, extraBounce: 0), value: showsNowPlaying)
        }
        .onChange(of: model.isNowPlayingPresented) { _, shown in showsNowPlaying = shown }
        .onChange(of: showsNowPlaying) { _, shown in model.isNowPlayingPresented = shown }
        .playlistPicker(whenOnTop: placement == .bottom)
        .songSharer(whenOnTop: placement == .bottom)
        .videoDownloader(whenOnTop: !showsNowPlaying)
        .spotifyImporter(whenOnTop: placement == .bottom)
        .sheet(isPresented: $model.isProfilePresented) { ProfileView().appEnvironment(model) }
        // A new release found by the daily check; never over the welcome or Settings, which
        // shows it itself when asked from there.
        .sheet(item: Binding(get: { model.onboarding == nil && !model.isProfilePresented && recapSplash == nil && recapStory == nil
                                    ? model.updates.offered : nil },
                             set: { if $0 == nil { model.updates.dismiss() } })) { release in
            UpdateNoticeView(release: release).appEnvironment(model)
        }
        .sheet(isPresented: $model.isAddingProfile) { AddProfileView().appEnvironment(model) }
        // "Your 2026 Recap is here", once a season for a listener with a year to look back on.
        .sheet(item: $recapSplash, onDismiss: answeredRecapSplash) { preview in
            RecapSplashView(preview: preview) { opensSplashRecap = true }
                .appEnvironment(model)
        }
        .onChange(of: dueRecapSplash?.id, initial: true) {
            if recapSplash == nil, let due = dueRecapSplash { recapSplash = due }
        }
        // The splash needs this season's year read from the plays, which Home reads only with
        // its own Recap card on; asked again on coming back, as the season may have begun since.
        .task(id: RecapSplashCheck(phase: scenePhase, profile: model.roster.activeID)) {
            guard scenePhase == .active, let year = RecapSplash.year(on: .now), model.settings.recapSplashYear(for: model.roster.activeID) != year else { return }
            // A moment after launch, so it doesn't greet the listener before the app does.
            try? await Task.sleep(for: .seconds(1.5))
            await model.recap.refresh()
        }
        .fullScreenCover(item: $model.onboarding) { start in
            OnboardingView(start: start, music: model.music, library: model.library).appEnvironment(model)
        }
        .recapStories($recapStory)
        .onChange(of: model.recapStory, initial: true) { _, period in
            guard let period else { return }
            recapStory = period
            model.recapStory = nil
        }
        // Pages opened in another profile (its playlists, its liked songs) aren't this one's.
        .onChange(of: model.roster.activeID) {
            homePath = []
            newPath = []
            radioPath = []
            libraryPath = []
            searchPath = []
            videosPath = []
            subscriptionsPath = []
            watchedPath = []
            videoSearchPath = []
        }
        .onOpenURL { url in
            if !model.open(url) { model.linkError = "Eclat can open links to YouTube and YouTube Music (songs, videos, albums, playlists, artists and channels) and Spotify (songs, albums and playlists)." }
        }
        .alert("Couldn't Open Link", isPresented: Binding(get: { model.linkError != nil }, set: { if !$0 { model.linkError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.linkError ?? "")
        }
        .onChange(of: model.pendingRoute) { _, route in
            guard let route else { return }
            model.pendingRoute = nil
            switch model.selectedTab {
            case .home: homePath.append(route)
            case .newMusic: newPath.append(route)
            case .radio: radioPath.append(route)
            case .library: libraryPath.append(route)
            case .videos: videosPath.append(route)
            case .subscriptions: subscriptionsPath.append(route)
            case .watched: watchedPath.append(route)
            case .videoSearch: videoSearchPath.append(route)
            case .search: searchPath.append(route)
            }
        }
    }
#endif
}


#if os(iOS)
/// The mini player as the tab bar's accessory; hidden while nothing is queued where the system allows it.
private struct MiniPlayerAccessory<Accessory: View>: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder var accessory: () -> Accessory

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isEnabled, content: accessory)
        } else {
            content.tabViewBottomAccessory(content: accessory)
        }
    }
}
#endif

/// When to read the plays for the Recap splash again: coming back to the app, or another profile.
private struct RecapSplashCheck: Equatable {
    var phase: ScenePhase
    var profile: UUID
}


#if os(iOS)
private struct CompactProfile: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width

    func body(content: Content) -> some View {
        Group {
            if width == .regular && model.settings.mode == .music {
                content
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(Color(uiColor: .systemBackground), for: .navigationBar)
                    .toolbarBackground(.visible, for: .navigationBar)
            } else {
                content
            }
        }
        .toolbar {
            if !model.online && model.settings.videoModeEnabled {
                ToolbarItem(placement: .topBarLeading) { ModeToggle() }
                    .sharedBackgroundVisibility(.hidden)
            }
            if width != .regular || model.settings.mode == .video {
                ToolbarItem(placement: .topBarTrailing) {
                    ProfileToolbarButton { model.isProfilePresented = true }
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
    }
}

private extension View {
    func compactProfile() -> some View { modifier(CompactProfile()) }
}
#endif

#if os(iOS)
/// Read the window hosting this root, including when multiple scenes use different displays.
private struct PlayerWindowProbe: UIViewRepresentable {
    @Binding var fillsScreen: Bool

    func makeUIView(context: Context) -> Probe {
        let binding = $fillsScreen
        let probe = Probe()
        probe.report = { if binding.wrappedValue != $0 { binding.wrappedValue = $0 } }
        return probe
    }

    func updateUIView(_ view: Probe, context: Context) { view.measure() }

    final class Probe: UIView {
        var report: ((Bool) -> Void)?
        private var pending = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            measure()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            measure()
        }

        func measure() {
            guard !pending, traitCollection.userInterfaceIdiom == .pad else { return }
            pending = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                pending = false
                guard let window, let screen = window.windowScene?.screen else { return }
                let space = screen.coordinateSpace
                report?(PlayerPlacement.fillsDisplay(window: window.convert(window.bounds, to: space),
                                                    screen: space.bounds, scale: screen.scale))
            }
        }
    }
}
#endif

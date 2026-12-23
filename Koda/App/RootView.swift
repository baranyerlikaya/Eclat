import KodaCore
import SwiftUI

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
    @Namespace private var playerTransition
    /// Now Playing's presentation, owned here rather than bound to the model: when the cover's
    /// binding comes from an @Observable model, the zoom out of the tab bar accessory finds no
    /// source view and falls back to a plain slide up (FB20772137, iOS 26.1 on). The model's
    /// `isNowPlayingPresented` mirrors it, for opening and closing from elsewhere.
    @State private var showsNowPlaying = false
    /// Another device's controls (Koda Cloud), opened from the mini player while it plays there.
    @State private var remoteSheet: RemoteSheetID?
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
    /// never over the welcome, a profile, an update notice, Now Playing, a story, another
    /// device's controls, or any sheet or alert the root shows. A second sheet asked for while one
    /// is up is never shown, so it would wait unanswered and hold the update notice back.
    private var dueRecapSplash: RecapPreview? {
        guard !Platform.isMac, model.settings.mode == .music, model.onboarding == nil, !model.isProfilePresented,
              model.updates.offered == nil, !showsNowPlaying, recapStory == nil, model.recapStory == nil, remoteSheet == nil,
              model.playlistTarget == nil, model.shareTarget == nil, model.videoDownloadTarget == nil,
              model.spotifyTarget == nil, !model.isAddingProfile, model.linkError == nil, model.sentOffer == nil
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
        !model.isSelectingSongs && (showsVideoBar || ((player.current != nil || model.live.remote != nil) && model.settings.mode == .music))
    }

    @ViewBuilder private var accessory: some View {
        if showsVideoBar {
            VideoMiniPlayer(playback: model.videos) {
                if let video = model.videos.current { model.open(.video(video)) }
            }
        } else if let remote = model.live.remote {
            // Another of the profile's devices plays and this one doesn't: show and control it there.
            RemoteMiniPlayer(peer: remote) { remoteSheet = RemoteSheetID(id: remote.id) }
        } else {
            MiniPlayer { showsNowPlaying = true }
                .matchedTransitionSource(id: "player", in: playerTransition)
        }
    }

    private var homePage: some View {
        NavigationStack(path: $homePath) {
            // A fresh Home for each profile: its own mix, picks and snapshot.
            HomeView().id(model.roster.activeID).routeDestinations()
        }
    }

    private var newMusicPage: some View {
        NavigationStack(path: $newPath) {
            NewMusicView().id(model.roster.activeID).routeDestinations()
        }
    }

    private var radioPage: some View {
        NavigationStack(path: $radioPath) {
            RadioView().routeDestinations()
        }
    }

    private var libraryPage: some View {
        NavigationStack(path: $libraryPath) {
            LibraryView().routeDestinations()
        }
    }

    private var searchPage: some View {
        NavigationStack(path: $searchPath) {
            SearchView().routeDestinations()
        }
    }

    private var tabs: some View {
        @Bindable var model = model
        return TabView(selection: $model.selectedTab) {
            if model.settings.mode == .music {
                Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                    homePage
                }
                Tab("New", systemImage: "square.grid.2x2.fill", value: AppTab.newMusic) {
                    newMusicPage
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
                Tab("Home", systemImage: "play.rectangle.fill", value: AppTab.videos) {
                    NavigationStack(path: $videosPath) {
                        // Each profile's own feed and watched list.
                        VideoHomeView(feed: model.videoFeed(.home)).id(model.roster.activeID).routeDestinations()
                    }
                }
                if model.roster.active.isSignedIn {
                    Tab("Subscriptions", systemImage: "person.2.crop.square.stack.fill", value: AppTab.subscriptions) {
                        NavigationStack(path: $subscriptionsPath) {
                            VideoHomeView(feed: model.videoFeed(.subscriptions)).id(model.roster.activeID).routeDestinations()
                        }
                    }
                }
                Tab("Library", systemImage: "rectangle.stack.fill", value: AppTab.watched) {
                    NavigationStack(path: $watchedPath) {
                        VideoLibraryView().routeDestinations()
                    }
                }
                Tab(value: AppTab.videoSearch, role: .search) {
                    NavigationStack(path: $videoSearchPath) {
                        VideoSearchView().routeDestinations()
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(.sidebar)
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(MiniPlayerAccessory(isEnabled: !model.isSelectingSongs) {
            HStack(spacing: 6) {
                ProfileToolbarButton { model.isProfilePresented = true }
                    .frame(width: 44, height: 44)
                if hasAccessory {
                    accessory
                } else {
                    Button { model.isProfilePresented = true } label: {
                        Text(model.roster.active.displayName)
                            .font(.scaled(.subheadline).weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 6)
        })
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

    private var wideMusic: some View {
        NavigationSplitView {
            MusicSidebar(libraryPath: $libraryPath, select: selectTab)
                .id(model.roster.activeID)
                .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 340)
        } detail: {
            Group {
                switch model.selectedTab {
                case .newMusic: newMusicPage
                case .radio: radioPage
                case .library: libraryPage
                case .search: searchPage
                default: homePage
                }
            }
            .safeAreaInset(edge: .bottom) {
                if hasAccessory {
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
        // Each mode opens on its own Home.
        .onChange(of: model.settings.mode) { _, mode in
            if model.selectedTab.mode != mode { model.selectedTab = mode == .music ? .home : .videos }
        }
        .sheet(item: $remoteSheet) { sheet in
            RemotePlayerSheet(peerID: sheet.id).appEnvironment(model)
        }
        .fullScreenCover(isPresented: $showsNowPlaying) {
            NowPlayingView()
                .appEnvironment(model)
                .navigationTransition(.zoom(sourceID: "player", in: playerTransition))
        }
        .onChange(of: model.isNowPlayingPresented) { _, shown in showsNowPlaying = shown }
        .onChange(of: showsNowPlaying) { _, shown in model.isNowPlayingPresented = shown }
        .playlistPicker(whenOnTop: !showsNowPlaying)
        .songSharer(whenOnTop: !showsNowPlaying)
        .videoDownloader(whenOnTop: !showsNowPlaying)
        .spotifyImporter(whenOnTop: !showsNowPlaying)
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
        // A command to another device (or something sent to one) that didn't get there; the
        // remote player's sheet shows it itself while it is up.
        .modifier(CommandFailureAlert(isEnabled: remoteSheet == nil && !showsNowPlaying && !model.isProfilePresented))
        // Something another device sent here to open; waits for the sheets to go.
        .modifier(SentOfferAlert(isEnabled: remoteSheet == nil && !showsNowPlaying && !model.isProfilePresented))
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

/// Which device's controls are open.
struct RemoteSheetID: Identifiable, Hashable {
    let id: String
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


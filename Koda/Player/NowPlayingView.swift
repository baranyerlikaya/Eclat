import KodaCore
import SwiftUI

/// The full-screen player.
struct NowPlayingView: View {
    enum Presentation { case standard, phone, dock }
    let presentation: Presentation
    private let sharedPanel: Binding<Panel>?
    private let expand: (() -> Void)?

    init(presentation: Presentation = .standard, sharedPanel: Binding<Panel>? = nil, expand: (() -> Void)? = nil) {
        self.presentation = presentation
        self.sharedPanel = sharedPanel
        self.expand = expand
    }
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.2)))
    private var pull = PlayerPull()
    @State private var released: CGFloat?
    private var travel: CGFloat { reduceMotion ? 0 : released ?? pull.distance }
    private var fraction: CGFloat { min(1, travel / 190) }

    enum Panel: Equatable {
        case artwork, lyrics, queue
    }

    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeNowPlaying) private var closeNowPlaying
    @State private var localPanel: Panel = .artwork
    private var panel: Panel {
        get { sharedPanel?.wrappedValue ?? localPanel }
        nonmutating set {
            if let sharedPanel { sharedPanel.wrappedValue = newValue }
            else { localPanel = newValue }
        }
    }
    @Namespace private var artworkSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Room for the cover and the lyrics or queue side by side: a Mac window, an iPad in landscape.
    private var isWide: Bool { size.width >= 760 && size.height >= 540 }
    private var landscape: Bool { size.width >= 560 && size.height < 540 }
    private var compact: Bool { size.height < 710 || panel != .artwork }
    /// The album's tall loop is ready to show.
    @State private var hasTallArt = false
    @State private var hasSquareArt = false
    @Environment(\.scenePhase) private var phase
    @State private var clock = LightClock()
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var flowing: Bool {
        phase == .active && !reduceMotion && player.wantsToPlay &&
        app.settings.animatesPlayerBackground && (!showsMotionArt || (isWide && panel != .artwork))
    }

    @State private var paletteModel = PaletteModel()
    @State private var size: CGSize = .zero

    /// With a tall loop the album's art moves in place of the square cover, as Music shows it:
    /// across the top of the one-column player while its cover page is open, and down the whole
    /// cover column of the wide one, beside lyrics or Up Next too.
    private var showsMotionArt: Bool { !reduceMotion && !landscape && hasTallArt && (isWide || panel == .artwork) }

    /// The wide player's controls sit over the art's middle while lyrics or Up Next are beside it.
    private var sideArtWidth: CGFloat { SideMotionArt.width(in: size, beside: panel != .artwork) }

    var body: some View {
        ZStack {
            MeshBackground(palette: paletteModel.palette, subdued: hasSquareArt || showsMotionArt,
                           reading: panel != .artwork,
                           sideVideo: showsMotionArt && isWide && panel != .artwork,
                           fillsDock: presentation == .dock)
                .task(id: player.current?.artwork) { await paletteModel.load(player.current?.artwork) }
            if !reduceMotion, isWide, player.current != nil {
                SideMotionArt(song: player.current, isPlaying: player.wantsToPlay,
                              beside: panel != .artwork, visible: showsMotionArt) { hasTallArt = $0 }
                    .opacity(showsMotionArt ? 1 : 0)
                    .animation(.smooth(duration: 0.6), value: showsMotionArt)
                    .animation(.smooth(duration: 0.26), value: panel)
            }
            if !reduceMotion, !isWide, !landscape, player.current != nil {
                // Kept while lyrics or the queue are open, paused, so coming back doesn't load it again.
                FullScreenMotionArt(song: player.current, isPlaying: player.wantsToPlay && panel == .artwork) { hasTallArt = $0 }
                    .opacity(showsMotionArt ? 1 : 0)
                    .animation(.smooth(duration: 0.6), value: showsMotionArt)
            }
            if presentation == .dock {
                dockLayout
            } else if landscape {
                landscapeLayout
            } else if isWide {
                wideLayout
            } else {
                tallLayout
            }
        }
        .contentShape(.rect)
        #if os(iOS)
        .simultaneousGesture(dismissPull, isEnabled: presentation == .phone)
        .mask {
            RoundedRectangle(cornerRadius: 38 * fraction, style: .continuous).ignoresSafeArea()
        }
        .scaleEffect(1 - fraction * 0.075, anchor: .top)
        .offset(y: travel)
        .accessibilityAction(.escape) { close() }
        #endif
        // Escape closes the player, in either layout, as it closes a full view anywhere on the Mac.
        .background {
            Button("Close") { close() }
                .keyboardShortcut(.cancelAction)
                .hidden()
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .environment(\.lightClock, clock)
        .environment(\.playerLowPower, lowPower)
        .onChange(of: flowing, initial: true) { _, active in clock.run(active, at: .now) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: player.current == nil) { _, isEmpty in if isEmpty { close() } }
        .onChange(of: app.requestedPanel, initial: true) { _, requested in
            guard let requested else { return }
            app.requestedPanel = nil
            setPanel(requested)
        }
        .playlistPicker(whenOnTop: true)
        .songSharer(whenOnTop: true)
        .spotifyImporter(whenOnTop: true)
    }

    /// On short windows the transport stays visible beside the selected panel.
    private var landscapeLayout: some View {
        HStack(spacing: 32) {
            Group {
                switch panel {
                case .artwork:
                    bigArtwork.overlay { if player.current != nil { floatingArtwork } }
                case .lyrics: LyricsPanel()
                case .queue: QueuePanel()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: size.height < 360 ? 0 : 6) {
                topBar
                Spacer(minLength: 0)
                titleRow
                if case .failed(let message) = player.phase {
                    FailureBanner(message: message) { player.resume() }
                }
                Scrubber()
                TransportControls()
                if size.height >= 390 { VolumeSlider().frame(height: 34) }
                bottomBar
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 6)
    }

    /// The inspector keeps its controls anchored, including when the queue opens.
    private var dockLayout: some View {
        VStack(spacing: compact ? 4 : 12) {
            topBar
            switch panel {
            case .artwork:
                bigArtwork
                    .frame(maxHeight: .infinity)
                titleRow
                if size.height >= 850, let next = player.upcoming.first {
                    Button { setPanel(.queue) } label: {
                        HStack(spacing: 10) {
                            ArtworkView(artwork: next.song.artwork, size: 42, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Up Next").font(.caption).opacity(0.75)
                                Text(next.song.title).font(.subheadline.bold()).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "list.bullet")
                        }
                        .padding(10)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
                    }
                    .buttonStyle(MusicPress())
                }
            case .lyrics:
                compactHeader
                LyricsPanel()
            case .queue:
                compactHeader
                QueuePanel()
            }
            if case .failed(let message) = player.phase {
                FailureBanner(message: message) { player.resume() }
            }
            VStack(spacing: compact ? 4 : 10) {
                Scrubber()
                TransportControls()
                if size.height >= 600 { VolumeSlider().frame(height: 34) }
                bottomBar
            }
            .padding(.top, compact ? 2 : 8)
            .padding(.bottom, compact ? 4 : 12)
        }
        .padding(.horizontal, min(28, max(18, size.width * 0.058)))
        .padding(.bottom, 12)
        .overlay { if player.current != nil { floatingArtwork } }
    }

    /// The phone's player: one column, the cover giving way to lyrics or the queue.
    private var tallLayout: some View {
            VStack(spacing: 0) {
                topBar
                switch panel {
                case .artwork:
                    bigArtwork
                        .padding(.vertical, compact ? 6 : 14)
                    titleRow
                case .lyrics:
                    compactHeader
                    LyricsPanel()
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                case .queue:
                    compactHeader
                    QueuePanel()
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                if case .failed(let message) = player.phase {
                    FailureBanner(message: message) { player.resume() }
                        .padding(.top, 12)
                }
                Scrubber()
                    .padding(.top, compact ? 6 : 18)
                TransportControls()
                    .padding(.vertical, compact ? 4 : 14)
                if (panel == .artwork && size.height >= 610) || size.height >= 790 {
                    VolumeSlider().frame(height: 34)
                }
                bottomBar
                    .padding(.vertical, compact ? 1 : 5)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, compact ? 2 : 12)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 560)
            .padding(.bottom, 8)
            .overlay {
                if player.current != nil { floatingArtwork }
            }
    }

    /// The wide player: the cover and controls hold the left, and lyrics or the queue open
    /// beside them instead of over the cover, as Music does on the Mac and iPad.
    private var wideLayout: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, 28)
                // Above the art, which reaches up behind it.
                .zIndex(1)
            HStack(spacing: size.width < 940 ? 32 : 60) {
                VStack(spacing: 0) {
                    Spacer(minLength: 16)
                    bigArtwork
                    Spacer(minLength: 20)
                    titleRow
                    if case .failed(let message) = player.phase {
                        FailureBanner(message: message) { player.resume() }
                            .padding(.top, 12)
                    }
                    Scrubber()
                        .padding(.top, 16)
                    TransportControls()
                        .padding(.vertical, 12)
                    VolumeSlider()
                        .frame(height: 34)
                    bottomBar
                        .padding(.top, 10)
                    Spacer(minLength: 16)
                }
                .frame(maxWidth: 440)
                .overlay {
                    if player.current != nil { floatingArtwork }
                }
                // Over the art's middle: the art starts at the window's edge, the row 48 points in.
                .frame(width: showsMotionArt && panel != .artwork ? min(size.width * 0.48, max(320, sideArtWidth - 48)) : nil)
                if panel != .artwork {
                    Group {
                        if panel == .lyrics { LyricsPanel() } else { QueuePanel() }
                    }
                    .frame(maxWidth: 620, maxHeight: .infinity)
                    .padding(.vertical, 16)
                    .transition(.opacity.combined(with: .offset(x: 40)))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, size.width < 940 ? 28 : 48)
            .padding(.bottom, 16)
        }
    }

    #if os(iOS)
    private func canPull(from start: CGPoint) -> Bool {
        if panel != .artwork { return start.y < 104 }
        if landscape { return start.x < size.width * 0.48 || start.y < 80 }
        return start.y < max(100, size.height - 275)
    }

    private var dismissPull: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($pull) { value, state, transaction in
                guard canPull(from: value.startLocation) else { return }
                transaction.animation = nil
                state.update(x: value.translation.width, y: value.translation.height)
            }
            .onEnded { value in
                guard canPull(from: value.startLocation) else { return }
                var final = pull
                final.update(x: value.translation.width, y: value.translation.height)
                guard final.shouldClose(height: size.height, projected: value.predictedEndTranslation.height) else { return }
                released = final.distance
                close()
            }
    }

    private var skipDrag: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { value in
            let delta = value.translation
            guard pull.axis != .down, panel == .artwork, abs(delta.width) > 68,
                  abs(delta.width) > abs(delta.height) * 1.5 else { return }
            if delta.width < 0 { player.next() } else { player.previous() }
        }
    }
    #endif

    /// Presented, it dismisses; on the Mac, where it is a layer of the window, the window closes it.
    private func close() {
        if let closeNowPlaying { closeNowPlaying() } else { dismiss() }
    }

    /// The song was asked for and no sound has come yet.
    private var isLoadingSong: Bool { player.isBuffering && player.phase == .loading }

    @ViewBuilder
    private func headerIcon(_ symbol: String) -> some View {
        let icon = Image(systemName: symbol)
            .font(.scaled(.title3).weight(.semibold))
            .frame(width: 44, height: 44)
        if presentation == .dock {
            icon.background(.white.opacity(0.08), in: .circle)
        } else {
            icon.glassEffect(.regular.interactive(), in: .circle)
        }
    }

    private var topBar: some View {
        HStack {
            if Platform.isMac {
                // A page on the Mac: the toolbar's back button and Esc close it.
                Color.clear.frame(width: 44, height: 44)
            } else {
                Button { close() } label: {
                    headerIcon(presentation == .dock ? "sidebar.right" : "chevron.down")
                }
                .buttonStyle(MusicPress())
                .accessibilityLabel("Close")
            }
            Spacer()
            if app.sleepTimer.isActive {
                SleepTimerPill()
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else {
                // The phone's grab handle; on the Mac the player closes with its button or Esc.
                if presentation == .dock {
                    Text("Now Playing").font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                } else if !Platform.isMac {
                    Capsule().fill(.white.opacity(0.68)).frame(width: 38 + fraction * 18, height: 5)
                }
            }
            Spacer()
            if let expand {
                Button(action: expand) { headerIcon("arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(MusicPress())
                    .accessibilityLabel("Full Screen")
            }
            if let song = player.current {
                Menu {
                    SongMenuItems(song: song)
                    Section {
                        SleepTimerMenu()
                        if panel == .lyrics { LyricsTimingMenu(songId: song.id) }
                    }
                } label: {
                    headerIcon("ellipsis")
                }
                .buttonStyle(MusicPress())
                .menuIndicator(.hidden)
                .accessibilityLabel("More")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.top, 8)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: app.sleepTimer.isActive)
    }

    /// Where the big cover goes. The cover itself is `floatingArtwork`, drawn once over
    /// the whole screen, so it moves and resizes between here and the compact header
    /// rather than fading out of one and into the other.
    private var bigArtwork: some View {
        GeometryReader { geometry in
            let side = max(0, min(geometry.size.width, geometry.size.height, 440))
            Color.clear
                .frame(width: side, height: side)
                .matchedGeometryEffect(id: "artwork", in: artworkSpace)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxHeight: 440)
    }

    private var floatingArtwork: some View {
        let big = isWide || panel == .artwork
        let radius: CGFloat = big ? 24 : 12
        // The animated cover plays only at full size, as in Music, not in the lyrics and queue header.
        return MixingCovers(artwork: player.current?.artwork, mixing: player.mixing, cornerRadius: radius,
                            animated: big && !reduceMotion && !showsMotionArt ? player.current : nil, isPlaying: player.wantsToPlay,
                            onSquareArt: { hasSquareArt = $0 })
            // While the song loads the cover waits a little small, then settles to full size
            // the moment sound starts. Nothing is drawn over the art itself.
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
            .shadow(color: .black.opacity(big ? (isLoadingSong ? 0.2 : 0.35) : 0.25), radius: big ? 14 : 6, y: big ? 9 : 3)
            // The cover breathes back when paused, like a record lifted off.
            .scaleEffect(big && !reduceMotion ? (player.wantsToPlay ? (isLoadingSong ? 0.93 : 1) : 0.88) : 1)
            .animation(MusicMotion.settle, value: player.wantsToPlay)
            // No bounce: sound arriving is not a gesture with momentum behind it.
            .animation(.smooth(duration: 0.45), value: isLoadingSong)
            .keyframeAnimator(initialValue: CGFloat(1), trigger: player.current?.id) { cover, scale in
                cover.scaleEffect(big && !reduceMotion && player.wantsToPlay ? scale : 1)
            } keyframes: { _ in
                CubicKeyframe(0.958, duration: 0.2)
                CubicKeyframe(1, duration: 0.32)
            }
            .matchedGeometryEffect(id: "artwork", in: artworkSpace, isSource: false)
            // The full-screen loop takes the square cover's place.
            .opacity(showsMotionArt && (isWide || panel == .artwork) ? 0 : 1)
            .animation(.smooth(duration: 0.6), value: showsMotionArt)
            #if os(iOS)
            .simultaneousGesture(skipDrag)
            #endif
            .onTapGesture { if !big { setPanel(.artwork) } }
            .accessibilityHidden(true)
    }

    private var titleRow: some View {
        songLines(title: .title2.bold(), byline: .body)
    }

    /// The byline: one artist opens at a tap, several offer a choice.
    private func artistButton(font: Font) -> some View {
        ArtistLinks(line: player.current?.artistLine ?? "", artists: player.current?.artists ?? [], open: { app.open(.artist($0)) }) {
            MarqueeText(text: player.current?.artistLine ?? "", font: font)
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    /// Title, byline and like button. A new song's lines fade in over the last one's, and
    /// lines too long to fit scroll sideways, as in Music.
    private func songLines(title: Font, byline: Font) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                ZStack(alignment: .leading) {
                    Group {
                        if presentation == .dock && panel == .artwork {
                            Text(player.current?.title ?? "")
                                .font(title).lineLimit(2).minimumScaleFactor(0.9)
                                .multilineTextAlignment(.leading)
                        } else {
                            MarqueeText(text: player.current?.title ?? "", font: title)
                        }
                    }
                        .id(player.current?.title)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 9)),
                                                removal: .opacity.combined(with: .offset(y: -7))))
                }
                .keyframeAnimator(initialValue: Double.zero, trigger: player.current?.id) { text, flash in
                    text.overlay {
                        TitleReflection(color: paletteModel.palette.lights[0], flash: flash)
                            .blendMode(.sourceAtop)
                    }
                    .compositingGroup()
                } keyframes: { _ in
                    CubicKeyframe(reduceMotion ? 0.0 : 0.85, duration: 0.22)
                    CubicKeyframe(0.0, duration: 0.6)
                }
                ZStack(alignment: .leading) {
                    artistButton(font: byline)
                        .id(player.current?.artistLine)
                        .transition(.opacity.combined(with: .offset(y: 7)))
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: player.current?.artistLine)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let song = player.current {
                LikeButton(song: song)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: player.current?.id)
    }

    /// The cover, title and like button in one row, above lyrics or the queue.
    private var compactHeader: some View {
        HStack(spacing: 14) {
            Color.clear
                .frame(width: 64, height: 64)
                .matchedGeometryEffect(id: "artwork", in: artworkSpace)
            songLines(title: .headline, byline: .subheadline)
        }
        .padding(.vertical, size.height < 710 ? 6 : 12)
    }

    /// Lyrics, AirPlay and the queue, as plain symbols like the transport above them, each
    /// centred in the same third of the width as the control above it.
    private var bottomBar: some View {
        HStack(spacing: 0) {
            panelButton(.lyrics, systemImage: "quote.bubble", activeImage: "quote.bubble.fill", label: "Lyrics")
                .frame(maxWidth: .infinity)
            AirPlayButton()
                #if os(macOS)
                // AppKit's route button draws its symbol as large as its view, so the view is the
                // size of the symbols beside it.
                .frame(width: CGFloat(20).scaled, height: CGFloat(20).scaled)
                #endif
                .frame(width: 52, height: 40)
                .frame(maxWidth: .infinity)
            panelButton(.queue, systemImage: "list.bullet", activeImage: "list.bullet", label: "Queue")
                .frame(maxWidth: .infinity)
        }
    }

    /// `activeImage` is spelled out because not every symbol has a filled form; `list.bullet.fill` draws nothing.
    private func panelButton(_ target: Panel, systemImage: String, activeImage: String, label: String) -> some View {
        let active = panel == target
        return Button {
            setPanel(active ? .artwork : target)
        } label: {
            Image(systemName: active ? activeImage : systemImage)
                .font(.scaled(.body).weight(.semibold))
                .frame(width: 52, height: 40)
        }
        .buttonStyle(PlayerToggleStyle(isOn: active))
        .sensoryFeedback(.selection, trigger: active)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// With Reduce Motion the panel changes in place, without the cover travelling across the screen.
    private func setPanel(_ next: Panel) {
        withAnimation(reduceMotion ? nil : MusicMotion.settle) { panel = next }
    }
}

/// Tint only the top of the title glyphs as the background changes.
private struct TitleReflection: View {
    let color: Color
    let flash: Double
    @Environment(\.lightClock) private var clock
    @Environment(\.playerLowPower) private var lowPower

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: clock.paused || lowPower)) { tick in
            let t = clock.flow(at: tick.date)
            let proximity = clock.paused || lowPower ? 0 : max(0, sin(t + 0.22 * sin(1.25 * t)))
            LinearGradient(colors: [color.opacity(min(0.12, 0.11 * proximity + flash * 0.12)), .clear],
                           startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.72))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Two broad pools move independently in window coordinates. Neither light
/// depends on the size or position of the artwork or on the selected panel.
private struct AmbientLight: View {
    let colors: [Color]
    let time: TimeInterval

    var body: some View {
        let x = 0.46 + 0.36 * sin(time)
        let y = 0.40 + 0.29 * cos(time * 0.71)
        let blend = 0.5 + 0.5 * sin(time * 0.85)
        ZStack {
            EllipticalGradient(colors: [colors[0], .clear], center: UnitPoint(x: x, y: y),
                               startRadiusFraction: 0, endRadiusFraction: 0.74)
                .opacity(0.11 + 0.14 * blend)
            EllipticalGradient(colors: [colors[1], colors[2].opacity(0.52), .clear],
                               center: UnitPoint(x: 0.52 + 0.40 * cos(time * 0.76),
                                                 y: 0.56 + 0.32 * sin(time * 1.08)),
                               startRadiusFraction: 0, endRadiusFraction: 0.69)
                .opacity(0.24 - 0.13 * blend)
        }
        .allowsHitTesting(false)
    }
}

/// The cover supplies all nine colours. Only the sampling positions and shade move.
struct MeshBackground: View {
    let palette: Palette
    let subdued: Bool
    let reading: Bool
    let sideVideo: Bool
    var fillsDock = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lightClock) private var clock
    @Environment(\.playerLowPower) private var lowPower

    var body: some View {
        let colors = palette.mesh
        ZStack {
            Color.black
            TimelineView(.animation(minimumInterval: lowPower ? 1.0 / 15 : 1.0 / 30, paused: clock.paused)) { context in
                let t = clock.flow(at: context.date)
                MeshGradient(width: 3, height: 3, points: points(t), colors: colors, smoothsColors: true)
                    .overlay {
                        // Extend the artwork's regional tones beneath the video fade.
                        // The right side stays dark enough for the lyric column.
                        if sideVideo {
                            LinearGradient(colors: [colors[2], colors[5], colors[8]],
                                           startPoint: .top, endPoint: .bottom)
                                .mask {
                                    LinearGradient(stops: [
                                        .init(color: .clear, location: 0.22),
                                        .init(color: .white, location: 0.46 + 0.04 * sin(t)),
                                        .init(color: .clear, location: 0.81)
                                    ], startPoint: .leading, endPoint: .trailing)
                                }
                                .opacity(0.52)
                                .transition(.opacity)
                        }
                    }
                    .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: sideVideo)
                    .overlay {
                        AmbientLight(colors: palette.lights, time: t)
                            .opacity(subdued ? 0.44 : 1)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: subdued)
                    }
                    .overlay {
                        RadialGradient(colors: [.clear, .black.opacity(0.46)],
                                       center: UnitPoint(x: 0.5 + 0.39 * sin(t * 0.34),
                                                         y: 0.4 + 0.32 * cos(t * 0.28)),
                                       startRadius: 0, endRadius: 560)
                    }
            }
            if fillsDock {
                // Carry the cover's edge colours into the title and transport without a second panel.
                LinearGradient(colors: [palette.lights[2].opacity(0.22), .clear,
                                        palette.lights[1].opacity(0.32), colors[7].opacity(0.55)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                LinearGradient(colors: [.black.opacity(0.23), .clear, .black.opacity(reading ? 0.55 : 0.32)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(colors: [.black.opacity(0.18), .clear, .black.opacity(0.58)],
                               startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [.black.opacity(reading ? 0.28 : 0.22),
                                        .black.opacity(reading ? 0.56 : 0.22)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.85), value: palette)
    }

    private func points(_ t: TimeInterval) -> [SIMD2<Float>] {
        let x = Float(sin(t * 0.89)) * 0.16
        let y = Float(cos(t * 0.67)) * 0.15
        let drift = Float(sin(t * 0.54)) * 0.09
        return [
            [0, 0], [0.5 - drift, 0], [1, 0],
            [0, 0.5 + x * 0.5], [0.5 + x, 0.5 + y], [1, 0.5 + drift],
            [0, 1], [0.5 - y * 0.6, 1], [1, 1],
        ]
    }
}

struct LikeButton: View {
    let song: Song
    @Environment(AppModel.self) private var app

    var body: some View {
        let liked = app.prefers(song)
        Button {
            app.togglePreference(song)
        } label: {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.scaled(.title3).weight(.semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: liked)
                // Drawn at the trailing edge of its tap area, so the heart lines up with the
                // end of the progress bar rather than sitting inside it.
                .frame(width: 44, height: 44, alignment: .trailing)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: liked)
        .accessibilityLabel(liked ? "Unlike" : "Like")
    }
}

/// Previous, play/pause and next, each centred in a third of the width, the same thirds
/// the bottom bar uses, so the two rows line up. With skip buttons on (Settings), they sit
/// at either end, smaller, and the row is shared five ways.
struct TransportControls: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @State private var backs = 0
    @State private var forwards = 0
    @State private var rewinds = 0
    @State private var advances = 0

    var body: some View {
        let settings = app.settings
        let interval = settings.skipInterval
        HStack(spacing: 0) {
            if settings.showsSkipButtons {
                skipButton(interval.backSymbol, label: "Back \(interval.rawValue) Seconds", size: 24, taps: rewinds) {
                    rewinds += 1
                    player.skip(by: -interval.seconds)
                }
                .frame(maxWidth: .infinity)
                .disabled(player.phase != .ready)
            }
            skipButton("backward.fill", label: "Previous", taps: backs) {
                backs += 1
                player.previous()
            }
            .frame(maxWidth: .infinity)
            PlayPauseButton(size: 44)
                .frame(maxWidth: .infinity)
            skipButton("forward.fill", label: "Next", taps: forwards) {
                forwards += 1
                player.next()
            }
            .frame(maxWidth: .infinity)
            if settings.showsSkipButtons {
                skipButton(interval.forwardSymbol, label: "Ahead \(interval.rawValue) Seconds", size: 24, taps: advances) {
                    advances += 1
                    player.skip(by: interval.seconds)
                }
                .frame(maxWidth: .infinity)
                .disabled(player.phase != .ready)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: backs + forwards + rewinds + advances)
        .disabled(player.current == nil)
    }

    /// Only the pressed button answers: its own symbol bounces.
    private func skipButton(_ symbol: String, label: String, size: CGFloat = 32, taps: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.scaledSystem(size: size))
                .symbolEffect(.bounce.down, value: taps)
                // Up to 72 wide: five to a row still fits the narrowest iPhone.
                .frame(maxWidth: 72, minHeight: 60)
        }
        .buttonStyle(MusicPress())
        .accessibilityLabel(label)
    }
}

/// Keep the full tap target. The active state is visible without a button plate.
struct PlayerToggleStyle: ButtonStyle {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.primary.opacity(isOn ? 1 : 0.68))
            .overlay(alignment: .bottom) {
                if isOn { Capsule().fill(.primary).frame(width: 13, height: 2) }
            }
            .contentShape(.rect)
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.86 : isOn ? 1.06 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: isOn)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
    }
}

private struct FailureBanner: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(message).font(.scaled(.footnote)).frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry", action: retry).font(.scaled(.footnote).weight(.semibold)).buttonStyle(.glass)
        }
        .padding(12)
        .musicGlass(16)
    }
}

/// Time left on the sleep timer, at the top of Now Playing; a tap changes or ends it.
private struct SleepTimerPill: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Menu {
            SleepTimerMenu()
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Label(app.sleepTimer.label(at: context.date), systemImage: "moon.fill")
                    .font(.scaled(.footnote).weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 12)
                    .frame(height: 30)
            }
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("Sleep timer")
    }
}

/// Shift synced lyrics for the playing song, when they run ahead of or behind the singing.
private struct LyricsTimingMenu: View {
    let songId: String
    @Environment(Library.self) private var library

    var body: some View {
        let offset = library.lyricsOffset(for: songId)
        Menu {
            Button("Show Lyrics Earlier", systemImage: "backward") { library.setLyricsOffset(offset - 0.2, for: songId) }
            Button("Show Lyrics Later", systemImage: "forward") { library.setLyricsOffset(offset + 0.2, for: songId) }
            if offset != 0 {
                Button("Reset Timing", systemImage: "arrow.counterclockwise") { library.setLyricsOffset(0, for: songId) }
            }
        } label: {
            Label(offset == 0 ? "Lyrics Timing" : String(format: "Lyrics Timing (%+.1fs)", offset), systemImage: "timer")
        }
        // The menu stays open between steps, so the listener can nudge and watch the lyrics move.
        #if os(iOS)
        .menuActionDismissBehavior(.disabled)
        #endif
    }
}

extension EnvironmentValues {
    /// Closes Now Playing when it is shown as part of a window rather than presented.
    @Entry var closeNowPlaying: (() -> Void)? = nil
}

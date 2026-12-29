import AVFoundation
import KodaCore
import SwiftUI

extension AppModel {
    var personalPicks: [Song] {
        let suggestions = home.state.value?.quickPicks ?? []
        let pool = online ? suggestions + library.recent + downloads.songs + library.liked : downloads.songs
        return Array(discoveryTaste.ranked(pool.filter { !library.notInterested.hides($0) }).prefix(50))
    }

    func prefers(_ song: Song) -> Bool {
        if let choice = discoveryTaste.choice(for: song) { return choice == .like }
        return library.isLiked(song)
    }

    func togglePreference(_ song: Song) {
        let choice: DiscoveryTaste.Choice = prefers(song) ? .unsure : .like
        discoveryTaste.record(choice, for: song)
    }

    var discoveryTaste: DiscoveryTaste {
        get {
            _ = tasteRevision
            if let cache = tasteCache, cache.profile == roster.activeID { return cache.taste }
            let key = "Eclat.discovery.\(roster.activeID)"
            guard let data = UserDefaults.standard.data(forKey: key),
                  let taste = try? JSONDecoder().decode(DiscoveryTaste.self, from: data) else { return .init() }
            tasteCache = (roster.activeID, taste)
            return taste
        }
        set {
            tasteCache = (roster.activeID, newValue)
            tasteRevision += 1
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "Eclat.discovery.\(roster.activeID)")
        }
    }
}

/// Use the same sampled album colours and motion as the full player.
struct AlbumLight: View {
    let artwork: Artwork?
    var moving = true
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var model = PaletteModel()
    @State private var clock = LightClock()

    var body: some View {
        MeshBackground(palette: model.palette, subdued: false, reading: false, sideVideo: false)
            .environment(\.lightClock, clock)
            .onChange(of: moving && phase == .active && !reduced && !ProcessInfo.processInfo.isLowPowerModeEnabled,
                      initial: true) { _, active in clock.run(active, at: .now) }
            .task(id: artwork) { await model.load(artwork) }
    }
}

struct DiscoveryCard: View {
    let content: HomeModel.Content
    let model: HomeModel
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    private struct Session: Identifiable {
        let id = UUID()
        let songs: [Song]
        let profile: UUID
    }
    @State private var visible = false
    @State private var selection: Session?
    @Environment(\.dynamicTypeSize) private var type
    private var artwork: Artwork? {
        content.quickPicks.first?.artwork ?? model.mix?.songs.first?.artwork ?? app.library.recent.first?.artwork
    }

    var body: some View {
        Button {
            var songs = content.quickPicks + (model.mix?.songs ?? [])
            songs += content.trending + model.forgotten
            songs += app.downloads.songs + app.library.liked + app.library.recent
            let ranked = app.discoveryTaste.ranked(songs.filter { !app.library.notInterested.hides($0) })
            selection = Session(songs: ranked, profile: app.roster.activeID)
        } label: {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
            layout {
                VStack(alignment: .leading, spacing: 10) {
                    Label("DISCOVER", systemImage: "waveform").font(.caption.bold()).tracking(1.3)
                        .foregroundStyle(.white.opacity(0.8))
                    Text("Tune your algorithm").font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    Label("Start listening", systemImage: "play.fill")
                        .font(.footnote.bold())
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let artwork {
                    ArtworkView(artwork: artwork, size: 100, cornerRadius: 19)
                        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.22)) }
                        .shadow(color: .black.opacity(0.35), radius: 14, y: 10)
                        .rotationEffect(.degrees(reduced ? 0 : 6))
                        .accessibilityHidden(true)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 188)
            .foregroundStyle(.white)
            .background {
                AlbumLight(artwork: artwork, moving: visible && selection == nil)
                LinearGradient(colors: [.black.opacity(0.34), .clear], startPoint: .leading, endPoint: .trailing)
            }
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.14)) }
        }
        .accessibilityHint("Preview songs and rate them to tune your recommendations")
        .buttonStyle(MusicPress())
        .onScrollVisibilityChange { visible = $0 }
        .sheet(item: $selection) { session in
            DiscoverySession(songs: session.songs, profile: session.profile).appEnvironment(app)
        }
    }
}

/// Reads the media clock directly. Buffering and pause leave the glow in place.
private struct PreviewPosition: View {
    let player: AVPlayer
    let duration: Double
    let jump: Int
    let running: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { _ in
            let time = player.currentTime().seconds
            let progress = duration > 0 && time.isFinite ? min(1, max(0, time / duration)) : 0
            GeometryReader { proxy in
                let width = max(0, proxy.size.width - 8) * CGFloat(progress)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22)).frame(height: 4)
                    Capsule().fill(.white.opacity(0.88)).frame(width: width + 4, height: 4)
                    Circle().fill(.white).frame(width: 8, height: 8)
                        .shadow(color: .white.opacity(0.8), radius: 4)
                        .keyframeAnimator(initialValue: 0.0, trigger: jump) { dot, amount in
                            dot.overlay {
                                Circle().fill(.white.opacity(reduced ? 0 : amount * 0.78))
                                    .scaleEffect(3.2).blur(radius: 6)
                            }
                        } keyframes: { _ in
                            LinearKeyframe(1.0, duration: 0.09)
                            CubicKeyframe(0.0, duration: 0.36)
                        }
                        .offset(x: width)
                }
                .frame(maxHeight: .infinity)
                .animation(reduced ? nil : .smooth(duration: 0.18), value: progress)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song position")
            .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
        }
        .frame(height: 20)
        .allowsHitTesting(false)
    }
}

/// Two preview players share an asset and stay outside the listening queue and history.
private struct DiscoverySession: View {
    let songs: [Song]
    let profile: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var current: Song?
    @State private var remaining: [Song] = []
    @State private var audio = AVPlayer()
    @State private var standby = AVPlayer()
    @State private var excerptIndex = 0
    @State private var duration = 0.0
    @State private var jump = 0
    @State private var message = ""
    @State private var failed = false
    @State private var started = false
    @State private var paused = false
    @State private var revision = 0
    @State private var viewed = Set<String>()
    @State private var seed: String?
    @State private var loadingRadio = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let song = current {
                    VStack(spacing: 14) {
                        ArtworkView(artwork: song.artwork, size: 320, cornerRadius: 25, fillsFrame: true)
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: 300)
                            .shadow(color: .black.opacity(0.36), radius: 20, y: 12)
                            .padding(.bottom, 12)
                            .id(song.id)
                            .transition(reduced ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
                        Text(song.title).font(.title2.bold())
                        Text(song.artistLine).foregroundStyle(.secondary)
                        PreviewPosition(player: audio, duration: duration, jump: jump,
                                        running: !paused && !failed && phase == .active)
                            .frame(maxWidth: 320)
                        if !message.isEmpty {
                            Text(message).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Button(failed ? "Retry" : paused ? "Resume" : "Pause") {
                            if failed { stop() } else { pausePreview() }
                            paused = failed ? false : !paused
                            revision += 1
                        }
                        .buttonStyle(.glass)
                        HStack {
                            vote(.dislike, "Dislike", "hand.thumbsdown.fill")
                            vote(.unsure, "Unsure", "questionmark")
                            vote(.like, "Like", "heart.fill")
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(18)
                    .frame(maxWidth: 460)
                    .frame(maxWidth: .infinity)
                } else if loadingRadio {
                    ProgressView().padding()
                } else {
                    ContentUnavailableView(songs.isEmpty ? "No suggestions yet" : "All caught up",
                                           systemImage: "waveform", description: Text("Refresh Home to find more music."))
                }
            }
            .background { AlbumLight(artwork: current?.artwork, moving: !paused && !failed) }
            .navigationTitle("Tune your algorithm")
            .toolbar { Button("Done") { stop(); dismiss() } }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .environment(\.colorScheme, .dark)
        .onAppear {
            guard !started else { return }
            started = true
            remaining = songs
            advance()
        }
        .task(id: seed) {
            guard let seed else { return }
            defer { if self.seed == seed { loadingRadio = false } }
            guard let result = try? await app.music.radio(for: seed), !Task.isCancelled,
                  profile == app.roster.activeID else { return }
            let fresh = result.songs.filter { !viewed.contains($0.id) && !app.library.notInterested.hides($0) }
            remaining = app.discoveryTaste.ranked(fresh + remaining)
            if current == nil, !remaining.isEmpty, phase == .active { advance() }
        }
        .task(id: revision) {
            guard !paused, phase == .active, profile == app.roster.activeID, let song = current else { return }
            app.player.pause()
            app.videos.pause()
            await preview(song)
        }
        .onChange(of: phase) { _, value in
            if value != .active { paused = true; pausePreview(); revision += 1 }
            else if current == nil, !remaining.isEmpty { advance() }
        }
        .onChange(of: app.player.wantsToPlay) { _, playing in
            if playing { paused = true; pausePreview(); revision += 1 }
        }
        .onChange(of: app.roster.activeID) { _, _ in stop(); dismiss() }
        .onDisappear { stop() }
        .frame(minWidth: 300, minHeight: 360)
    }

    private func vote(_ choice: DiscoveryTaste.Choice, _ label: String, _ icon: String) -> some View {
        Button {
            guard let current, app.roster.activeID == profile else { return }
            app.discoveryTaste.record(choice, for: current)
            if choice == .like { loadingRadio = true; seed = current.id }
            advance()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(label).font(.caption.bold())
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
        }
        .buttonStyle(MusicPress())
    }

    private func advance() {
        stop()
        paused = false
        failed = false
        excerptIndex = 0
        duration = 0
        remaining = app.discoveryTaste.ranked(remaining)
        let next = remaining.isEmpty ? nil : remaining.removeFirst()
        if let next { viewed.insert(next.id) }
        withAnimation(reduced ? nil : .snappy(duration: 0.25)) { current = next }
        revision += 1
    }

    private func pausePreview() {
        for player in [audio, standby] {
            player.pause()
            player.cancelPendingPrerolls()
            player.currentItem?.cancelPendingSeeks()
        }
    }

    private func stop() {
        pausePreview()
        audio.replaceCurrentItem(with: nil)
        standby.replaceCurrentItem(with: nil)
    }

    private func prepare(_ song: Song) async throws {
        message = "Preparing preview…"
        let stream: ResolvedStream
        if let file = app.downloads.store.previewStream(song.id) { stream = file }
        else { stream = try await app.music.stream(for: song.id) }
        try Task.checkCancellation()
        let asset = AVURLAsset(url: stream.url, options: stream.url.isFileURL ? nil : [AVURLAssetHTTPUserAgentKey: stream.userAgent])
        let measured = try await asset.load(.duration).seconds
        let length = measured.isFinite && measured > 0 ? measured : (stream.duration ?? song.duration ?? 0)
        try Task.checkCancellation()
        let ranges = DiscoveryTaste.excerpts(duration: length)
        guard !ranges.isEmpty else { throw MusicError.network }
        let items = [AVPlayerItem(asset: asset), AVPlayerItem(asset: asset)]
        if let track = try await asset.loadTracks(withMediaType: .audio).first {
            // AVFoundation applies the ramps on the audio clock, independent of render rate.
            let mix = AVMutableAudioMix()
            let params = AVMutableAudioMixInputParameters(track: track)
            for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                let fade = DiscoveryTaste.fadeDuration(for: range)
                let start = CMTime(seconds: range.lowerBound, preferredTimescale: 600)
                let end = CMTime(seconds: range.upperBound, preferredTimescale: 600)
                // Two linear segments approximate an equal-power fade on the media clock.
                let half = CMTime(seconds: fade / 2, preferredTimescale: 600)
                let outMid = CMTimeSubtract(end, half)
                func ramp(_ from: Float, _ to: Float, at time: CMTime) {
                    params.setVolumeRamp(fromStartVolume: from, toEndVolume: to,
                                         timeRange: CMTimeRange(start: time, duration: half))
                }
                ramp(0, 0.707, at: start)
                ramp(0.707, 1, at: CMTimeAdd(start, half))
                ramp(1, 0.707, at: CMTimeSubtract(outMid, half))
                ramp(0.707, 0, at: outMid)
            }
            mix.inputParameters = [params]
            for item in items { item.audioMix = mix }
        }
        try Task.checkCancellation()
        duration = length
        for item in items { item.preferredForwardBufferDuration = 3 }
        audio.replaceCurrentItem(with: items[0])
        standby.replaceCurrentItem(with: items[1])
    }

    private func cue(_ player: AVPlayer, range: Range<Double>) async throws {
        guard let item = player.currentItem else { throw MusicError.network }
        player.pause()
        item.forwardPlaybackEndTime = CMTime(seconds: range.upperBound, preferredTimescale: 600)
        let start = CMTime(seconds: range.lowerBound, preferredTimescale: 600)
        let ready = await player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
        try Task.checkCancellation()
        guard player.currentItem === item, ready, item.status != .failed else { throw MusicError.network }
    }

    private func preview(_ song: Song) async {
        let token = revision
        do {
            failed = false
            let resume = audio.currentItem != nil
            if !resume { try await prepare(song) }
            try Task.checkCancellation()
            let ranges = DiscoveryTaste.excerpts(duration: duration)
            guard !ranges.isEmpty else { throw MusicError.network }
            let first = ranges[excerptIndex % ranges.count]
            if !resume || !first.contains(audio.currentTime().seconds) {
                try await cue(audio, range: first)
                jump += 1
            }
            guard revision == token, !paused else { return }
            message = ""
            audio.playImmediately(atRate: 1)
            while !Task.isCancelled {
                let outgoing = audio
                let incoming = standby
                let range = ranges[excerptIndex % ranges.count]
                let next = (excerptIndex + 1) % ranges.count
                let overlap = min(DiscoveryTaste.fadeDuration(for: range), DiscoveryTaste.fadeDuration(for: ranges[next]))
                let handoff = range.upperBound - overlap
                // Let the previous fade finish before reusing that player.
                if incoming.rate != 0 {
                    try await Task.sleep(for: .milliseconds(400))
                }
                try Task.checkCancellation()
                guard revision == token, !paused else { return }
                try await cue(incoming, range: ranges[next])
                if incoming.status == .readyToPlay, incoming.rate == 0, outgoing.currentTime().seconds < handoff - 0.2 {
                    incoming.preroll(atRate: 1) { _ in }
                }
                let deadline = ContinuousClock.now.advanced(by: .seconds(20))
                while outgoing.currentTime().seconds < handoff {
                    guard outgoing.currentItem?.status != .failed, ContinuousClock.now < deadline else {
                        throw MusicError.network
                    }
                    if outgoing.rate == 0 { outgoing.play() }
                    let remaining = handoff - outgoing.currentTime().seconds
                    try await Task.sleep(for: .milliseconds(remaining > 0.15 ? 50 : 10))
                }
                try Task.checkCancellation()
                guard revision == token, !paused, phase == .active, current?.id == song.id,
                      incoming.currentItem != nil, outgoing.currentItem != nil else { return }
                incoming.cancelPendingPrerolls()
                incoming.playImmediately(atRate: 1)
                audio = incoming
                standby = outgoing
                excerptIndex = next
                jump += 1
            }
        } catch {
            guard !Task.isCancelled, revision == token, !paused else { return }
            stop()
            failed = true
            message = "Preview unavailable. Retry or choose a response."
        }
    }
}

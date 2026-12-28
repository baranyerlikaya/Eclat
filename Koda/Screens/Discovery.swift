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

/// A separate, single-item player keeps excerpts out of the listening queue and history.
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
    @State private var section = 0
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
                        HStack(spacing: 5) {
                            ForEach(0..<3, id: \.self) { index in
                                Capsule().fill(.white.opacity(index == section ? 1 : 0.24))
                                    .frame(width: index == section ? 34 : 14, height: 4)
                            }
                        }
                        .animation(reduced ? nil : .snappy(duration: 0.2), value: section)
                        .accessibilityHidden(true)
                        Text(paused && !failed ? "Paused" : message)
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button(failed ? "Retry" : paused ? "Resume" : "Pause") {
                            stop()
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
            if value != .active { paused = true; stop(); revision += 1 }
            else if current == nil, !remaining.isEmpty { advance() }
        }
        .onChange(of: app.player.wantsToPlay) { _, playing in
            if playing { paused = true; stop(); revision += 1 }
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
        section = 0
        remaining = app.discoveryTaste.ranked(remaining)
        let next = remaining.isEmpty ? nil : remaining.removeFirst()
        if let next { viewed.insert(next.id) }
        withAnimation(reduced ? nil : .snappy(duration: 0.25)) { current = next }
        revision += 1
    }

    private func stop() {
        audio.pause()
        audio.replaceCurrentItem(with: nil)
    }

    private func preview(_ song: Song) async {
        do {
            failed = false
            message = "Preparing preview…"
            let stream: ResolvedStream
            if let file = app.downloads.store.previewStream(song.id) { stream = file }
            else { stream = try await app.music.stream(for: song.id) }
            try Task.checkCancellation()
            let asset = AVURLAsset(url: stream.url, options: stream.url.isFileURL ? nil : [AVURLAssetHTTPUserAgentKey: stream.userAgent])
            let measured = try await asset.load(.duration).seconds
            let duration = stream.duration ?? song.duration ?? measured
            try Task.checkCancellation()
            guard duration.isFinite, duration > 0, duration < 86400 else { throw MusicError.network }
            let item = AVPlayerItem(asset: asset)
            audio.replaceCurrentItem(with: item)
            var round = 0
            while !Task.isCancelled {
                let range = DiscoveryTaste.excerpt(duration: duration, round: round)
                let start = CMTime(seconds: range.lowerBound, preferredTimescale: 600)
                item.forwardPlaybackEndTime = CMTime(seconds: range.upperBound, preferredTimescale: 600)
                let part = ["opening", "middle", "final section"][round % 3]
                guard await audio.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero) else { throw MusicError.network }
                try Task.checkCancellation()
                guard audio.currentItem === item else { return }
                section = round % 3
                message = part.capitalized
                audio.play()
                for _ in 0..<200 {
                    try await Task.sleep(for: .milliseconds(100))
                    guard item.status != .failed else { throw MusicError.network }
                    if audio.currentTime().seconds >= range.upperBound - 0.06 { break }
                }
                audio.pause()
                guard audio.currentTime().seconds >= range.upperBound - 0.2 else { throw MusicError.network }
                round += 1
            }
        } catch {
            guard !Task.isCancelled else { return }
            stop()
            failed = true
            message = "Preview unavailable. Retry or choose a response."
        }
    }
}

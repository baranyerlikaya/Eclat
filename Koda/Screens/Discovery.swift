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

struct DiscoveryCard: View {
    let content: HomeModel.Content
    let model: HomeModel
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    private struct Session: Identifiable {
        let id = UUID()
        let songs: [Song]
        let profile: UUID
    }
    @State private var visible = false
    @State private var selection: Session?

    var body: some View {
        Button {
            var songs = content.quickPicks + (model.mix?.songs ?? [])
            songs += content.trending + model.forgotten
            songs += app.downloads.songs + app.library.liked + app.library.recent
            let ranked = app.discoveryTaste.ranked(songs.filter { !app.library.notInterested.hides($0) })
            selection = Session(songs: ranked, profile: app.roster.activeID)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("ÉCLAT", systemImage: "waveform").font(.caption.bold()).tracking(1.4)
                    Text("Tune your algorithm").font(.title.bold())
                    Text("10s intro · 5s preview\nLike, dislike or stay undecided.").font(.subheadline)
                        .foregroundStyle(.white.opacity(0.88))
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.title3)
                    .frame(width: 46, height: 46).background(.white.opacity(0.22), in: .circle)
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 180)
            .background {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduced || !visible || selection != nil || phase != .active)) { time in
                    let t = reduced ? 0 : time.date.timeIntervalSinceReferenceDate
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.04, green: 0.09, blue: 0.2), Color(red: 0.23, green: 0.45, blue: 0.64)], startPoint: .leading, endPoint: .trailing)
                        ForEach(0..<5, id: \.self) { layer in
                            let angle = t * 0.55 + Double(layer) * 0.65
                            Ellipse().stroke(.cyan.opacity(0.5 - Double(layer) * 0.06), lineWidth: 2)
                                .frame(width: 185, height: 64 + 32 * CGFloat(sin(angle)))
                                .rotationEffect(.degrees(35 * cos(angle)))
                                .offset(x: 35 + 12 * CGFloat(sin(angle)))
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .leading, endPoint: .trailing)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 24, style: .continuous))
        }
        .accessibilityHint("Start a guided music discovery session")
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
    @State private var voice = AVSpeechSynthesizer()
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
                    VStack(spacing: 16) {
                        ArtworkView(artwork: song.artwork, size: 320, cornerRadius: 25, fillsFrame: true)
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: 320)
                            .id(song.id)
                            .transition(reduced ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
                        Text(song.title).font(.title2.bold())
                        Text(song.artistLine).foregroundStyle(.secondary)
                        Text(message).font(.subheadline).frame(minHeight: 52)
                        Button(failed ? "Retry" : paused ? "Resume" : "Pause") {
                            stop()
                            paused = failed ? false : !paused
                            revision += 1
                        }
                        .buttonStyle(.bordered)
                        HStack {
                            vote(.dislike, "Dislike", "hand.thumbsdown.fill")
                            vote(.unsure, "Unsure", "questionmark")
                            vote(.like, "Like", "heart.fill")
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(22)
                    .frame(maxWidth: .infinity)
                } else if loadingRadio {
                    ProgressView().padding()
                } else {
                    ContentUnavailableView(songs.isEmpty ? "No suggestions yet" : "All caught up",
                                           systemImage: "waveform", description: Text("Refresh Home to find more music."))
                }
            }
            .navigationTitle("Tune your algorithm")
            .toolbar { Button("Done") { stop(); dismiss() } }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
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
            .musicGlass(18)
        }
        .buttonStyle(MusicPress())
    }

    private func advance() {
        stop()
        paused = false
        failed = false
        remaining = app.discoveryTaste.ranked(remaining)
        let next = remaining.isEmpty ? nil : remaining.removeFirst()
        if let next { viewed.insert(next.id) }
        withAnimation(reduced ? nil : .snappy(duration: 0.25)) { current = next }
        revision += 1
    }

    private func stop() {
        voice.stopSpeaking(at: .immediate)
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
                let turkish = Locale.preferredLanguages.first?.hasPrefix("tr") == true
                let stamp = String(format: "%d:%02d", Int(range.lowerBound) / 60, Int(range.lowerBound) % 60)
                let album = song.album.map { turkish ? " \($0.title) albümünden." : " From \($0.title)." } ?? ""
                let section = turkish ? ["giriş", "orta", "son"][round % 3] : part
                if turkish {
                    message = "\(song.artistLine), \(song.title).\(album) Şimdi parçanın \(section) bölümünü, \(stamp) noktasından itibaren beş saniye dinleyelim."
                } else {
                    message = "\(song.title) by \(song.artistLine).\(album) Listen to five seconds of the \(part) starting at \(stamp)."
                }
                let intro = AVSpeechUtterance(string: message)
                intro.voice = AVSpeechSynthesisVoice(language: turkish ? "tr-TR" : "en-US")
                intro.rate = 0.46
                voice.speak(intro)
                let deadline = ContinuousClock.now.advanced(by: .seconds(10))
                guard await audio.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero) else { throw MusicError.network }
                try await Task.sleep(until: deadline, clock: .continuous)
                try Task.checkCancellation()
                voice.stopSpeaking(at: .immediate)
                message = "Listening · \(part)"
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

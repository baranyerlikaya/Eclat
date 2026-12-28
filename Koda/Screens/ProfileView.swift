import Charts
import KodaCore
import PhotosUI
import SwiftUI

/// Listening figures worked out from the library's counts.
struct ListeningSummary {
    struct Day: Identifiable {
        let date: Date
        let minutes: Double
        var id: Date { date }
    }

    struct ArtistTotal: Identifiable {
        let name: String
        let ref: ArtistRef?
        let artwork: Artwork?
        let seconds: TimeInterval
        let plays: Int
        var id: String { name }
    }

    let days: [Day]
    let totalSeconds: TimeInterval
    let topSongs: [SongStats]
    let topArtists: [ArtistTotal]
    let totalPlays: Int
    let streak: Int
    let firstPlayed: Date?

    @MainActor
    init(library: Library, days count: Int, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        days = (0..<count).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            return Day(date: date, minutes: library.listening(on: date, calendar: calendar) / 60)
        }
        totalSeconds = days.reduce(0) { $0 + $1.minutes * 60 }
        let stats = Array(library.songStats.values)
        topSongs = stats.sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.plays > $1.plays }
        totalPlays = stats.reduce(0) { $0 + $1.plays }
        firstPlayed = stats.map(\.firstPlayed).min()
        streak = library.streak(asOf: now, calendar: calendar)

        // One entry per lead artist; a song credited to several counts for the first.
        var byArtist: [String: (ref: ArtistRef?, artwork: Artwork?, seconds: TimeInterval, plays: Int)] = [:]
        for stat in stats {
            let ref = stat.song.artists.first
            let name = ref?.name ?? stat.song.artistLine
            guard !name.isEmpty else { continue }
            var entry = byArtist[name] ?? (ref: ref, artwork: stat.song.artwork, seconds: 0, plays: 0)
            entry.seconds += stat.seconds
            entry.plays += stat.plays
            if entry.ref?.id == nil, ref?.id != nil { entry.ref = ref }
            byArtist[name] = entry
        }
        topArtists = byArtist.map { ArtistTotal(name: $0.key, ref: $0.value.ref, artwork: $0.value.artwork, seconds: $0.value.seconds, plays: $0.value.plays) }
            .sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.plays > $1.plays }
    }
}

extension TimeInterval {
    /// "2 hr 5 min", "42 min", "under a minute".
    var listeningText: String {
        let minutes = Int(self / 60)
        if minutes == 0 { return self > 0 ? "Under a minute" : "0 min" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }
}

/// The listener's page: who they are on this phone and what they have been playing.
struct ProfileView: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var editing = false
    @State private var showsSettings = false

    @Environment(Player.self) private var player
    @State private var managing = false
    @State private var month = false
    @State private var artists = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let summary = ListeningSummary(library: library, days: month ? 30 : 7)
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header(summary)
                    Picker("Profile section", selection: $managing) {
                        Text("Listening").tag(false)
                        Text("Profiles").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if managing {
                        ProfilesGrid()
                            .transition(.opacity)
                    } else {
                        if !library.dailyListening.isEmpty || !summary.topSongs.isEmpty {
                            WeekChart(days: summary.days, period: $month)
                                .id(app.roster.activeID)
                                .musicArrival()
                            recap(summary)
                            favorites(summary)
                        } else {
                            ContentUnavailableView("Your listening history", systemImage: "waveform",
                                                   description: Text("Play a song to see your daily listening time here."))
                                .musicGlass(24)
                        }
                    }
                }
                .animation(reduceMotion ? nil : MusicMotion.settle, value: managing)
                .frame(maxWidth: 720)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .musicCanvas()
            .routeDestinations()
            .navigationTitle("Profile")
            .scrollEdgeEffectStyle(.soft, for: .all)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showsSettings = true }
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
                .sharedBackgroundVisibility(.hidden)
            }
            #else
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            #endif
            .sheet(isPresented: $showsSettings) { SettingsView().appEnvironment(app) }
            .sheet(isPresented: $editing) { ProfileEditorView(profileID: app.roster.activeID).appEnvironment(app) }
        }
    }

    private func header(_ summary: ListeningSummary) -> some View {
        let profile = app.roster.active
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 10))
        let art = summary.topSongs.first?.song.artwork ?? library.recent.first?.artwork
        return VStack(spacing: 14) {
            VStack(spacing: 18) {
                Button { editing = true } label: {
                    VStack(spacing: 8) {
                        ProfileAvatar(profile: profile, size: 88)
                            .overlay { Circle().strokeBorder(.white.opacity(0.55), lineWidth: 2) }
                            .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil").font(.footnote.bold())
                                    .frame(width: 30, height: 30)
                                    .glassEffect(.regular.interactive(), in: .circle)
                            }
                        Text(profile.displayName).font(.scaled(.title).bold()).lineLimit(2).minimumScaleFactor(0.8)
                        Text(profile.subtitle).font(.scaled(.subheadline))
                            .foregroundStyle(profile.isExpired ? Color.orange : Color.white.opacity(0.82))
                        if let first = summary.firstPlayed {
                            Text("Listening since \(first.formatted(.dateTime.month(.wide).year()))")
                                .font(.scaled(.caption)).opacity(0.78)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(MusicPress())
                .accessibilityHint("Edit Profile")
                if !managing {
                    layout {
                        metric(summary.streak, "Day streak")
                        NavigationLink(value: Route.history) { metric(summary.totalPlays, "Plays") }
                        metric(library.userPlaylists.count, "Playlists")
                    }
                    .buttonStyle(MusicPress())
                    .glassEffect(.regular, in: .rect(cornerRadius: 22))
                }
            }
            .padding(14).padding(.top, 12)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .background { AlbumLight(artwork: art, moving: !opaque && !editing && !showsSettings) }
            .clipShape(.rect(cornerRadius: 32, style: .continuous))
            if !managing, let favorite = summary.topSongs.first {
                Button { player.play(summary.topSongs.prefix(25).map(\.song)) } label: {
                    HStack(spacing: 14) {
                        ArtworkView(artwork: favorite.song.artwork, size: 62, cornerRadius: 15)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("ON REPEAT").font(.caption2.bold()).tracking(1).foregroundStyle(.secondary)
                            Text(favorite.song.title).font(.headline).lineLimit(2)
                            Text(favorite.song.artistLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "play.fill").frame(width: 42, height: 42)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .padding(10)
                    .musicGlass(24, artwork: favorite.song.artwork)
                }
                .buttonStyle(MusicPress())
                .accessibilityHint("Play your top songs")
            }
        }
    }

    private func metric(_ number: Int, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 4) {
            Text(number.formatted()).font(.scaled(.title2).bold().monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.65).contentTransition(.numericText())
            Text(title).font(.scaled(.caption)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func recap(_ summary: ListeningSummary) -> some View {
        NavigationLink(value: Platform.isMac ? Route.stats : Route.recap(nil)) {
            HStack(spacing: 16) {
                if summary.topSongs.isEmpty {
                    Image(systemName: "waveform").font(.title2)
                } else {
                    ZStack {
                        ForEach(Array(summary.topSongs.prefix(3).enumerated().reversed()), id: \.element.song.id) { index, stat in
                            ArtworkView(artwork: stat.song.artwork, size: 46, cornerRadius: 7)
                                .rotationEffect(.degrees(Double(index) * 9 - 6))
                                .offset(x: CGFloat(index) * 8)
                                .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
                        }
                    }
                    .padding(.trailing, 16)
                }
                Text(Platform.isMac ? "All Listening Stats" : "Your Recap").font(.scaled(.headline))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
            }
            .padding(18)
            .musicGlass(22)
        }
        .buttonStyle(MusicPress())
    }

    @ViewBuilder
    private func favorites(_ summary: ListeningSummary) -> some View {
        if !summary.topSongs.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: "Most played", strapline: "All time")
                if !summary.topArtists.isEmpty {
                    Picker("Most played", selection: $artists) {
                        Text("Songs").tag(false)
                        Text("Artists").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if artists && !summary.topArtists.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 134), spacing: 10)], spacing: 12) {
                        ForEach(Array(summary.topArtists.prefix(10).enumerated()), id: \.element.id) { index, artist in
                            TopArtistCard(rank: index + 1, artist: artist)
                        }
                    }
                } else {
                    TopSongsList(stats: Array(summary.topSongs.prefix(5)))
                        .padding(12)
                        .musicGlass(24)
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: artists)
        }
    }
}

/// A headline number with its label.
struct StatTile: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.scaled(.footnote).weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.scaled(.title2).weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .musicGlass(20)
        .accessibilityElement(children: .combine)
    }
}

/// Minutes per day as bars; tap or drag across to read one.
struct WeekChart: View {
    let days: [ListeningSummary.Day]
    var title = "Last 7 days"
    var period: Binding<Bool>? = nil
    @State private var selected: Date?

    private var shown: ListeningSummary.Day? {
        guard let selected else { return nil }
        return days.first { Calendar.current.isDate($0.date, inSameDayAs: selected) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let period {
                Picker("Listening time", selection: period) {
                    Text("Last 7 days").tag(false)
                    Text("Last 30 days").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.bottom, 8)
                let total = days.reduce(0) { $0 + $1.minutes * 60 }
                Text(((shown.map { $0.minutes * 60 }) ?? total).listeningText)
                    .font(.scaled(.title).bold().monospacedDigit())
                    .contentTransition(.numericText())
                if let shown {
                    Text(shown.date.formatted(.dateTime.weekday(.wide).month().day()))
                        .font(.scaled(.subheadline)).foregroundStyle(.secondary)
                } else {
                    Text("Average \((total / Double(max(days.count, 1))).listeningText) a day")
                        .font(.scaled(.subheadline)).foregroundStyle(.secondary)
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.scaled(.headline))
                    Spacer()
                    if let shown {
                        Text("\(shown.date.formatted(.dateTime.weekday(.wide))) · \((shown.minutes * 60).listeningText)")
                            .font(.scaled(.subheadline).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .transition(.opacity)
                    } else {
                        Text("Average \((days.reduce(0) { $0 + $1.minutes } * 60 / Double(max(days.count, 1))).listeningText) a day")
                            .font(.scaled(.subheadline))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Chart(days) { day in
                BarMark(x: .value("Day", day.date, unit: .day), y: .value("Minutes", day.minutes), width: .ratio(0.55))
                    .cornerRadius(4)
                    .foregroundStyle(Color.primary.opacity(shown == nil || shown?.id == day.id ? 1 : 0.35))
            }
            .chartXSelection(value: $selected)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.25))
                    AxisValueLabel {
                        if let minutes = value.as(Double.self) { Text("\(Int(minutes))m") }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: days.count > 10 ? 7 : 1)) { _ in
                    AxisValueLabel(format: days.count > 10 ? Date.FormatStyle.dateTime.day().month(.abbreviated) : Date.FormatStyle.dateTime.weekday(.narrow), centered: true)
                }
            }
            .frame(height: 160)
            .animation(.easeOut(duration: 0.2), value: selected)
            .accessibilityLabel(period == nil ? title : (days.count == 7 ? "Last 7 days" : "Last 30 days"))
            .onChange(of: days.count) { _, _ in selected = nil }
        }
        .padding(16)
        .musicGlass(24)
    }
}

/// Ranked songs with how much they were played; a tap plays from that song on.
struct TopSongsList: View {
    let stats: [SongStats]
    @Environment(Player.self) private var player

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.element.song.id) { index, stat in
                HStack(spacing: 8) {
                    Text("\(index + 1)")
                        .font(.scaled(.footnote).weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 18)
                    SongRow(song: stat.song, subtitle: "\(stat.song.artistLine) · \(stat.plays == 1 ? "1 play" : "\(stat.plays) plays")") {
                        player.play(stats.map(\.song), startAt: index)
                    }
                }
            }
        }
    }
}

private struct TopArtistCard: View {
    let rank: Int
    let artist: ListeningSummary.ArtistTotal
    var body: some View {
        NavigationLink(value: artist.ref?.id.map { Route.artist(ArtistSummary(id: $0, name: artist.name)) }) {
            VStack(spacing: 8) {
                ArtworkView(artwork: artist.artwork, size: 96, circle: true)
                    .overlay(alignment: .topLeading) {
                        Text("\(rank)")
                            .font(.scaled(.caption).weight(.bold).monospacedDigit())
                            .frame(width: 26, height: 26)
                            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    }
                VStack(spacing: 1) {
                    Text(artist.name).font(.scaled(.subheadline).weight(.medium)).lineLimit(1)
                    Text(artist.seconds.listeningText).font(.scaled(.caption)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 110)
            .padding(12)
            .musicGlass(22)
            .contentShape(.rect)
        }
        .buttonStyle(MusicPress())
        .disabled(artist.ref?.id == nil)
    }
}

/// Every listening figure, over a week, a month or all of it.
struct StatsView: View {
    enum Span: String, CaseIterable, Identifiable {
        case week = "Week", month = "Month", year = "Year"
        var id: Self { self }
        var days: Int {
            switch self {
            case .week: 7
            case .month: 30
            case .year: 365
            }
        }
    }

    @Environment(Library.self) private var library
    @State private var range: Span = .week
    @State private var confirmReset = false
    /// The Mac page's width: a narrow window stacks what a wide one puts side by side.
    @State private var width: CGFloat = 900

    var body: some View {
        if Platform.isMac { macBody } else { phoneBody }
    }

    /// The Mac's stats as a dashboard: totals and the chart across the top, then top songs and
    /// top artists side by side.
    private var macBody: some View {
        let summary = ListeningSummary(library: library, days: range.days)
        return MacPage(spacing: 28) {
            MacPageTitle(title: "Listening Stats", subtitle: "Library") {
                Picker("Range", selection: $range) {
                    ForEach(Span.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                if !library.songStats.isEmpty {
                    Button("Reset…", role: .destructive) { confirmReset = true }
                        .buttonStyle(.glass)
                }
            }
            if summary.topSongs.isEmpty {
                ContentUnavailableView("No Listening Yet", systemImage: "chart.bar",
                                       description: Text("Your stats fill in as you play music."))
                    .frame(maxWidth: .infinity, minHeight: 360)
            } else {
                // Narrow, the tiles sit side by side over the chart, and the artists go under the songs.
                let narrow = width < 640
                let stacked = width < 760
                let top = narrow ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                let tiles = narrow ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
                let lists = stacked
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 28))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 40))
                top {
                    tiles {
                        StatTile(title: "Listened", value: summary.totalSeconds.listeningText, systemImage: "headphones")
                        StatTile(title: "Day streak", value: summary.streak == 1 ? "1 day" : "\(summary.streak) days", systemImage: "flame.fill")
                    }
                    .frame(width: narrow ? nil : 240)
                    if range != .year {
                        WeekChart(days: summary.days, title: range == .week ? "Last 7 days" : "Last 30 days")
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, MacMetrics.gutter)
                lists {
                    VStack(alignment: .leading, spacing: 8) {
                        MacSectionTitle(title: "Top songs", subtitle: "All time")
                        TopSongsList(stats: Array(summary.topSongs.prefix(25)))
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(16)
                    .musicGlass(22)
                    if !summary.topArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            MacSectionTitle(title: "Top artists", subtitle: "All time")
                            ForEach(Array(summary.topArtists.prefix(10).enumerated()), id: \.element.id) { index, artist in
                                HStack(spacing: 12) {
                                    Text("\(index + 1)")
                                        .font(.scaled(.callout).monospacedDigit().weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24)
                                    ArtworkView(artwork: artist.artwork, size: 40, circle: true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(artist.name).font(.scaled(.callout).weight(.medium)).lineLimit(1)
                                        Text("\(artist.seconds.listeningText) · \(artist.plays == 1 ? "1 play" : "\(artist.plays) plays")")
                                            .font(.scaled(.subheadline)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 3)
                            }
                        }
                        .padding(16)
                        .musicGlass(22)
                        .frame(width: stacked ? nil : 340, alignment: .topLeading)
                        .frame(maxWidth: stacked ? .infinity : nil, alignment: .topLeading)
                    }
                }
                .padding(.horizontal, MacMetrics.gutter)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(.easeInOut(duration: 0.25), value: range)
        .navigationTitle("Listening Stats")
        .confirmationDialog("Reset your listening stats?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Stats", role: .destructive) { library.clearStats() }
        } message: {
            Text("Play counts and listening time start over. Liked songs and history stay.")
        }
    }

    private var phoneBody: some View {
        let summary = ListeningSummary(library: library, days: range.days)
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Picker("Range", selection: $range) {
                    ForEach(Span.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    StatTile(title: "Listened", value: summary.totalSeconds.listeningText, systemImage: "headphones")
                    StatTile(title: "Day streak", value: summary.streak == 1 ? "1 day" : "\(summary.streak) days", systemImage: "flame.fill")
                }
                .padding(.horizontal, 20)

                if range != .year {
                    WeekChart(days: summary.days, title: range == .week ? "Last 7 days" : "Last 30 days")
                        .padding(.horizontal, 20)
                }

                if !summary.topSongs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Top songs · all time")
                        TopSongsList(stats: Array(summary.topSongs.prefix(25)))
                    }
                    .padding(16)
                    .musicGlass(22)
                    .padding(.horizontal, 20)
                }
                if !summary.topArtists.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Top artists · all time")
                        ForEach(Array(summary.topArtists.prefix(10).enumerated()), id: \.element.id) { index, artist in
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.scaled(.body).monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24)
                                ArtworkView(artwork: artist.artwork, size: 44, circle: true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(artist.name).font(.scaled(.body)).lineLimit(1)
                                    Text("\(artist.seconds.listeningText) · \(artist.plays == 1 ? "1 play" : "\(artist.plays) plays")")
                                        .font(.scaled(.subheadline)).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(16)
                    .musicGlass(22)
                    .padding(.horizontal, 20)
                }
                if summary.topSongs.isEmpty {
                    ContentUnavailableView("No Listening Yet", systemImage: "chart.bar",
                                           description: Text("Your stats fill in as you play music."))
                }
            }
            .padding(.vertical, 12)
            .animation(.easeInOut(duration: 0.25), value: range)
        }
        .navigationTitle("Listening Stats")
        .toolbar {
            if !library.songStats.isEmpty {
                Menu("More", systemImage: "ellipsis") {
                    Button("Reset Stats", systemImage: "arrow.counterclockwise", role: .destructive) { confirmReset = true }
                }
            }
        }
        .confirmationDialog("Reset your listening stats?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Stats", role: .destructive) { library.clearStats() }
        } message: {
            Text("Play counts and listening time start over. Liked songs and history stay.")
        }
    }
}

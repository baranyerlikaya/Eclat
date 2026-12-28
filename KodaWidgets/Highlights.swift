import AppIntents
import SwiftUI
import WidgetKit

struct Highlights: WidgetBundle {
    var body: some Widget {
        UpNextWidget()
        ReplayWidget()
        StreakWidget()
        TopArtistWidget()
    }
}

struct UpNextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NowPlayingSnapshot.queueKind, provider: NowPlayingProvider(recordsPlaybackRead: false)) { entry in
            VStack(alignment: .leading, spacing: 8) {
                WidgetEyebrow(title: "Up Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                if let songs = entry.snapshot?.upNext, !songs.isEmpty {
                    ForEach(Array(songs.prefix(3).enumerated()), id: \.offset) { _, song in
                        HStack(spacing: 10) {
                            WidgetCover(name: song.cover, radius: 6).frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(song.title).font(.caption.bold())
                                Text(song.artist).font(.caption2).opacity(0.8)
                            }
                            .lineLimit(1)
                        }
                    }
                } else {
                    Text("Your queue is empty").font(.headline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .containerBackground(for: .widget) { CoverBackground(colors: entry.snapshot?.colors) }
        }
        .configurationDisplayName("Up Next")
        .description("The next three songs in your queue.")
        .supportedFamilies([.systemMedium])
    }
}

struct ReplayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ListeningSnapshot.replayKind, provider: RecentlyPlayedProvider()) { entry in
            if let song = entry.snapshot?.recent.first {
                Button(intent: PlayRecentSongIntent(songId: song.id)) {
                    VStack(alignment: .leading, spacing: 5) {
                        WidgetCover(name: song.cover, radius: 10)
                        Label(song.title, systemImage: "arrow.counterclockwise").font(.caption.bold())
                        Text(song.artist).font(.caption2).opacity(0.8)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .containerBackground(for: .widget) { CoverBackground(colors: entry.snapshot?.recentColors) }
            } else {
                Text("Play a song to see it here").foregroundStyle(.white)
                    .containerBackground(for: .widget) { KodaBackground() }
            }
        }
        .configurationDisplayName("Replay")
        .description("Tap to replay your most recent song.")
        .supportedFamilies([.systemSmall])
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ListeningSnapshot.streakKind, provider: ListeningProvider()) { entry in
            let days = entry.snapshot?.streak(asOf: entry.date) ?? 0
            VStack(alignment: .leading) {
                WidgetEyebrow(title: "Streak", systemImage: "flame.fill")
                Spacer(minLength: 4)
                Text(days, format: .number)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.kodaLime)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(days == 1 ? "day" : "days").font(.headline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .containerBackground(for: .widget) { KodaBackground() }
        }
        .configurationDisplayName("Listening Streak")
        .description("Your consecutive days of listening.")
        .supportedFamilies([.systemSmall])
    }
}

struct TopArtistWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ListeningSnapshot.artistKind, provider: ListeningProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                WidgetEyebrow(title: "Top Artist", systemImage: "music.mic")
                Spacer(minLength: 4)
                Text(entry.snapshot?.topArtist ?? "No plays yet").font(.title3.bold()).lineLimit(2).minimumScaleFactor(0.75)
                let plays = entry.snapshot?.topArtistPlays ?? 0
                Text(plays == 1 ? "1 play this week" : "\(plays) plays this week").font(.caption).opacity(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .containerBackground(for: .widget) { KodaBackground() }
        }
        .configurationDisplayName("Top Artist")
        .description("Your most played artist over the past seven days.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

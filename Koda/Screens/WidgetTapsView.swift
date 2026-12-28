#if os(iOS)
import SwiftUI
import UIKit

/// Settings → Widget Taps: what each side of a widget or Control Center tap saw, newest first,
/// to find out where taps go on the iOS versions where the buttons do nothing (issue #10).
struct WidgetTapsView: View {
    @State private var entries: [WidgetTaps.Entry] = []
    @Environment(AppModel.self) private var app
    @State private var hasFolder = SharedContainer.directory != nil
    @State private var snapshot: NowPlayingSnapshot?
    @State private var receipt: PlaybackRead?
    @State private var requested = false

    var body: some View {
        Form {
            Section("Widget data") {
                Button("Refresh Widgets", systemImage: "arrow.clockwise") {
                    app.refreshWidgets()
                    requested = true
                    hasFolder = SharedContainer.directory != nil
                }
                if let snapshot {
                    LabeledContent("Published song", value: snapshot.song.title)
                    let published = snapshot.date
                    LabeledContent("Last playback update", value: published.formatted(date: .abbreviated, time: .standard))
                }
                if let receipt {
                    LabeledContent("Widget read", value: receipt.readAt.formatted(date: .abbreviated, time: .standard))
                    if let snapshot {
                        Text(receipt.snapshotDate == snapshot.date && receipt.songID == snapshot.song.id
                             ? "The provider read the current playback update."
                             : "Waiting for the provider to read the latest update.")
                            .font(.footnote)
                    }
                } else if hasFolder {
                    Text("No playback read confirmed yet. Add Now Playing or Quick Play to your Home Screen.")
                        .font(.footnote)
                }
                if requested && hasFolder { Text("Refresh requested. iOS schedules the update.").font(.footnote) }
            }
            if !hasFolder {
                Section {
                    Text("Shared storage unavailable. Unlock your device and retry. If this continues, check that Éclat and its widget extension were signed with the same App Group.")
                }
            } else if entries.isEmpty {
                Section {
                    Text("No taps yet. Tap a widget button, then come back here.")
                }
            } else {
                Section {
                    ForEach(entries.reversed()) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.action.title)
                            Text(detail(entry)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("Seen by the widget means iOS ran the widget's copy of the button. Run by the app means the tap reached Eclat, as it should. A tap only the widget saw is handed to Eclat while it's running.")
                }
                Section {
                    ShareLink(item: report) {
                        Label("Share Taps", systemImage: "square.and.arrow.up")
                    }
                    Button("Clear", role: .destructive) {
                        WidgetTaps.clearTrace()
                        entries = []
                    }
                }
            }
        }
        .navigationTitle("Widgets")
        // Both the app and the widget write the trace, so read it again while it's open.
        .task {
            while !Task.isCancelled {
                hasFolder = SharedContainer.directory != nil
                snapshot = NowPlayingSnapshot.load()
                receipt = PlaybackRead.load()
                entries = WidgetTaps.trace()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func detail(_ entry: WidgetTaps.Entry) -> String {
        let side = switch entry.side {
        case .widget: "Seen by the widget"
        case .app: "Run by the app"
        case .handedOver: "Handed over to the app"
        }
        return [entry.at.formatted(date: .omitted, time: .standard), side, entry.note].compactMap(\.self).joined(separator: " · ")
    }

    /// Plain text for an issue report: the iOS version, then one line a tap, oldest first.
    private var report: String {
        let lines = entries.map { "\($0.at.formatted(.iso8601)) \($0.side.rawValue) \($0.action.rawValue)\($0.note.map { " (\($0))" } ?? "")" }
        return (["iOS \(UIDevice.current.systemVersion)"] + lines).joined(separator: "\n")
    }
}
#endif

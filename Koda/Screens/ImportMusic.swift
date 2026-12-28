import SwiftUI
import UniformTypeIdentifiers
import KodaCore

nonisolated private struct ImportGuide: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    init() {}
    init(configuration: ReadConfiguration) throws {}
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(MusicImport.template.utf8))
    }
}

struct ImportMusicButton: View {
    @Environment(AppModel.self) private var app
    @State private var open = false
    var body: some View {
        Button("Import Music", systemImage: "square.and.arrow.down") { open = true }
            .sheet(isPresented: $open) {
                MusicImporter(profile: app.roster.activeID).appEnvironment(app)
            }
    }
}

private struct MusicImporter: View {
    struct Match: Identifiable {
        let id = UUID()
        let track: MusicImport.Track
        let song: Song?
    }
    struct Batch: Identifiable {
        let id = UUID()
        let name: String
        var matches: [Match] = []
    }
    let profile: UUID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var exporting = false
    @State private var picking = false
    @State private var source: URL?
    @State private var batches: [Batch] = []
    @State private var excluded = Set<UUID>()
    @State private var status = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Transfer playlists and songs") {
                    Text("Give the text template and a track list to your preferred AI. Remove private details first. Choose its JSON file here, then review matches. Songs without IDs are searched on YouTube Music.")
                    Button("Save text template") { exporting = true }
                    Button("Choose JSON file") { picking = true }.disabled(busy)
                }
                if busy { ProgressView() }
                if !status.isEmpty { Text(status) }
                ForEach(batches) { batch in
                    Section(batch.name) {
                        ForEach(batch.matches) { match in
                            if let song = match.song {
                                Toggle(isOn: Binding(get: { !excluded.contains(match.id) }, set: { keep in
                                    if keep { excluded.remove(match.id) } else { excluded.insert(match.id) }
                                })) {
                                    Text(song.title + " · " + song.artistLine)
                                    Text(match.track.videoId == nil ? "Search result for " + match.track.title + " · " + match.track.artist : "ID from file")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } else {
                                Text("Not found · " + match.track.title + " · " + match.track.artist).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Import Music")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create playlists") { save() }
                        .disabled(busy || !batches.contains { $0.matches.contains { $0.song != nil && !excluded.contains($0.id) } })
                }
            }
            .fileExporter(isPresented: $exporting, document: ImportGuide(), contentType: .plainText,
                          defaultFilename: "Eclat-Music-Template.txt") { result in
                if case .failure = result { status = "Could not save template." }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText]) { result in
                if case .success(let url) = result { source = url }
            }
            .task(id: source) {
                guard let source else { return }
                await load(source)
                self.source = nil
            }
            .onChange(of: app.roster.activeID) { _, _ in dismiss() }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 450)
        #endif
    }

    private func load(_ url: URL) async {
        busy = true
        defer { busy = false }
        batches = []
        excluded = []
        status = "Reading file…"
        do {
            let lists = try await Task.detached {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                return try MusicImport.read(file.read(upToCount: 2097153) ?? Data())
            }.value
            let total = lists.reduce(0) { $0 + $1.songs.count }
            var count = 0
            var cache: [MusicImport.Track: Song] = [:]
            var results: [Batch] = []
            for list in lists {
                var batch = Batch(name: list.name)
                for track in list.songs {
                    guard !Task.isCancelled, profile == app.roster.activeID else { return }
                    count += 1
                    status = "Matching \(count) of \(total)…"
                    var result = cache[track]
                    if let id = track.videoId {
                        result = Song(id: id, title: track.title, artistLine: track.artist)
                    } else if result == nil {
                        result = try? await app.music.search(track.title + " " + track.artist, filter: .songs).songs.first
                        cache[track] = result
                    }
                    batch.matches.append(Match(track: track, song: result))
                }
                results.append(batch)
            }
            batches = results
            status = "Check search results. Only selected songs are added to new local playlists. Existing playlists stay unchanged."
        } catch {
            status = "Check the file against the v1 template. Use UTF-8 JSON up to 2 MiB."
        }
    }

    private func save() {
        guard profile == app.roster.activeID else { return }
        for batch in batches {
            var seen = Set<String>()
            let songs = batch.matches.filter { !excluded.contains($0.id) }.compactMap(\.song).filter { seen.insert($0.id).inserted }
            if !songs.isEmpty {
                var name = batch.name
                var suffix = 1
                while app.library.userPlaylists.contains(where: { $0.name == name }) {
                    suffix += 1
                    name = batch.name + " (\(suffix))"
                }
                _ = app.library.createPlaylist(named: name, songs: songs)
            }
        }
        dismiss()
    }
}

import CryptoKit
import Security
import KodaCore
import SwiftUI
import UniformTypeIdentifiers

/// A manual transfer, with a fresh key per file and no account credentials or history.
nonisolated private struct TransferFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    static let limit = 32 * 1024 * 1024
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

nonisolated private struct TransferLibrary: Codable, Sendable, Equatable {
    let version: Int
    let liked: [Song]
    let albums: [AlbumSummary]
    let artists: [ArtistSummary]
    let saved: [PlaylistSummary]
    let lists: [UserPlaylist]
    var extras: RelayExtras? = nil

    static let context = Data("Eclat/library/v1".utf8)

    func seal() throws -> (Data, String) {
        let key = SymmetricKey(size: .bits256)
        let sealed = try AES.GCM.seal(JSONEncoder().encode(self), using: key, authenticating: Self.context)
        guard let bytes = sealed.combined, bytes.count <= TransferFile.limit else { throw CocoaError(.fileReadTooLarge) }
        return (bytes, key.withUnsafeBytes { Data($0).base64EncodedString() })
    }

    static func open(_ data: Data, code: String) throws -> Self {
        guard let key = Data(base64Encoded: code.trimmingCharacters(in: .whitespacesAndNewlines)), key.count == 32 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: key), authenticating: context)
        let item = try JSONDecoder().decode(Self.self, from: plain)
        guard item.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return item
    }

    static func read(_ url: URL) throws -> Data {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let bytes = try file.read(upToCount: TransferFile.limit + 1),
              bytes.count <= TransferFile.limit else { throw CocoaError(.fileReadTooLarge) }
        return bytes
    }
}

struct EclatTransfer: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var exporting = false
    @State private var pendingKey = ""
    @State private var importing = false
    @State private var scanning = false
    @State private var busy = false
    @State private var document: TransferFile?
    @State private var key = ""
    @State private var code = ""
    @State private var incoming: Data?
    @State private var preview: TransferLibrary?
    @State private var message = ""
    @State private var reveal = false
    private let prefix = "eclat-transfer-v1:"

    var body: some View {
        Form {
            AutomaticTransfer()
            Section {
                Text("Move likes, saved albums, artists and playlists between your devices. Use this for a one-time copy. History, passwords, cover photos and downloads stay here.")
                Button("Save encrypted file", systemImage: "lock.doc") { export() }
                    .disabled(busy || !key.isEmpty)
                if !key.isEmpty && !exporting {
                    Button(reveal ? "Hide transfer key" : "Show transfer key") { reveal.toggle() }
                    if reveal {
                        TransferQR(value: prefix + key)
                        Text(key).font(.footnote.monospaced()).textSelection(.enabled)
                        Text("Scan on the receiving device or send the key separately. Anyone with both can read the file. Keep the key until the import finishes.")
                    }
                    Button("Clear transfer key", role: .destructive) { key = ""; reveal = false }
                }
            } header: { Text("Manual transfer") } footer: {
                Text("Send the file via AirDrop or Files. The key is only available while this page stays open.")
            }
            Section("Receive on this device") {
                Button("Choose encrypted file", systemImage: "doc") { importing = true }
                    .disabled(busy)
                if incoming != nil {
                    SecureField("Transfer key", text: $code)
                    #if os(iOS)
                    if PairingScanner.isAvailable {
                        Button("Scan key", systemImage: "qrcode.viewfinder") { scanning = true }
                    }
                    #endif
                    Button("Preview import") { unlock() }.disabled(code.isEmpty || busy)
                }
                if busy { ProgressView() }
                if !message.isEmpty { Text(message) }
            }
            if let preview {
                Section("Import into \(app.roster.active.displayName)") {
                    Text("\(preview.liked.count) likes · \(preview.albums.count) albums · \(preview.artists.count) artists · \(preview.saved.count + preview.lists.count) playlists")
                    Text("Only missing items are added. Matching personal playlists keep their name, order and songs. Missing tracks are appended.")
                    Button("Merge into library") {
                        app.library.mergeTransfer(liked: preview.liked, albums: preview.albums, artists: preview.artists,
                                                  playlists: preview.saved, lists: preview.lists)
                        self.preview = nil
                        message = "Merged into " + app.roster.active.displayName
                    }
                    Button("Cancel", role: .cancel) { self.preview = nil }
                }
            }
        }
        .formStyle(.grouped)
        .musicCanvas()
        .onChange(of: phase) { _, state in
            if state != .active { reveal = false }
        }
        .navigationTitle("iCloud Drive")
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            NavigationStack {
                PairingScanner(prefix: prefix) { text, _ in
                    code = String(text.dropFirst(prefix.count))
                    scanning = false
                }
                .navigationTitle("Scan transfer key")
                .toolbar { Button("Cancel") { scanning = false } }
            }
        }
        #endif
        .fileExporter(isPresented: $exporting, document: document, contentType: .data, defaultFilename: "Eclat.eclat") { result in
            document = nil
            if case .success = result {
                key = pendingKey
            } else {
                message = "Could not save the file."
            }
            pendingKey = ""
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard let url = try? result.get() else { return }
            incoming = nil
            preview = nil
            code = ""
            message = ""
            busy = true
            Task {
                defer { busy = false }
                do { incoming = try await Task.detached { try TransferLibrary.read(url) }.value }
                catch { message = "Unable to read file. Maximum size is 32 MB." }
            }
        }
    }

    private func export() {
        let lib = app.library
        let payload = TransferLibrary(version: 1, liked: lib.liked, albums: lib.albums, artists: lib.artists,
                                      saved: lib.playlists, lists: lib.userPlaylists)
        busy = true
        message = ""
        reveal = false
        Task {
            defer { busy = false }
            do {
                let (bytes, secret) = try await Task.detached { try payload.seal() }.value
                document = TransferFile(data: bytes)
                pendingKey = secret
                exporting = true
            } catch { message = "Unable to export. Maximum size is 32 MB." }
        }
    }

    private func unlock() {
        guard let incoming else { return }
        let secret = code
        busy = true
        message = ""
        Task {
            defer { busy = false }
            do {
                preview = try await Task.detached { try TransferLibrary.open(incoming, code: secret) }.value
                self.incoming = nil
                code = ""
            } catch { message = "Check the key and file. Nothing was imported." }
        }
    }
}

private struct TransferQR: View {
    let value: String
    var body: some View {
        if let qr = PairingQR(link: value) {
            Canvas { context, size in
                let step = floor(size.width / CGFloat(qr.side + 8))
                let inset = floor((size.width - CGFloat(qr.side) * step) / 2)
                for row in 0..<qr.side {
                    for column in 0..<qr.side where qr.isDark(column, row) {
                        let cell = CGRect(x: inset + CGFloat(column) * step, y: inset + CGFloat(row) * step,
                                          width: step, height: step)
                        context.fill(Path(cell), with: .color(.black))
                    }
                }
            }
            .frame(width: 210, height: 210).background(.white)
            .accessibilityLabel("Transfer key QR code")
        }
    }
}

/// A pair owns two independent encrypted snapshots. Only the local slot is writable.
nonisolated private struct FolderPair: Codable, Sendable {
    let bookmark: Data
    let secret: Data
    let creator: Bool

    static func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "Eclat.FolderPair.v1", kSecAttrAccount as String: id.uuidString]
    }

    static func load(_ id: UUID) -> Self? {
        var request = query(id)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let bytes = result as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: bytes)
    }

    func save(_ id: UUID) throws {
        var request = Self.query(id)
        request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        request[kSecValueData as String] = try JSONEncoder().encode(self)
        guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    var channel: String { SHA256.hash(data: secret).prefix(12).map { String(format: "%02x", $0) }.joined() }

    func exchange(_ snapshot: TransferLibrary?, seen: String?) throws -> (TransferLibrary?, String?) {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        guard !stale, secret.count == 32 else { throw CocoaError(.fileReadNoPermission) }
        let key = SymmetricKey(data: secret)
        func name(_ first: Bool) -> String { "Eclat-\(channel)-\(first ? "A" : "B").eclat" }
        let peer = folder.appendingPathComponent(name(!creator))
        var incoming: TransferLibrary?
        var token: String?
        if FileManager.default.fileExists(atPath: peer.path) {
            let status = try peer.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
            if let state = status.ubiquitousItemDownloadingStatus, state != .current {
                try FileManager.default.startDownloadingUbiquitousItem(at: peer)
                throw CocoaError(.fileReadUnknown)
            }
            let data = try CoordinatedFile.read(peer) { try TransferLibrary.read($0) }
            token = Data(SHA256.hash(data: data)).base64EncodedString()
            if token != seen {
                let bytes = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key,
                                             authenticating: Data(name(!creator).utf8))
                let value = try JSONDecoder().decode(TransferLibrary.self, from: bytes)
                guard value.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
                incoming = value
            }
        } else {
            // An iCloud placeholder may not yet appear as a local file.
            try? FileManager.default.startDownloadingUbiquitousItem(at: peer)
            if !creator { throw CocoaError(.fileNoSuchFile) }
        }
        if let snapshot {
            let bytes = try JSONEncoder().encode(snapshot)
            guard let sealed = try AES.GCM.seal(bytes, using: key, authenticating: Data(name(creator).utf8)).combined,
                  sealed.count <= TransferFile.limit else { throw CocoaError(.fileWriteOutOfSpace) }
            try CoordinatedFile.write(sealed, to: folder.appendingPathComponent(name(creator)))
        }
        return (incoming, token)
    }
}

nonisolated private struct RelayExtras: Codable, Equatable, Sendable {
    let downloads: DownloadChoices
    let taste: DiscoveryTaste
    let queue: PlayQueue
    let position: Double
    let theme: String
    let lyricSize: String
    let lyricMotion: Bool
    let animatedBackground: Bool
}

@MainActor @Observable
final class LibraryRelay {
    private var pair: FolderPair?
    private var owner: UUID?
    private var lastSent: TransferLibrary?
    private(set) var revision = UUID()
    private(set) var status = ""
    var enabled: Bool { pair != nil }
    private var incomingExtras: RelayExtras?

    private func enabledKey(_ id: UUID) -> String { "Eclat.extras.\(id)" }
    private func file(_ id: UUID) -> URL {
        URL.applicationSupportDirectory.appending(path: "Koda/Offline-\(id).json")
    }

    func sharesExtras(_ id: UUID) -> Bool {
        _ = revision
        return UserDefaults.standard.bool(forKey: enabledKey(id))
    }

    func setExtras(_ enabled: Bool, id: UUID) {
        UserDefaults.standard.set(enabled, forKey: enabledKey(id))
        incomingExtras = nil
        lastSent = nil
        revision = UUID()
    }

    private func choices(_ id: UUID) -> DownloadChoices {
        guard let data = try? Data(contentsOf: file(id)),
              let value = try? JSONDecoder().decode(DownloadChoices.self, from: data) else { return .init() }
        return value
    }

    private func save(_ choices: DownloadChoices, id: UUID) {
        do { try JSONEncoder().encode(choices).write(to: file(id), options: .atomic) }
        catch { status = "Could not save download preferences." }
    }

    func record(_ songs: [Song], adding: Bool, profile: UUID) {
        guard sharesExtras(profile) else { return }
        var values = choices(profile)
        values.record(songs, adding: adding)
        save(values, id: profile)
    }

    func removeProfile(_ id: UUID) {
        forget(id)
        UserDefaults.standard.removeObject(forKey: enabledKey(id))
        try? FileManager.default.removeItem(at: file(id))
    }

    private func extras(_ app: AppModel, id: UUID) -> RelayExtras? {
        guard sharesExtras(id) else { return nil }
        let settings = app.settings
        let downloads = choices(id)
        app.keeper.receiveDownloads(downloads.songs)
        return RelayExtras(downloads: downloads, taste: app.discoveryTaste, queue: app.player.queue,
                           position: app.player.position().rounded(.down), theme: settings.theme.rawValue,
                           lyricSize: settings.lyricsSize.rawValue, lyricMotion: settings.lyricsMotion,
                           animatedBackground: settings.animatesPlayerBackground)
    }

    var resumeTitle: String? { incomingExtras?.queue.current?.song.title }
    var hasSettings: Bool { incomingExtras != nil }

    func resume(_ app: AppModel) {
        guard owner == app.roster.activeID, let peer = incomingExtras, peer.position.isFinite else { return }
        app.player.take(peer.queue, at: max(0, peer.position), playing: true)
    }

    func useSettings(_ app: AppModel) {
        guard owner == app.roster.activeID, let peer = incomingExtras else { return }
        if let theme = AppSettings.Theme(rawValue: peer.theme) { app.settings.theme = theme }
        if let size = AppSettings.LyricsSize(rawValue: peer.lyricSize) { app.settings.lyricsSize = size }
        app.settings.lyricsMotion = peer.lyricMotion
        app.settings.animatesPlayerBackground = peer.animatedBackground
    }
    var code: String? { pair?.creator == true ? pair?.secret.base64EncodedString() : nil }

    func configure(folder: URL, joining: String?, profile: UUID) throws {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let secret: Data
        if let joining {
            guard let data = Data(base64Encoded: joining.trimmingCharacters(in: .whitespacesAndNewlines)),
                  data.count == 32 else { throw CocoaError(.fileReadCorruptFile) }
            secret = data
        } else {
            secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        }
        let bookmark = try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        let new = FolderPair(bookmark: bookmark, secret: secret, creator: joining == nil)
        try new.save(profile)
        setExtras(false, id: profile)
        lastSent = nil
        owner = profile
        pair = new
        status = "Connecting…"
        revision = UUID()
    }

    func forget(_ profile: UUID) {
        let result = SecItemDelete(FolderPair.query(profile) as CFDictionary)
        guard owner == profile else { return }
        guard result == errSecSuccess || result == errSecItemNotFound else {
            status = "Could not disconnect. Unlock your device and try again."
            return
        }
        pair = nil
        setExtras(false, id: profile)
        lastSent = nil
        revision = UUID()
        status = ""
    }

    func syncNow() {
        status = "Checking iCloud Drive…"
        lastSent = nil
        revision = UUID()
    }

    func run(_ app: AppModel) async {
        let id = app.roster.activeID
        let generation = revision
        guard !Task.isCancelled else { return }
        if owner != id { lastSent = nil; incomingExtras = nil }
        owner = id
        pair = FolderPair.load(id)
        guard let pair else { status = ""; return }
        let seenKey = "Eclat.received.\(id).\(pair.channel)"
        var needsPeer = sharesExtras(id) && incomingExtras == nil
        while !Task.isCancelled && app.roster.activeID == id && generation == revision {
            let lib = app.library
            let snapshot = TransferLibrary(version: 1, liked: lib.liked, albums: lib.albums,
                                           artists: lib.artists, saved: lib.playlists, lists: lib.userPlaylists, extras: extras(app, id: id))
            let seen = needsPeer ? nil : UserDefaults.standard.string(forKey: seenKey)
            do {
                let previous = lastSent
                let work = Task.detached(priority: .utility) {
                    try pair.exchange(previous == snapshot ? nil : snapshot, seen: seen)
                }
                let (incoming, token) = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled, generation == revision, app.roster.activeID == id else { return }
                lastSent = snapshot
                if let incoming {
                    lib.mergeTransfer(liked: incoming.liked, albums: incoming.albums, artists: incoming.artists,
                                      playlists: incoming.saved, lists: incoming.lists)
                    if sharesExtras(id) {
                        needsPeer = false
                        incomingExtras = incoming.extras
                        if let peer = incoming.extras {
                            var values = choices(id)
                            let previous = values
                            values.merge(peer.downloads)
                            if values != previous { save(values, id: id) }
                            app.keeper.receiveDownloads(values.songs)
                            app.discoveryTaste.merge(peer.taste)
                        }
                    }
                    UserDefaults.standard.set(token, forKey: seenKey)
                }
                status = token == nil ? "Ready for another device" : "Last checked " + Date.now.formatted(date: .omitted, time: .standard)
            } catch {
                guard !Task.isCancelled, generation == revision, app.roster.activeID == id else { return }
                status = "Waiting for the shared folder. Check the key, folder access and available storage."
            }
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
        }
    }
}

private struct AutomaticTransfer: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var folderPicker = false
    @State private var confirmDownloads = false
    @State private var selectedID: UUID?
    @State private var showKey = false
    @State private var joining = false
    @State private var scanning = false
    @State private var key = ""
    @State private var error = ""
    private let prefix = "eclat-folder-v1:"

    var body: some View {
        Section {
            if app.relay.enabled {
                Text(app.relay.status).font(.subheadline)
                Button("Sync now", systemImage: "arrow.triangle.2.circlepath") { app.relay.syncNow() }
                let id = app.roster.activeID
                Toggle("Sync downloads and discovery", isOn: Binding(
                    get: { app.relay.sharesExtras(id) },
                    set: { app.relay.setExtras($0, id: id) }
                ))
                Text("Enable on both devices. Shares new manual download choices, discovery votes, appearance, lyric preferences and the current playback queue. Audio downloads follow your network settings. Local files stay when removed elsewhere.")
                    .font(.footnote).foregroundStyle(.secondary)
                if app.relay.sharesExtras(id) {
                    Button("Include existing downloads from all profiles on this device") { confirmDownloads = true }
                        .confirmationDialog("Share this device’s entire download list with the paired profile?",
                                            isPresented: $confirmDownloads, titleVisibility: .visible) {
                            Button("Share list") { app.relay.record(app.downloads.songs, adding: true, profile: id) }
                        }
                    if let title = app.relay.resumeTitle {
                        Button("Continue here · \(title)") { app.relay.resume(app) }
                    }
                    if app.relay.hasSettings {
                        Button("Use other device’s appearance and lyric settings") { app.relay.useSettings(app) }
                    }
                }
                if let code = app.relay.code {
                    Button(showKey ? "Hide pairing key" : "Show pairing key") { showKey.toggle() }
                    if showKey {
                        TransferQR(value: prefix + code)
                        Text(code).font(.footnote.monospaced()).textSelection(.enabled)
                        Text("Keep this key private. Use it on one other device with the same shared folder.")
                    }
                }
                Button("Disconnect this device", role: .destructive) {
                    app.relay.forget(app.roster.activeID)
                    showKey = false
                }
            } else {
                Text("Choose the same private iCloud Drive folder on both devices. Create a pair here, then enter or scan its key on the second device.")
                Button("Create pair and choose folder") {
                    joining = false
                    selectedID = app.roster.activeID
                    folderPicker = true
                }
                SecureField("Pairing key from first device", text: $key)
                    .autocorrectionDisabled()
                #if os(iOS)
                if PairingScanner.isAvailable {
                    Button("Scan pairing key", systemImage: "qrcode.viewfinder") { scanning = true }
                }
                #endif
                Button("Join pair and choose folder") {
                    joining = true
                    selectedID = app.roster.activeID
                    folderPicker = true
                }
                .disabled(key.isEmpty)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.secondary) }
        } header: {
            Text("iCloud Drive Sync")
        } footer: {
            Text("While Eclat is open, this profile shares encrypted likes, saved music and playlists. Changes depend on folder sync. Additions merge both ways. Deletions and renames stay local, so removed items can return. Disconnecting leaves encrypted copies in the folder.")
        }
        .fileImporter(isPresented: $folderPicker, allowedContentTypes: [.folder]) { result in
            do {
                guard selectedID == app.roster.activeID else { return }
                let folder = try result.get()
                try app.relay.configure(folder: folder, joining: joining ? key : nil, profile: app.roster.activeID)
                error = ""
                key = ""
            } catch {
                self.error = "Check your pairing key and choose a writable folder."
            }
        }
        .onChange(of: phase) { _, state in
            if state != .active { showKey = false }
        }
        #if os(iOS)
        .sheet(isPresented: $scanning) {
            NavigationStack {
                PairingScanner(prefix: prefix) { value, _ in
                    key = String(value.dropFirst(prefix.count))
                    scanning = false
                }
                .navigationTitle("Scan pairing key")
                .toolbar { Button("Cancel") { scanning = false } }
            }
        }
        #endif
    }
}

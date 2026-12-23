import CryptoKit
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

nonisolated private struct TransferLibrary: Codable, Sendable {
    let version: Int
    let liked: [Song]
    let albums: [AlbumSummary]
    let artists: [ArtistSummary]
    let saved: [PlaylistSummary]
    let lists: [UserPlaylist]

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
    @State private var legacy = false
    @State private var reveal = false
    private let prefix = "eclat-transfer-v1:"

    var body: some View {
        Form {
            Section {
                Text("Move likes, saved albums, artists and playlists between your devices. Transfers are manual. History, passwords, cover photos and downloads stay here.")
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
            } header: { Text("Eclat Transfer") } footer: {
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
                    if app.cloud.hasAccount { Text("This profile also syncs with Koda Cloud. Imported items may sync there.") }
                    Button("Merge into library") {
                        app.library.mergeTransfer(liked: preview.liked, albums: preview.albums, artists: preview.artists,
                                                  playlists: preview.saved, lists: preview.lists)
                        self.preview = nil
                        message = "Merged into " + app.roster.active.displayName
                    }
                    Button("Cancel", role: .cancel) { self.preview = nil }
                }
            }
            Section("Existing service") {
                Button("Koda Cloud settings") { legacy = true }
                if app.cloud.hasAccount {
                    if let error = app.cloud.lastError { Text(error).foregroundStyle(.red) }
                    if let date = app.cloud.lastSynced { LabeledContent("Last sync") { Text(date, style: .relative) } }
                    Text("Pending changes: \(app.cloud.pendingCount)")
                    Button(app.cloud.isSyncing ? "Syncing…" : "Sync now") { Task { await app.cloud.sync() } }
                        .disabled(app.cloud.isSyncing || app.cloud.isRemoved)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: phase) { _, state in
            if state != .active { reveal = false }
        }
        .navigationTitle("Devices")
        .sheet(isPresented: $legacy) {
            NavigationStack {
                CloudSettingsView().toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { legacy = false } }
                }
            }
            .appEnvironment(app)
            #if os(macOS)
            .frame(minWidth: 540, minHeight: 550)
            #endif
        }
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

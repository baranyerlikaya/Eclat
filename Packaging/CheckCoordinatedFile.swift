// Run from the repository root with Swift 6.2:
// swiftc -swift-version 6 -default-isolation MainActor -O Koda/Cloud/CoordinatedFile.swift Packaging/CheckCoordinatedFile.swift -o /tmp/check-file && /tmp/check-file
import Foundation

#if os(Linux)
// Foundation on Linux lacks NSFileCoordinator. Require escaping, sendable
// callbacks here to exercise ownership checking. Apple builds use Foundation.
nonisolated final class NSFileCoordinator {
    enum Options { case forReplacing }

    func coordinate(readingItemAt url: URL, options: [Options], error: inout NSError?,
                    byAccessor block: @escaping @Sendable (URL) -> Void) {
        if url.lastPathComponent == "denied" {
            error = CocoaError(.fileReadNoPermission) as NSError
        } else if url.lastPathComponent != "skipped" {
            block(url)
        }
    }

    func coordinate(writingItemAt url: URL, options: Options, error: inout NSError?,
                    byAccessor block: @escaping @Sendable (URL) -> Void) {
        block(url)
    }
}
#endif

@main
struct CheckCoordinatedFile {
    static func main() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let url = root.appendingPathComponent("library.eclat")
        for bytes in [Data([0, 255]), Data(repeating: 42, count: 65536)] {
            try CoordinatedFile.write(bytes, to: url)
            let loaded = try CoordinatedFile.read(url) { try Data(contentsOf: $0) }
            precondition(loaded == bytes)
        }
        do {
            _ = try CoordinatedFile.read(url) { _ in throw CocoaError(.fileReadTooLarge) }
            fatalError("Read failure was swallowed")
        } catch let error as CocoaError where error.code == .fileReadTooLarge {}
        do {
            try CoordinatedFile.write(Data(), to: root.appendingPathComponent("missing/file"))
            fatalError("Write failure was swallowed")
        } catch {}
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try CoordinatedFile.write(Data(), to: url)
        }
        do {
            try await cancelled.value
            fatalError("Cancelled write completed")
        } catch is CancellationError {}
        let unchanged = try Data(contentsOf: url)
        precondition(unchanged == Data(repeating: 42, count: 65536))
        #if os(Linux)
        for (path, expected) in [("denied", CocoaError.Code.fileReadNoPermission), ("skipped", .fileReadUnknown)] {
            do {
                _ = try CoordinatedFile.read(root.appendingPathComponent(path)) { _ in Data() }
                fatalError("Missing callback was ignored")
            } catch let error as CocoaError where error.code == expected {}
        }
        #endif
        print("Coordinated file checks passed")
    }
}

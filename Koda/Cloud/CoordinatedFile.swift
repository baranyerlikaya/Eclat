import Foundation
import Synchronization

/// NSFileCoordinator invokes its accessor synchronously. Capture a shared reference
/// so the noncopyable mutex never moves into the accessor.
nonisolated private final class AccessResult<Value: Sendable>: Sendable {
    private let slot = Mutex<Result<Value, Error>?>(nil)

    func record(_ operation: () throws -> Value) {
        let outcome = Result(catching: operation)
        slot.withLock { $0 = outcome }
    }

    func get(_ fallback: CocoaError.Code) throws -> Value {
        guard let outcome = slot.withLock({ $0 }) else { throw CocoaError(fallback) }
        return try outcome.get()
    }
}

nonisolated enum CoordinatedFile {
    static func read(_ source: URL, using load: @escaping @Sendable (URL) throws -> Data) throws -> Data {
        var problem: NSError?
        let result = AccessResult<Data>()
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &problem) { [result] url in
            result.record { try load(url) }
        }
        if let problem { throw problem }
        return try result.get(.fileReadUnknown)
    }

    static func write(_ data: Data, to destination: URL) throws {
        try Task.checkCancellation()
        var problem: NSError?
        let result = AccessResult<Void>()
        NSFileCoordinator().coordinate(writingItemAt: destination, options: .forReplacing, error: &problem) { [result] url in
            result.record {
                try Task.checkCancellation()
                try data.write(to: url, options: .atomic)
            }
        }
        if let problem { throw problem }
        try result.get(.fileWriteUnknown)
    }
}

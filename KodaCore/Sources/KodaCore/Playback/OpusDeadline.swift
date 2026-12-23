import Foundation

/// Bound the entire attempt, even if an AVFoundation operation ignores cancellation.
/// A late result cannot reach the caller after the first completion.
enum OpusDeadline {
    enum Failure: Error { case timedOut }

    static func run<Value: Sendable>(
        for duration: Duration,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let (results, sender) = AsyncStream<Result<Value, Error>>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let work = Task {
            do {
                try Task.checkCancellation()
                let value = try await operation()
                sender.yield(.success(value))
            } catch { sender.yield(.failure(error)) }
        }
        let timer = Task {
            do { try await Task.sleep(for: duration) } catch { return }
            sender.yield(.failure(Failure.timedOut))
        }
        defer {
            sender.finish()
            work.cancel()
            timer.cancel()
        }
        var iterator = results.makeAsyncIterator()
        guard let result = await iterator.next() else { throw CancellationError() }
        try Task.checkCancellation()
        return try result.get()
    }
}

/// A prepared file belongs to its stream, including during preload and cancellation.
final class OpusFile: Sendable, Equatable {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".caf")
    static func == (lhs: OpusFile, rhs: OpusFile) -> Bool { lhs === rhs }
    deinit { try? FileManager.default.removeItem(at: url) }
}

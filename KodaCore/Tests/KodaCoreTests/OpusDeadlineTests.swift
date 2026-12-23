import Foundation
import Testing
@testable import KodaCore

struct OpusDeadlineTests {
    @Test func readySourceWins() async throws {
        let value = try await OpusDeadline.run(for: .seconds(1)) { 42 }
        #expect(value == 42)
    }

    @Test func stuckProbeDoesNotBlockFallback() async {
        let clock = ContinuousClock()
        let start = clock.now
        do {
            _ = try await OpusDeadline.run(for: .milliseconds(30)) {
                let probe = Task.detached {
                    try await Task.sleep(for: .seconds(2))
                    return 1
                }
                return try await probe.value
            }
            Issue.record("Late result reached playback")
        } catch OpusDeadline.Failure.timedOut {
            #expect(start.duration(to: clock.now) < .seconds(1))
        } catch { Issue.record("Wrong timeout result") }
    }

    @Test func changingTracksCancelsRequest() async {
        let task = Task {
            try await OpusDeadline.run(for: .seconds(5)) {
                try await Task.sleep(for: .seconds(3))
                return 7
            }
        }
        try? await Task.sleep(for: .milliseconds(20))
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Cancelled request returned a source")
        } catch is CancellationError {} catch { Issue.record("Expected cancellation") }
    }

    @Test func temporaryFileLivesUntilLastOwnerReleasesIt() throws {
        let url: URL
        do {
            let file = OpusFile()
            url = file.url
            try Data([1]).write(to: url)
            withExtendedLifetime(file) { #expect(FileManager.default.fileExists(atPath: url.path)) }
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

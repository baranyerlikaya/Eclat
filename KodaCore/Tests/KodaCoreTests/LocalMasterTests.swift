import AVFoundation
import Foundation
import Testing
@testable import KodaCore

struct LocalMasterTests {
    @Test func readsPCMAndRejectsWrongDuration() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = LocalMaster.directory(dir, id: "../track")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "source.wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
        buffer.frameLength = 44100
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }
        #expect(LocalMaster.source(in: folder) == url)
        let seconds = try LocalMaster.inspect(url, expected: 1)
        #expect(abs(seconds - 1) < 0.001)
        #expect(throws: LocalMaster.Failure.self) {
            try LocalMaster.inspect(url, expected: 60)
        }
        #expect(LocalMaster.source(in: LocalMaster.directory(dir, id: "track")) == nil)
    }
}

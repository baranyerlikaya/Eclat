import Foundation
import Testing
@testable import KodaCore

struct OpusContainerTests {
    @Test func rangedDownloads() throws {
        try OpusContainer.validate(status: 200, contentRange: nil, offset: 0, count: 100, total: 100)
        try OpusContainer.validate(status: 206, contentRange: "bytes 0-39/100", offset: 0, count: 40, total: 100)
        try OpusContainer.validate(status: 206, contentRange: "bytes 40-99/100", offset: 40, count: 60, total: 100)
        for code in [403, 200, 206] {
            #expect(throws: OpusContainer.Failure.self) {
                try OpusContainer.validate(status: code, contentRange: "bytes 0-59/100", offset: 40, count: 60, total: 100)
            }
        }
    }

    // 20 ms of generated stereo silence, 312 frames of priming and 648 of padding.
    @Test func packetTableAndTruncation() throws {
        let source = try #require(Data(base64Encoded: "GkXfo59ChoEBQveBAULygQRC84EIQoKEd2VibUKHgQRChYECGFOAZwEAAAAAAAG/EU2bdLpNu4tTq4QVSalmU6yBoU27i1OrhBZUrmtTrIHGTbuMU6uEElTDZ1OsggEwTbuMU6uEHFO7a1OsggGp7AEAAAAAAABZAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVSalmoCrXsYMPQkBNgIRMYXZmV0GETGF2ZkSJiEA8AAAAAAAAFlSua+WuAQAAAAAAAFzXgQFzxYgAAAAAAAAAAZyBACK1nIN1bmSIgQCGhkFfT1BVU1aqg2MuoFa7hATEtACDgQLhkZ+BArWIQOdwAAAAAABiZIEQY6KTT3B1c0hlYWQBAjgBgLsAAAAAABJUw2fRc3POY8CLY8WIAAAAAAAAAAFnyJlFo4dFTkNPREVSRIeMTGF2YyBsaWJvcHVzZ8ihRaOIRFVSQVRJT05Eh5MwMDowMDowMC4wMjgwMDAwMDAAH0O2dZ7ngQCjh4EAAID8//6gkKGHgQAVAPz//nWihADN/mAcU7trkbuPs4EAt4r3gQHxggGG8IED"))
        let caf = try OpusContainer.caf(source)
        var streaming = source
        let segment = try #require(streaming.range(of: Data([0x18, 0x53, 0x80, 0x67])))
        streaming.replaceSubrange(segment.upperBound..<(segment.upperBound + 8),
                                  with: [0x01, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff])
        let converted = try OpusContainer.caf(streaming)
        #expect(converted == caf)
        #expect(caf.prefix(4) == Data("caff".utf8))
        let start = try #require(caf.range(of: Data("pakt".utf8))).upperBound + 8
        func read(_ offset: Int, _ length: Int) -> Int {
            caf[(start + offset)..<(start + offset + length)].reduce(0) { $0 * 256 + Int($1) }
        }
        #expect(read(0, 8) == 2)
        #expect(read(8, 8) == 960)
        #expect(read(16, 4) == 312)
        #expect(read(20, 4) == 648)
        #expect(throws: OpusContainer.Failure.self) {
            try OpusContainer.caf(Data(source.dropLast()))
        }
    }
}

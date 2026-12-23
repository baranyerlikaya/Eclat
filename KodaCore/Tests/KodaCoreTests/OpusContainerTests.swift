import Foundation
import Testing
@testable import KodaCore

struct OpusContainerTests {
    // 20 ms of generated stereo silence, 312 frames of priming and 648 of padding.
    @Test func packetTableAndTruncation() throws {
        let source = try #require(Data(base64Encoded: "GkXfo59ChoEBQveBAULygQRC84EIQoKEd2VibUKHgQRChYECGFOAZwEAAAAAAAG/EU2bdLpNu4tTq4QVSalmU6yBoU27i1OrhBZUrmtTrIHGTbuMU6uEElTDZ1OsggEwTbuMU6uEHFO7a1OsggGp7AEAAAAAAABZAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVSalmoCrXsYMPQkBNgIRMYXZmV0GETGF2ZkSJiEA8AAAAAAAAFlSua+WuAQAAAAAAAFzXgQFzxYgAAAAAAAAAAZyBACK1nIN1bmSIgQCGhkFfT1BVU1aqg2MuoFa7hATEtACDgQLhkZ+BArWIQOdwAAAAAABiZIEQY6KTT3B1c0hlYWQBAjgBgLsAAAAAABJUw2fRc3POY8CLY8WIAAAAAAAAAAFnyJlFo4dFTkNPREVSRIeMTGF2YyBsaWJvcHVzZ8ihRaOIRFVSQVRJT05Eh5MwMDowMDowMC4wMjgwMDAwMDAAH0O2dZ7ngQCjh4EAAID8//6gkKGHgQAVAPz//nWihADN/mAcU7trkbuPs4EAt4r3gQHxggGG8IED"))
        let caf = try OpusContainer.caf(source)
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

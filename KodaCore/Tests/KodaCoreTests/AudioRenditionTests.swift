import Foundation
import Testing
@testable import KodaCore

struct AudioRenditionTests {
    @Test func stereoOpusWithNumericMetadata() throws {
        let root = try JSON(data: Data("""
        {"streamingData":{"adaptiveFormats":[
          {"mimeType":"audio/webm; codecs=opus","url":"https://example.com/a","itag":250,"audioChannels":2,"audioSampleRate":48000,"bitrate":64000},
          {"mimeType":"audio/webm; codecs=opus","url":"https://example.com/b","itag":251,"audioChannels":2,"audioSampleRate":48000,"averageBitrate":131596,"contentLength":3342889}
        ]}}
        """.utf8))
        let stream = StreamResolver.pickAudio(root, videoId: "test", opus: true)
        #expect(stream?.itag == 251)
        #expect(stream?.contentLength == 3342889)
        #expect(stream?.sourceBitrate == 131596)
    }

    @Test func opusRequiresExplicitSelection() throws {
        let root = try JSON(data: Data("""
        {"streamingData":{"adaptiveFormats":[
          {"mimeType":"audio/mp4","url":"https://example.com/a","itag":140,"bitrate":128000},
          {"mimeType":"audio/webm; codecs=opus","url":"https://example.com/b","itag":251,"audioChannels":2,"audioSampleRate":"48000","bitrate":160000}
        ]}}
        """.utf8))
        #expect(StreamResolver.pickAudio(root, videoId: "test")?.itag == 140)
        let alternate = StreamResolver.pickAudio(root, videoId: "test", opus: true)
        #expect(alternate?.itag == 251)
        #expect(alternate?.isOpus == true)
    }

    @Test func stereoAndAverageRate() throws {
        let data = Data("""
        {"streamingData":{"adaptiveFormats":[
          {"mimeType":"audio/mp4","url":"https://example.com/a","itag":1,"audioChannels":1,"bitrate":256000},
          {"mimeType":"audio/mp4","url":"https://example.com/b","itag":2,"audioChannels":2,"bitrate":200000,"averageBitrate":96000},
          {"mimeType":"audio/mp4","url":"https://example.com/c","itag":3,"audioChannels":2,"bitrate":128000},
          {"mimeType":"audio/mp4","url":"https://example.com/d","itag":4}
        ]}}
        """.utf8)
        let root = try JSON(data: data)
        #expect(StreamResolver.pickAudio(root, videoId: "test")?.itag == 3)
        #expect(StreamResolver.pickAudio(root, videoId: "test", quality: .dataSaver)?.itag == 2)
    }

    @Test func defaultTrackTakesPriorityOverStereo() throws {
        let data = Data("""
        {"streamingData":{"adaptiveFormats":[
          {"mimeType":"audio/mp4","url":"https://example.com/a","itag":1,"audioChannels":1,"audioTrack":{"audioIsDefault":true}},
          {"mimeType":"audio/mp4","url":"https://example.com/b","itag":2,"audioChannels":2,"bitrate":256000,"audioTrack":{"audioIsDefault":false}}
        ]}}
        """.utf8)
        let root = try JSON(data: data)
        #expect(StreamResolver.pickAudio(root, videoId: "test")?.itag == 1)
    }
}

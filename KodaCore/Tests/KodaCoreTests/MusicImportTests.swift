import Foundation
import Testing
@testable import KodaCore

struct MusicImportTests {
    @Test func templateRoundTrip() throws {
        let text = MusicImport.template.drop { $0 != "{" }
        let lists = try MusicImport.read(Data(text.utf8))
        #expect(lists.map(\.name) == ["Imported Music", "My playlist"])
        #expect(lists.first?.songs.first?.videoId == nil)
    }

    @Test func orderedTracks() throws {
        let text = #"{"version":1,"playlists":[{"name":"Özel","songs":[{"title":"A","artist":"B","videoId":"Abc_0123-45"},{"title":"C","artist":"D"}]}]}"#
        let result = try MusicImport.read(Data(text.utf8))
        #expect(result.first?.songs.map(\.title) == ["A", "C"])
        #expect(result.first?.songs.first?.videoId == "Abc_0123-45")
    }

    @Test func invalid() {
        for text in [#"{"version":1}"#, #"{"version":2,"songs":[{"title":"A","artist":"B"}]}"#,
                     #"{"version":1,"songs":[{"title":" ","artist":"B"}]}"#,
                     #"{"version":1,"songs":[{"title":"A","artist":"B","videoId":"../file.mov"}]}"#] {
            #expect(throws: (any Error).self) { try MusicImport.read(Data(text.utf8)) }
        }
        #expect(throws: (any Error).self) { try MusicImport.read(Data(repeating: 0, count: 2097153)) }
    }
}

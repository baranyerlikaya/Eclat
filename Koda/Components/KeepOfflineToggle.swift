import KodaCore
import SwiftUI

struct KeepOfflineToggle: View {
    /// The item as `OfflineKeeper` keys it.
    let key: String
    /// The songs the page has shown, so they start downloading at once.
    var songs: [Song] = []
    /// Saves an album or playlist that isn't saved: a kept item is a saved one.
    var save: (() -> Void)?
    @Environment(AppModel.self) private var app

    var body: some View {
        let kept = app.keeper.isKept(key)
        Toggle(isOn: Binding(get: { kept }, set: { on in
            if on { save?() }
            app.keeper.setKept(key, on, songs: songs)
        })) {
            Label("Keep Offline", systemImage: "arrow.down.circle.dotted")
            if kept {
                Text(app.keeper.waiting[key] != nil ? "Waiting for Wi-Fi"
                     : "Songs added later download too")
            }
        }
    }

}

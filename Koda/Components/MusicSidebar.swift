import KodaCore
import SwiftUI

enum SidebarColors {
    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.085, green: 0.10, blue: 0.11) : Color(white: 0.965)
    }

    static func selection(_ scheme: ColorScheme) -> Color {
        Color(white: scheme == .dark ? 0.17 : 0.87)
    }
}

#if os(iOS)
/// The first route in Library identifies the shortcut, even several pages deeper.
struct MusicSidebar: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.colorScheme) private var scheme
    @Binding var libraryPath: [Route]
    var select: (AppTab) -> Void
    @State private var naming = false
    @State private var name = ""

    private var selected: Route? { app.selectedTab == .library ? libraryPath.first : nil }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
                if app.online {
                    tab("Home", "house", .home)
                    tab("New", "square.grid.2x2", .newMusic)
                }
                tab("Radio", "dot.radiowaves.left.and.right", .radio)
                tab("Search", "magnifyingglass", .search)

                heading("Library")
                tab("Library", "square.stack", .library)
                shortcut("Recently Played", "clock", .songs(title: "Recently Played", source: .recent))
                shortcut("Downloads", "arrow.down.circle", .songs(title: "Downloads", source: .downloaded))
                shortcut("History", "clock.arrow.circlepath", .history)

                heading("Playlists")
                row("New Playlist", active: false, action: {
                    name = ""
                    naming = true
                }) {
                    Image(systemName: "plus")
                }
                ForEach(library.userPlaylists) { list in
                    let route = Route.userPlaylist(list.id)
                    row(list.name, active: selected == route, action: { open(route) }) {
                        PlaylistCover(playlist: list, size: 28, cornerRadius: 6)
                    }
                }
                ForEach(library.playlists) { list in
                    row(list.title, active: selectedPlaylist == list.id, action: { open(.playlist(list)) }) {
                        ArtworkView(artwork: list.artwork, size: 28, cornerRadius: 6)
                    }
                    .contextMenu { CollectionMenuItems(item: .playlist(list)) }
                }
            }
            .padding(12)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { app.isProfilePresented = true } label: {
                HStack(spacing: 12) {
                    ProfileAvatar(profile: app.roster.active, size: 34)
                    Text(app.roster.active.displayName).font(.headline).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .padding(18)
                .background(.thinMaterial)
            }
            .buttonStyle(MusicPress())
        }
        .scrollIndicators(.hidden)
        // The detail column mirrors its live content under this translucent edge.
        .background {
            Rectangle().fill(.ultraThinMaterial)
                .overlay {
                    SidebarColors.canvas(scheme)
                        .mask(LinearGradient(colors: [.black, .black.opacity(0.85), .clear],
                                             startPoint: .leading, endPoint: .trailing))
                }
                .ignoresSafeArea()
        }
        .navigationTitle("Eclat")
        .navigationBarTitleDisplayMode(.inline)
        .alert("New Playlist", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return }
                open(.userPlaylist(library.createPlaylist(named: title).id))
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var selectedPlaylist: String? {
        if case .playlist(let item) = selected { return item.id }
        return nil
    }

    private func open(_ route: Route) {
        select(.library)
        libraryPath = [route]
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.leading, 12).padding(.top, 22).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func tab(_ title: String, _ icon: String, _ tab: AppTab) -> some View {
        let inLibrary = tab == .library && selected != nil
        return row(title, active: app.selectedTab == tab && !inLibrary, action: { select(tab) }) {
            Image(systemName: icon)
        }
    }

    private func shortcut(_ title: String, _ icon: String, _ route: Route) -> some View {
        row(title, active: selected == route, action: { open(route) }) { Image(systemName: icon) }
    }

    private func row<Icon: View>(_ title: String, active: Bool, action: @escaping () -> Void,
                                 @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon().frame(width: 28)
                Text(title).font(.body.weight(active ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(scheme == .dark ? Color.white : Color.black)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(active ? SidebarColors.selection(scheme) : .clear, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
#endif

import SwiftUI

/// Static reflections for scrolling surfaces. Only Now Playing moves the mesh.
struct MusicSurface: View {
    static let mesh: [Color] = [
        0.08, 0.42, 0.19,
        0.31, 0.12, 0.04,
        0.02, 0.18, 0.05
    ].map { Color(white: $0) }

    static let edge = LinearGradient(
        colors: [.white.opacity(0.52), .white.opacity(0.06), .white.opacity(0.26)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        LinearGradient(stops: [
            .init(color: Color(white: 0.17), location: 0),
            .init(color: Color(white: 0.36), location: 0.30),
            .init(color: Color(white: 0.13), location: 0.52),
            .init(color: Color(white: 0.04), location: 0.82),
            .init(color: Color(white: 0.20), location: 1)
        ], startPoint: .topTrailing, endPoint: .bottomLeading)
    }
}

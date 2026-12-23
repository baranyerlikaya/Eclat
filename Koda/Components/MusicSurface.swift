import SwiftUI

/// Static reflections for scrolling surfaces. Only Now Playing moves the mesh.
struct MusicSurface: View {
    static let mesh: [Color] = [
        Color(white: 0.045), Color(red: 0.23, green: 0.25, blue: 0.33), Color(white: 0.08),
        Color(red: 0.18, green: 0.16, blue: 0.23), Color(white: 0.065), Color(white: 0.22),
        Color(white: 0.015), Color(white: 0.12), Color(white: 0.035)
    ]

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

/// Keep the canvas opaque and quiet. Only the content cards refract the layer below.
private struct MusicCanvas: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color(white: scheme == .dark ? 0.078 : 0.985).ignoresSafeArea())
    }
}

private struct MusicGlass: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(Color(white: scheme == .dark ? 0.18 : 0.92), in: shape)
        } else {
            content.glassEffect(.regular, in: shape)
        }
    }
}

extension View {
    func musicCanvas() -> some View { modifier(MusicCanvas()) }
    func musicGlass(_ radius: CGFloat = 18) -> some View { modifier(MusicGlass(radius: radius)) }
}

struct MusicPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : .spring(response: configuration.isPressed ? 0.18 : 0.42,
                                                     dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// One glass layer per card. The edge catches light without washing out text or charts.
private struct ProfileGlass: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        content
            .background {
                if opaque {
                    shape.fill(Color(white: dark ? 0.14 : 0.94))
                } else {
                    shape.fill(LinearGradient(
                        colors: [.white.opacity(dark ? 0.065 : 0.42), .clear, .primary.opacity(0.025)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                        .glassEffect(.regular, in: shape)
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(
                    colors: [.primary.opacity(0.18), .primary.opacity(0.035), .primary.opacity(0.10)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func profileGlass(_ radius: CGFloat = 22) -> some View {
        modifier(ProfileGlass(radius: radius))
    }
}

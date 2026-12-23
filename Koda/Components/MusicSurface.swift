import SwiftUI

/// Keep the canvas opaque and quiet. Only the content cards refract the layer below.
private struct MusicCanvas: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color(white: scheme == .dark ? 0.078 : 0.985).ignoresSafeArea())
    }
}

/// Untinted system glass. Do not stack a fill, material or simulated rim over it.
private struct MusicGlass: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(Color(white: scheme == .dark ? 0.13 : 0.94), in: shape)
        } else {
            content.glassEffect(.clear, in: shape)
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

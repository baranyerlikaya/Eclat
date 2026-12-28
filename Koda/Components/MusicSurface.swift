import KodaCore
import SwiftUI

/// Keep the canvas opaque and quiet. Only the content cards refract the layer below.
private struct MusicCanvas: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color(white: scheme == .dark ? 0 : 1).ignoresSafeArea())
    }
}

/// Untinted system glass. Do not stack a fill, material or simulated rim over it.
private struct MusicGlass: ViewModifier {
    let radius: CGFloat
    let artwork: Artwork?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(Color(white: scheme == .dark ? 0.075 : 0.94), in: shape)
        } else {
            content
                .glassEffect(.clear, in: shape)
                .background {
                    if let artwork {
                        SleeveLight(artwork: artwork, moving: !still && phase == .active)
                            .clipShape(shape)
                            .opacity(scheme == .dark ? 0.42 : 0.18)
                    }
                }
        }
    }
}

/// Move a single soft, cover-derived reflection using a compositor transform.
private struct SleeveLight: View {
    let artwork: Artwork
    let moving: Bool
    @State private var model = PaletteModel()
    @State private var drift = false

    var body: some View {
        GeometryReader { bounds in
            let colors = model.palette.mesh
            RadialGradient(colors: [colors[2], colors[5].opacity(0.56), .clear],
                           center: .center, startRadius: 0, endRadius: max(1, bounds.size.width * 0.54))
                .frame(width: bounds.size.width * 1.1, height: max(bounds.size.height, bounds.size.width * 1.1))
                .position(x: bounds.size.width * (drift ? 0.88 : 0.61), y: bounds.size.height * 0.35)
                .animation(moving ? .easeInOut(duration: 7).repeatForever(autoreverses: true) : nil, value: drift)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: moving, initial: true) { _, active in drift = active }
        .task(id: artwork) { await model.load(artwork) }
    }
}

extension View {
    func musicCanvas() -> some View { modifier(MusicCanvas()) }
    func musicGlass(_ radius: CGFloat = 18, artwork: Artwork? = nil) -> some View {
        modifier(MusicGlass(radius: radius, artwork: artwork))
    }
}

struct MusicPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1)
            .animation(reduceMotion ? nil : (configuration.isPressed ? MusicMotion.press : MusicMotion.settle), value: configuration.isPressed)
    }
}

enum MusicMotion {
    static let settle = Animation.spring(response: 0.26, dampingFraction: 0.9)
    static let press = Animation.spring(response: 0.16, dampingFraction: 0.85)
}

private struct MusicArrival: ViewModifier {
    let axis: Axis
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let quiet = still
        let horizontal = axis == .horizontal
        content.scrollTransition(.interactive, axis: axis) { view, phase in
            let amount = quiet ? 0.0 : phase.value
            return view.scaleEffect(1 - 0.031 * abs(amount))
                .offset(x: horizontal ? -amount * 10 : 0, y: horizontal ? 0 : -amount * 12)
                .opacity(1 - 0.14 * abs(amount))
        }
    }
}

extension View {
    func musicArrival(axis: Axis = .vertical) -> some View {
        modifier(MusicArrival(axis: axis))
    }
}

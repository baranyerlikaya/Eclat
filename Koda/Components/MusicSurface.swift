import SwiftUI

/// Keep the canvas opaque and quiet. Only the content cards refract the layer below.
private struct MusicCanvas: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color(white: scheme == .dark ? 0.035 : 0.985).ignoresSafeArea())
    }
}

/// Untinted system glass. Do not stack a fill, material or simulated rim over it.
private struct MusicGlass: ViewModifier {
    let radius: CGFloat
    let glow: Bool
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
                    shape.fill(scheme == .dark ? Color.black.opacity(0.84) : Color.white.opacity(0.76))
                    if glow {
                        CardLight(moving: !still && phase == .active)
                            .clipShape(shape)
                            .opacity(scheme == .dark ? 0.34 : 0.17)
                    }
                }
        }
    }
}

/// A pair of soft reflections behind the glass. Small repeated tiles stay still.
private struct CardLight: View {
    let moving: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !moving)) { tick in
            let t = moving ? tick.date.timeIntervalSinceReferenceDate * 0.55 : 0
            let x = 0.5 + 0.43 * sin(t)
            let y = 0.5 + 0.43 * cos(t * 0.71)
            ZStack {
                RadialGradient(colors: [Color(red: 0.15, green: 0.43, blue: 0.91), .clear],
                               center: UnitPoint(x: x, y: y), startRadius: 0, endRadius: 175)
                RadialGradient(colors: [Color(red: 0.74, green: 0.21, blue: 0.53), .clear],
                               center: UnitPoint(x: 1 - x, y: 1 - y), startRadius: 0, endRadius: 150)
            }
            .blur(radius: 14)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func musicCanvas() -> some View { modifier(MusicCanvas()) }
    func musicGlass(_ radius: CGFloat = 18, glow: Bool = false) -> some View {
        modifier(MusicGlass(radius: radius, glow: glow))
    }
}

struct MusicPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : (configuration.isPressed ? MusicMotion.press : MusicMotion.settle), value: configuration.isPressed)
    }
}

enum MusicMotion {
    static let settle = Animation.spring(response: 0.48, dampingFraction: 0.81)
    static let press = Animation.spring(response: 0.2, dampingFraction: 0.78)
}

private struct MusicArrival: ViewModifier {
    let axis: Axis
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let quiet = still
        let horizontal = axis == .horizontal
        content.scrollTransition(.interactive, axis: axis) { view, phase in
            let amount = quiet ? 0.0 : phase.value
            return view.scaleEffect(1 - 0.055 * abs(amount))
                .offset(x: horizontal ? -amount * 10 : 0, y: horizontal ? 0 : -amount * 12)
                .opacity(1 - 0.21 * abs(amount))
        }
    }
}

extension View {
    func musicArrival(axis: Axis = .vertical) -> some View {
        modifier(MusicArrival(axis: axis))
    }
}

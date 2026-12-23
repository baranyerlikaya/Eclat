import SwiftUI

/// Shared phase without invalidating the entire player at display frequency.
nonisolated struct LightClock {
    private var elapsed: TimeInterval = 0
    private var start: Date?
    var paused: Bool { start == nil }

    func time(at date: Date) -> TimeInterval {
        elapsed + (start.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    // Artwork, its reflection and the surrounding haze share one slow phase.
    // Keep the instrumental progress animation at its original speed.
    func flow(at date: Date) -> TimeInterval { time(at: date) * 0.30 }

    mutating func run(_ active: Bool, at date: Date) {
        elapsed = time(at: date)
        start = active ? date : nil
    }
}

extension EnvironmentValues {
    @Entry var lightClock: LightClock = LightClock()
    @Entry var playerLowPower: Bool = false
}

struct CoverGlow: View {
    let palette: Palette
    let radius: CGFloat
    @Environment(\.lightClock) private var clock
    @Environment(\.playerLowPower) private var lowPower
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let side = max(1, min(proxy.size.width, proxy.size.height))
            // Render the soft light at a bounded resolution even on a large Mac.
            let canvas = min(side * 1.6, lowPower ? 196.0 : 320.0)
            TimelineView(.animation(minimumInterval: lowPower ? 1.0 / 15 : 1.0 / 30, paused: clock.paused)) { tick in
                Rectangle().fill(.white)
                    .colorEffect(ShaderLibrary.coverCurrent(
                        .boundingRect, .float(Float(clock.flow(at: tick.date))), .float(Float(radius / side)),
                        .color(palette.lights[0]), .color(palette.lights[1]), .color(palette.lights[2])))
                    .id(palette.lights)
                    .transition(.opacity)
            }
            .frame(width: canvas, height: canvas)
            .scaleEffect(side * 1.6 / canvas)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.78), value: palette.lights)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

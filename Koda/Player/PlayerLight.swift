import SwiftUI

/// Shared phase without invalidating the entire player at display frequency.
nonisolated struct LightClock {
    private var elapsed: TimeInterval = 0
    private var start: Date?
    var paused: Bool { start == nil }

    func time(at date: Date) -> TimeInterval {
        elapsed + (start.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    // The background and title reflection share a phase.
    // Keep the instrumental progress animation at its original speed.
    func flow(at date: Date) -> TimeInterval { time(at: date) * 0.48 }

    mutating func run(_ active: Bool, at date: Date) {
        elapsed = time(at: date)
        start = active ? date : nil
    }
}

extension EnvironmentValues {
    @Entry var lightClock: LightClock = LightClock()
    @Entry var playerLowPower: Bool = false
}

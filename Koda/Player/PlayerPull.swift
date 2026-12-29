import Foundation

/// Decide once per touch. A sideways skip cannot turn into a dismissal mid-swipe.
nonisolated struct PlayerPull {
    enum Axis { case down, other }
    var axis: Axis?
    var distance: CGFloat = 0

    mutating func update(x: CGFloat, y: CGFloat) {
        if axis == nil { axis = y > abs(x) ? .down : .other }
        if axis == .down { distance = max(0, y) }
    }

    func shouldClose(height: CGFloat, projected: CGFloat) -> Bool {
        guard axis == .down, distance >= 18 else { return false }
        return distance >= min(108, height * 0.14) || projected > 180
    }
}

nonisolated enum PlayerPlacement {
    case bottom, dock, expanded

    static func fillsDisplay(window: CGRect, screen: CGRect, scale: CGFloat) -> Bool {
        guard !window.isEmpty, !screen.isEmpty else { return false }
        let tolerance = 1 / max(1, scale)
        return abs(window.minX - screen.minX) <= tolerance &&
            abs(window.minY - screen.minY) <= tolerance &&
            abs(window.maxX - screen.maxX) <= tolerance &&
            abs(window.maxY - screen.maxY) <= tolerance
    }

    static func resolve(canDock: Bool, collapsed: Bool, expanded: Bool) -> Self {
        if expanded { return .expanded }
        return canDock && !collapsed ? .dock : .bottom
    }
}

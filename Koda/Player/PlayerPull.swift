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

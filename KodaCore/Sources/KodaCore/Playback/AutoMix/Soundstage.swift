import Foundation

/// Stereo difference only. No delays, synthetic ambience or extra harmonics.
struct Soundstage {
    private var lowSide: Float = 0
    private var intensity: Float = 0
    private var amount: Float = 0
    private var power: Float = 0
    private var extra: Float = 0
    private let bass: Float
    private let average: Float
    private let step: Float

    init(rate: Double) {
        bass = Float(1 - exp(-2 * Double.pi * 175 / rate))
        average = Float(1 - exp(-1 / (0.4 * rate)))
        step = Float(1 / (0.05 * rate))
    }

    var active: Bool { amount > 0 }

    @inline(__always)
    mutating func frame(_ left: Float, _ right: Float, enabled: Bool, wide: Bool = false) -> (Float, Float) {
        if !enabled && amount == 0 { return (left, right) }
        amount = enabled ? min(1, amount + step) : max(0, amount - step)
        if amount == 0 {
            lowSide = 0
            power = 0
            extra = 0
            return (left, right)
        }
        let mid = (left + right) * 0.5
        let side = (left - right) * 0.5
        lowSide += bass * (side - lowSide)
        intensity = wide ? min(1, intensity + step) : max(0, intensity - step)
        let candidate = side + (0.35 + 0.45 * intensity) * (side - lowSide)
        // Bound the extra width to available sample headroom. Leave existing peaks alone.
        let room = max(abs(side), 1 - abs(mid))
        let wide = min(room, max(-room, candidate))
        let energy = mid * mid + side * side
        power += average * (energy - power)
        extra += average * (wide * wide - side * side - extra)
        // Compensate for added stereo energy over roughly 400 ms. Never boost gain.
        let gain = ((power + 1e-9) / (power + max(0, extra) + 1e-9)).squareRoot()
        let l = (mid + wide) * gain
        let r = (mid - wide) * gain
        return (left + amount * (l - left), right + amount * (r - right))
    }
}

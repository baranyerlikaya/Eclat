import Foundation

/// Stereo difference only. No delays, synthetic ambience or extra harmonics.
struct Soundstage {
    private var lowSide: Float = 0
    private var intensity: Float = 0
    private var amount: Float = 0
    private var power: Float = 0
    private var sidePower: Float = 0
    private var reserve: Float = 1
    private let release: Float
    private var extra: Float = 0
    private let bass: Float
    private let average: Float
    private let step: Float

    init(rate: Double) {
        release = Float(1 - exp(-1 / (0.18 * rate)))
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
            intensity = 0
            sidePower = 0
            reserve = 1
            power = 0
            extra = 0
            return (left, right)
        }
        let mid = (left + right) * 0.5
        let side = (left - right) * 0.5
        lowSide += bass * (side - lowSide)
        intensity = wide ? min(1, intensity + step) : max(0, intensity - step)
        let energy = mid * mid + side * side
        power += average * (energy - power)
        sidePower += average * (side * side - sidePower)
        // Avoid widening already diffuse or hard-panned sections in Natural.
        let balance = min(1, max(0, (0.50 - sidePower / (power + 1e-9)) * 4))
        let natural: Float = 0.35 * balance
        let delta = (natural + (0.8 - natural) * intensity) * (side - lowSide)
        // Reduce the added side signal on peaks and recover slowly. This avoids
        // repeatedly flattening individual wave crests during loud passages.
        let room = max(abs(side), 1 - abs(mid))
        reserve += release * (1 - reserve)
        if abs(side + delta * reserve) > room && abs(delta) > 1e-9 {
            let edge = delta > 0 ? room : -room
            reserve = min(reserve, max(0, (edge - side) / delta))
        }
        let scale = 0.60 + 0.40 * (reserve + (1 - reserve) * intensity)
        let change = delta * scale
        let available = max(0, room - (change >= 0 ? side : -side))
        // A soft knee on the added component preserves the dry signal.
        let knee = 0.65 * available
        let excess = max(0, abs(change) - knee)
        let margin = available - knee
        let soft = knee + margin * (excess / max(1e-12, margin + excess))
        let adjusted = excess > 0 ? (change < 0 ? -soft : soft) : change
        let wide = min(room, max(-room, side + adjusted + intensity * (change - adjusted)))
        extra += average * (wide * wide - side * side - extra)
        // Compensate for added stereo energy over roughly 400 ms. Never boost gain.
        let gain = ((power + 1e-9) / (power + max(0, extra) + 1e-9)).squareRoot()
        let l = (mid + wide) * gain
        let r = (mid - wide) * gain
        return (left + amount * (l - left), right + amount * (r - right))
    }
}

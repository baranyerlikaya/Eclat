import Foundation
import Testing
@testable import KodaCore

struct SoundstageTests {
    @Test func naturalLeavesHardPansAlone() {
        var stage = Soundstage(rate: 48000)
        var bleed: Float = 0
        for i in 0..<48000 {
            let pair = stage.frame(Float(sin(Double(i))) * 0.7, 0, enabled: true)
            bleed = max(bleed, abs(pair.1))
        }
        #expect(bleed < 0.0001)
    }

    @Test func monoAndBypass() {
        var stage = Soundstage(rate: 48000)
        for i in 0..<4800 {
            let x = Float(sin(Double(i))) * 0.8
            let pair = stage.frame(x, x, enabled: true)
            #expect(pair.0 == x && pair.1 == x)
        }
        for _ in 0..<3000 { _ = stage.frame(0.5, -0.25, enabled: false) }
        #expect(!stage.active)
        let dry = stage.frame(-0.7, 0.3, enabled: false)
        #expect(dry.0 == -0.7 && dry.1 == 0.3)
    }

    @Test func wideIncreasesSeparation() {
        var natural = Soundstage(rate: 48000)
        var wide = Soundstage(rate: 48000)
        var a: Float = 0, b: Float = 0
        for i in 0..<48000 {
            let m = Float(sin(Double(i) * 0.04)) * 0.3
            let s = Float(sin(Double(i) * 0.30)) * 0.1
            let x = natural.frame(m + s, m - s, enabled: true)
            let y = wide.frame(m + s, m - s, enabled: true, wide: true)
            if i >= 24000 {
                a += abs(x.0 - x.1)
                b += abs(y.0 - y.1)
            }
        }
        #expect(b > a * 1.15)
    }

    @Test func stereoEnergyAndPeak() {
        var stage = Soundstage(rate: 44100)
        var before = 0.0, after = 0.0, difference = 0.0
        var peak: Float = 0
        for i in 0..<88200 {
            let t = Double(i) * 2 * Double.pi / 44100
            let mid = Float(0.6 * sin(440 * t))
            let side = Float(0.4 * sin(2100 * t))
            let (l, r) = stage.frame(mid + side, mid - side, enabled: true)
            peak = max(peak, abs(l), abs(r))
            if i >= 44100 {
                before += Double(mid * mid + side * side)
                after += Double(l * l + r * r) / 2
                difference += Double((l - r) * (l - r)) / 4
            }
        }
        #expect(peak <= 1.000001)
        #expect(abs(10 * log10(after / before)) < 0.1)
        #expect(difference > 44100 * 0.08 * 1.1)
    }
}

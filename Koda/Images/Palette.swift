import KodaCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Colours taken from a cover, for the player background and tinted buttons.
struct Palette: Equatable, Sendable {
    /// Nine colours in reading order, one per cell of the cover shrunk to 3×3; the points of a 3×3 mesh.
    var mesh: [Color]
    /// The most colourful of them, brightened enough to read as a button.
    var accent: Color
    /// Whether the background is light enough to need dark text.
    var isLight: Bool
    /// Independent from the darkened mesh. Keep near-neutral artwork silver.
    var lights: [Color] = [.white, .gray, .white]

    static let fallback = Palette(
        mesh: Array(repeating: Color(white: 0.035), count: 9),
        accent: .accentColor,
        isLight: false)
}

enum PaletteExtractor {
    static func palette(for image: PlatformImage, videoThumbnail: Bool = false) -> Palette {
        guard let cg = image.cgImage else { return .fallback }
        // The cover drawn into 3×3 pixels averages each region of it.
        var pixels = [UInt8](repeating: 0, count: 9 * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: 3, height: 3, bitsPerComponent: 8, bytesPerRow: 12,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            // Match ArtworkView's square crop, excluding black bars on video thumbnails.
            let width = CGFloat(cg.width), height = CGFloat(cg.height)
            let side = min(width, height)
            let scale = 3 / (videoThumbnail && abs(width / height - 4.0 / 3.0) < 0.02 ? side * 0.75 : side)
            let rect = CGRect(x: (3 - width * scale) / 2, y: (3 - height * scale) / 2,
                              width: width * scale, height: height * scale)
            ctx.draw(cg, in: rect)
            return true
        }
        guard drawn else { return .fallback }

        var colors: [PlatformColor] = []
        for i in 0..<9 {
            let r = CGFloat(pixels[i * 4]) / 255, g = CGFloat(pixels[i * 4 + 1]) / 255, b = CGFloat(pixels[i * 4 + 2]) / 255
            colors.append(PlatformColor(red: r, green: g, blue: b, alpha: 1))
        }
        // Darken for white text; a pale cover still reads as itself, only deeper.
        let mesh = colors.map { color -> Color in
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            return Color(hue: h, saturation: min(1, s * 1.15), brightness: min(v, 0.62) * 0.85 + 0.05)
        }
        let vivid = colors.max { saturation($0) * brightness($0) < saturation($1) * brightness($1) } ?? colors[4]
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        vivid.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let accent = s < 0.15 ? Color.white : Color(hue: h, saturation: min(0.85, max(s, 0.45)), brightness: max(v, 0.85))
        // Pick highlights from opposite sides, preserving the artwork's hue.
        func light(_ indices: [Int]) -> Color {
            let sample = indices.map { colors[$0] }.max {
                (0.3 + saturation($0)) * brightness($0) < (0.3 + saturation($1)) * brightness($1)
            } ?? vivid
            var hue: CGFloat = 0, sat: CGFloat = 0, value: CGFloat = 0, alpha: CGFloat = 0
            sample.getHue(&hue, saturation: &sat, brightness: &value, alpha: &alpha)
            return Color(hue: hue, saturation: sat < 0.12 ? 0 : min(0.94, sat * 1.25),
                         brightness: 0.62 + 0.38 * value)
        }
        return Palette(mesh: mesh, accent: accent, isLight: false,
                       lights: [accent, light([2, 5, 8, 7]), light([0, 1, 3, 6])])
    }

    private static func saturation(_ c: PlatformColor) -> CGFloat {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return s
    }

    private static func brightness(_ c: PlatformColor) -> CGFloat {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return v
    }
}

/// Loads the palette of `artwork`, keeping the previous one until the new one is ready.
@MainActor
@Observable
final class PaletteModel {
    private(set) var palette: Palette = .fallback
    private var loadedFor: URL?
    @ObservationIgnored private var requested: URL?
    /// The size a cover is read at for its colours; what's fetched ahead for them asks the same.
    nonisolated static let pixels = 200

    func load(_ artwork: Artwork?) async {
        let url = artwork?.url(pixels: Self.pixels)
        requested = url
        if let url, url == loadedFor { return }
        var next = Palette.fallback
        var success = false
        if let url, let image = await ImagePipeline.shared.image(url, pixels: Self.pixels) {
            guard requested == url, !Task.isCancelled else { return }
            next = PaletteExtractor.palette(for: image, videoThumbnail: url.host()?.contains("ytimg.com") == true)
            success = true
        }
        guard requested == url, !Task.isCancelled else { return }
        loadedFor = success ? url : nil
        withAnimation(.easeInOut(duration: 0.8)) { palette = next }
    }
}

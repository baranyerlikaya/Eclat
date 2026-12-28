import KodaCore
import SwiftUI

/// Cover art at a fixed size: square, rounded, or a circle for artists.
///
/// A video thumbnail (16:9) is cropped to the square, so every row and card
/// keeps the same shape whatever YouTube served.
struct ArtworkView: View {
    var artwork: Artwork?
    var size: CGFloat
    var cornerRadius: CGFloat = 8
    var circle = false
    /// Fill whatever frame it is given instead of `size`, which then only sets the pixels loaded.
    var fillsFrame = false
    var dissolvesChanges = false

    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: PlatformImage?

    private var pixels: Int { Int((size * scale).rounded(.up)) }
    private var url: URL? {
        let bucket = [120, 240, 480, 720, 1080].first { $0 >= pixels } ?? pixels
        return artwork?.url(pixels: bucket)
    }

    private struct LoadKey: Equatable {
        var url: URL?
        var pixels: Int
    }

    var body: some View {
        // The frame is laid out by a plain shape; the image is an overlay cropped to it. A
        // scaled-to-fill image laid out directly reports its own, wider size, which pushed a
        // video's 16:9 thumbnail out past the frame's leading edge.
        Rectangle()
            .fill(.quaternary)
            .overlay {
                if image == nil {
                    Image(systemName: circle ? "music.mic" : "music.note")
                        .font(.scaledSystem(size: size * 0.3, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .overlay {
                if let image {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                        // A video's thumbnail is 4:3 with the 16:9 picture letterboxed inside: enlarged
                        // to the picture's height, the bars fall outside the square instead of edging it.
                        .scaleEffect(isLetterboxed(image) ? 4.0 / 3.0 : 1)
                        .id(dissolvesChanges ? ObjectIdentifier(image) : nil)
                        .transition(dissolvesChanges ? .coverFocus : .opacity)
                }
            }
            .frame(width: fillsFrame ? nil : size, height: fillsFrame ? nil : size)
            .frame(maxWidth: fillsFrame ? .infinity : nil, maxHeight: fillsFrame ? .infinity : nil)
            .clipShape(shape)
        // A hairline so a white cover keeps its edge on a white page. Black, and only in light
        // mode: drawn in the primary colour it was a bright ring around dark covers in dark mode.
        .overlay {
            if colorScheme == .light { shape.strokeBorder(.black.opacity(0.08), lineWidth: 0.5) }
        }
        .task(id: LoadKey(url: url, pixels: pixels)) {
            guard let url else {
                image = nil
                return
            }
            if let hit = ImagePipeline.shared.cached(url, pixels: pixels) {
                display(hit, cached: true)
                return
            }
            if !dissolvesChanges { image = nil }
            let loaded = await ImagePipeline.shared.image(url, pixels: pixels)
            guard !Task.isCancelled else { return }
            display(loaded, cached: false)
        }
        .accessibilityHidden(true)
    }

    private func display(_ next: PlatformImage?, cached: Bool) {
        if dissolvesChanges, image != nil, next != nil {
            withAnimation(.smooth(duration: 0.32)) { image = next }
        } else if cached {
            image = next
        } else {
            withAnimation(.easeOut(duration: 0.2)) { image = next }
        }
    }

    /// YouTube's video thumbnails (i.ytimg.com) come 4:3, with black bars above and below the picture.
    private func isLetterboxed(_ image: PlatformImage) -> Bool {
        guard let host = url?.host(), host.contains("ytimg.com"), image.size.height > 0 else { return false }
        return abs(image.size.width / image.size.height - 4.0 / 3.0) < 0.02
    }

    private var shape: AnyInsettableShape {
        circle ? AnyInsettableShape(Circle()) : AnyInsettableShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// A type-erased insettable shape, so one view can be clipped by a circle or a rounded square.
nonisolated struct AnyInsettableShape: InsettableShape {
    private let pathBuilder: @Sendable (CGRect) -> Path
    private let insetBuilder: @Sendable (CGFloat) -> AnyInsettableShape

    init<S: InsettableShape>(_ shape: S) {
        pathBuilder = { shape.path(in: $0) }
        insetBuilder = { AnyInsettableShape(shape.inset(by: $0)) }
    }

    func path(in rect: CGRect) -> Path { pathBuilder(rect) }
    func inset(by amount: CGFloat) -> AnyInsettableShape { insetBuilder(amount) }
}

private struct CoverFocus: ViewModifier {
    let zoom: CGFloat
    let blur: CGFloat

    func body(content: Content) -> some View {
        content.scaleEffect(zoom).blur(radius: blur)
    }
}

private extension AnyTransition {
    static var coverFocus: AnyTransition {
        let sharp = CoverFocus(zoom: 1, blur: 0)
        return .asymmetric(
            insertion: .modifier(active: CoverFocus(zoom: 1.13, blur: 12), identity: sharp),
            removal: .modifier(active: CoverFocus(zoom: 1.06, blur: 18), identity: sharp)
        ).combined(with: .opacity)
    }
}

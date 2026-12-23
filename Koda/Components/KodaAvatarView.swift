import SwiftUI

/// A blank portrait sculpted from two pieces of clear glass.
struct GlassPortrait: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(.clear).glassEffect(.clear, in: Circle())
            VStack(spacing: size * 0.045) {
                Circle()
                    .fill(.primary.opacity(0.16))
                    .frame(width: size * 0.31, height: size * 0.31)
                    .glassEffect(.clear, in: Circle())
                Ellipse()
                    .fill(.primary.opacity(0.16))
                    .frame(width: size * 0.64, height: size * 0.46)
                    .glassEffect(.clear, in: Ellipse())
            }
            .offset(y: size * 0.135)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

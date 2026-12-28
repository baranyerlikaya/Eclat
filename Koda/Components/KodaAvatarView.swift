import SwiftUI

struct GlassPortrait: View {
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Circle()
            .fill(scheme == .light ? Color(red: 0.86, green: 0.91, blue: 0.98) : Color(white: 0.22))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "person.fill")
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: size * 0.54, weight: .medium))
                    .foregroundStyle(scheme == .light ? Color(red: 0.08, green: 0.16, blue: 0.28) : .white)
            }
            .accessibilityHidden(true)
    }
}

import KodaCore
import SwiftUI

/// The bar above the tabs: what is playing, play/pause and skip. A tap opens Now Playing.
///
/// When the tab bar shrinks on scroll the system moves the accessory inline
/// beside it, where there is room for less, so the subtitle and skip go.
struct MiniPlayer: View {
    let open: () -> Void
    @Environment(Player.self) private var player
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var isInline: Bool { placement == .inline }

    /// How far the song has been dragged sideways; past `skipDistance` it skips.
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.24)))
    private var dragX: CGFloat = 0
    @State private var skips = 0
    private static let skipDistance: CGFloat = 64

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                ArtworkView(artwork: player.current?.artwork, size: isInline ? 24 : 30, cornerRadius: isInline ? 6 : 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text(player.current?.title ?? "Not Playing")
                        .font(.scaled(.subheadline).weight(.semibold))
                        .lineLimit(1)
                    if !isInline, let artist = player.current?.artistLine {
                        Text(artist)
                            .font(.scaled(.caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: player.current?.id)
            .scaleEffect(reduceMotion ? 1 : 1 - min(abs(dragX) / 1600, 0.045))
            .offset(x: dragX)
            .opacity(1 - min(abs(dragX) / 160, 0.6))
            .contentShape(.rect)
            .simultaneousGesture(swipe)
            .clipped()

            PlayPauseButton(size: 20)
            if !isInline {
                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.scaledSystem(size: 18))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(MusicPress())
                .disabled(player.current == nil)
                .accessibilityLabel("Next")
            }
        }
        .padding(.leading, isInline ? 8 : 12)
        .padding(.trailing, 8)
        .contentShape(.rect)
        .onTapGesture {
            guard player.current != nil else { return }
            open()
        }
        .sensoryFeedback(.impact(weight: .light), trigger: skips)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open Now Playing") { open() }
        .accessibilityAction(named: "Previous Song") { player.previous() }
        .accessibilityAction(named: "Next Song") { player.next() }
    }

    /// Swipe the song left for the next one, right for the one before, as Music's mini player does.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($dragX) { value, offset, _ in
                let x = value.translation.width
                guard player.current != nil, abs(x) > abs(value.translation.height) * 1.5 else {
                    offset = 0
                    return
                }
                offset = max(-96, min(96, x))
            }
            .onEnded { value in
                let x = value.translation.width
                let projected = value.predictedEndTranslation.width
                guard player.current != nil, abs(x) > abs(value.translation.height) * 1.5,
                      abs(x) >= Self.skipDistance || (abs(x) > 24 && x.sign == projected.sign && abs(projected) > 128)
                else { return }
                skips += 1
                if x < 0 { player.next() } else { player.previous() }
            }
    }
}

/// Play/pause; while the song loads a ring circles it and the glyph dims, so the
/// button still says what a tap will do.
struct PlayPauseButton: View {
    var size: CGFloat
    @Environment(Player.self) private var player
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            player.togglePlayPause(from: "the play button")
        } label: {
            ZStack {
                Image(systemName: player.wantsToPlay ? "pause.fill" : "play.fill")
                    .font(.scaledSystem(size: player.isBuffering ? size * 0.72 : size))
                    .opacity(player.isBuffering ? 0.75 : 1)
                    .contentTransition(.symbolEffect(.replace.downUp))
                if player.isBuffering {
                    BufferingRing(lineWidth: size > 30 ? 3 : 2)
                        .padding(size > 30 ? 4 : 3)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .frame(width: size * 1.8, height: size * 1.8)
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: player.isBuffering)
            .contentShape(.rect)
        }
        .buttonStyle(MusicPress())
        .disabled(player.current == nil)
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .accessibilityLabel(player.wantsToPlay ? "Pause" : "Play")
        .accessibilityValue(player.isBuffering ? "Loading" : "")
    }
}

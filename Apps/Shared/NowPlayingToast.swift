// The toast naming the menu track that just started, at the bottom left over every screen, as
// SovEmu.Android's `NowPlaying.kt` (its sizes in dp: points on a phone, 1.5 points each on a TV).
import SwiftUI
import SovEmuKit

/// Points per Android dp: a TV is laid out at 1.5 points to the dp, a phone at one.
private let unit = onTV(1, tv: 1.5)

/// A small toast naming the menu track that just started: its title, and its artist when it has
/// one. It slides in and fades out by itself after a few seconds; it never takes a touch or focus.
struct NowPlayingToast: View {
    let track: MenuTrack
    /// How long it stays.
    private static let shown: Duration = .seconds(4)
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12 * unit) {
            Image(systemName: "music.note").accessibilityHidden(true)
                .font(.sov(16 * unit, .semibold))
                .foregroundStyle(Sov.accent)
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .font(.sov(14 * unit, .medium))
                    .foregroundStyle(Sov.slate100)
                if let artist = track.shownArtist {
                    Text(artist)
                        .font(.sov(12 * unit))
                        .foregroundStyle(Sov.slate400)
                }
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 16 * unit)
        .padding(.vertical, 10 * unit)
        .frame(maxWidth: 360 * unit, alignment: .leading)
        .background(Sov.overlay, in: RoundedRectangle(cornerRadius: 16 * unit, style: .circular))
        .overlay(RoundedRectangle(cornerRadius: 16 * unit, style: .circular).strokeBorder(Sov.hairline, lineWidth: 1 * unit))
        .padding(16 * unit)
        .opacity(visible ? 1 : 0)
        .offset(x: visible || reduceMotion ? 0 : -12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(track.shownArtist.map { "Now playing: \(track.title) by \($0)" } ?? "Now playing: \(track.title)")
        .task {
            withAnimation(.easeOut(duration: 0.4)) { visible = true }
            try? await Task.sleep(for: Self.shown)
            withAnimation(.easeIn(duration: 0.5)) { visible = false }
        }
    }
}

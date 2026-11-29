// The toast naming the menu track that just started, at the bottom left over every screen.
import SwiftUI
import SovEmuKit

/// A small toast naming the menu track that just started: its title, and its artist when it has
/// one. It slides in and fades out by itself after a few seconds; it never takes a touch or focus.
struct NowPlayingToast: View {
    let track: MenuTrack
    /// How long it stays.
    private static let shown: Duration = .seconds(4)
    @State private var visible = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(red: 0x41 / 255, green: 0x69 / 255, blue: 0xE1 / 255))
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                if let artist = track.shownArtist {
                    Text(artist)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(white: 0.65))
                }
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 360, alignment: .leading)
        .background(.black.opacity(0.95), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.15), lineWidth: 1))
        .padding(16)
        .opacity(visible ? 1 : 0)
        .offset(x: visible ? 0 : -12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(track.shownArtist.map { "Now playing: \(track.title) by \($0)" } ?? "Now playing: \(track.title)")
        .task {
            withAnimation(.easeOut(duration: 0.4)) { visible = true }
            try? await Task.sleep(for: Self.shown)
            withAnimation(.easeIn(duration: 0.5)) { visible = false }
        }
    }
}

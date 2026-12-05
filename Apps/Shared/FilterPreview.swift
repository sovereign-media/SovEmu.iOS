// The display filter page's preview, as SovEmu.Android's (`FilterPreviewBox.kt`) and the web
// client's: the paused game drawn with the filter under the focus, before it is chosen.
import SovEmuKit
import SwiftUI

/// The game's last frame (`source`'s, the paused game) drawn with `filter`: the middle of the
/// picture as big as the game is drawn on screen, so scanlines, a CRT's mask and an LCD's grid
/// look as they will, which a picture shrunk to fit would hide.
struct FilterPreview: View {
    let source: MetalVideoView
    let filter: DisplayFilter
    /// Its width; its height is three quarters of it.
    var width: CGFloat

    /// Android's 10 dp corner and 1 dp edge (`FilterPreviewBox`), in points: 1.5 to the dp on a TV.
    #if os(tvOS)
    private static let unit: CGFloat = 1.5
    #else
    private static let unit: CGFloat = 1
    #endif

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10 * Self.unit, style: .circular)
        Still(source: source, filter: filter)
            .frame(width: width, height: width * 3 / 4)
            // Black behind the picture, as Android's, where the game draws narrower than the box.
            .background(.black)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Sov.edge, lineWidth: 1 * Self.unit))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private struct Still: UIViewRepresentable {
        let source: MetalVideoView
        let filter: DisplayFilter

        func makeUIView(context: Context) -> MetalVideoView {
            let view = MetalVideoView(frame: .zero)
            view.drawnSize = source.bounds.size
            view.filter = filter
            if let frame = source.lastFrame() { view.show(frame) }
            return view
        }

        func updateUIView(_ view: MetalVideoView, context: Context) {
            view.drawnSize = source.bounds.size
            view.filter = filter
        }
    }
}

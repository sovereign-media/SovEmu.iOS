// Motion with Reduce Motion on (Settings → Accessibility → Motion), SovEmu.iOS#96: what slides
// fades instead, and nothing moves by itself. SovEmu.Android and SovEmu.Web have no counterpart
// yet (Android's "Remove animations", the web's `prefers-reduced-motion`).
import SwiftUI

extension View {
    /// A panel or drawer coming in from `edge`: sliding in, or with Reduce Motion on, fading in
    /// where it stops.
    func slidesIn(from edge: Edge = .trailing) -> some View {
        modifier(SlideIn(edge: edge))
    }
}

private struct SlideIn: ViewModifier {
    let edge: Edge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity : .move(edge: edge))
    }
}

/// `animation`, or none with Reduce Motion on: for a scroll the app makes itself, which then
/// jumps rather than glides.
func motion(_ animation: Animation, reduced: Bool) -> Animation? {
    reduced ? nil : animation
}

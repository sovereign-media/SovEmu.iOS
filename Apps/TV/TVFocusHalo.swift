// The focus halo and the text styles every Apple TV screen uses, ported from SovEmu.Android's
// design system (`:common:designsystem` FocusHalo.kt and Ui.kt's `SovType`, SovEmu.Android#184
// and #185), at Android TV's sizes (1 dp = 1.5 points).
import SwiftUI

// MARK: - Focus halo

/// The halo's measures: a gap in the page's colour, an accent ring and a soft accent glow, all
/// outside the control. The white ring it replaces was drawn on the control's own edge and
/// vanished on light artwork; the gap keeps the ring apart from whatever the control shows.
enum FocusHalo {
    /// A lighter tint of `Sov.accent`: the accent itself is too dark to find from the sofa.
    static let ring = Color(hex: 0x5B7FF0)
    static let ringWidth: CGFloat = 3 * dp
    static let gap: CGFloat = 4 * dp
    static let glow: CGFloat = 8 * dp
    /// How far the halo reaches outside the control, so a layout can leave room for it.
    static let reach: CGFloat = gap + ringWidth + glow
    /// The glow's bands, inner to outer: drawn as outlines, never a blur (as on Android).
    static let glowAlphas: [Double] = [0.32, 0.18, 0.08, 0.03]
}

extension View {
    /// Draws the focus halo around this view while `focused`, outside its bounds. `corner` is the
    /// control's corner radius in points; a pill passes half its height or more (it is capped at
    /// half the shorter side).
    func focusHalo(_ focused: Bool, corner: CGFloat) -> some View {
        overlay {
            if focused { FocusHaloView(corner: corner) }
        }
    }
}

private struct FocusHaloView: View {
    let corner: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let radius = min(corner, min(geometry.size.width, geometry.size.height) / 2)
            let glowBand = FocusHalo.glow / CGFloat(FocusHalo.glowAlphas.count)
            ZStack {
                ForEach(FocusHalo.glowAlphas.indices, id: \.self) { i in
                    // Each band overlaps the next by half a point, or anti-aliasing leaves a seam.
                    band(FocusHalo.ring.opacity(FocusHalo.glowAlphas[i]),
                         from: FocusHalo.gap + FocusHalo.ringWidth + CGFloat(i) * glowBand,
                         width: glowBand, stroke: glowBand + 0.5, radius: radius)
                }
                band(FocusHalo.ring, from: FocusHalo.gap, width: FocusHalo.ringWidth,
                     stroke: FocusHalo.ringWidth, radius: radius)
                band(Sov.surface, from: 0, width: FocusHalo.gap, stroke: FocusHalo.gap, radius: radius)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A rounded band `from` the control's edge outwards, `width` wide, concentric with its corners.
    private func band(_ color: Color, from: CGFloat, width: CGFloat, stroke: CGFloat, radius: CGFloat) -> some View {
        let d = from + width / 2
        return RoundedRectangle(cornerRadius: radius + d, style: .circular)
            .stroke(color, lineWidth: stroke)
            .padding(-d)
    }
}

// MARK: - Text styles

/// The app's text styles by role, as Android's `SovType`: a screen picks the role, not a size.
/// Display text (a game panel's title, the hero, an art tile's stand-in, the stats overlay) keeps
/// its own size.
enum TVType {
    /// A TV screen's title ("Account", a system's name).
    static let screenTitle = Font.sov(30 * dp, .bold)
    /// A question's, a sheet's or a sign-in card's title ("Quit SovEmu?").
    static let dialogTitle = Font.sov(20 * dp, .bold)
    /// A drawer's or a panel's heading ("Filters", "Settings").
    static let panelTitle = Font.sov(18 * dp, .semibold)
    /// A list or settings row's label.
    static let rowLabel = Font.sov(16 * dp, .semibold)
    /// The line under a row's label (13/20).
    static let rowHint = Font.sov(13 * dp)
    static let rowHintSpacing: CGFloat = 7 * dp
    /// Running text: a description, a help line (14/21).
    static let body = Font.sov(14 * dp)
    static let bodySpacing: CGFloat = 7 * dp
    /// A card's caption under its title, a value beside a label (12/18).
    static let caption = Font.sov(12 * dp)
    static let captionSpacing: CGFloat = 6 * dp
}

/// A page's side margin on a TV (Android's `pageEdge()` where the screen is wide).
let pageEdge: CGFloat = 32 * dp

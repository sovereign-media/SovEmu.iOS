// Roboto for every text, as SovEmu.Android's designsystem `Font.kt` (SovEmu.Android#186), so a
// TV reads the same whichever app it runs. The font is Google's variable Roboto, bundled in
// Apps/Shared/Fonts (SIL OFL 1.1, Roboto-OFL.txt beside it) and registered by `UIAppFonts` in
// project.yml.
import SwiftUI
import UIKit

/// The bundled Roboto's faces. A variable font registered through `UIAppFonts` shows each of its
/// named instances as a font of its own (`Roboto-Bold`, ...), so a weight is picked by name:
/// `Font.custom("Roboto", ...).weight(...)` happens to work on tvOS 27 too, but nothing promises
/// it on every OS a variable font runs on, and a named instance always renders as itself.
enum Roboto {
    /// Whether the font registered, checked once: when it didn't (a bundle without it), text
    /// falls back to the system font at the same size and weight rather than to a regular SF.
    static let isAvailable = UIFont(name: name(.regular), size: 12) != nil

    /// The PostScript name of the named instance nearest `weight` (Roboto has no wght beyond
    /// Thin to Black, so heavy is ExtraBold, its 800).
    static func name(_ weight: Font.Weight) -> String {
        switch weight {
        case .ultraLight: "Roboto-ExtraLight"
        case .thin: "Roboto-Thin"
        case .light: "Roboto-Light"
        case .medium: "Roboto-Medium"
        case .semibold: "Roboto-SemiBold"
        case .bold: "Roboto-Bold"
        case .heavy: "Roboto-ExtraBold"
        case .black: "Roboto-Black"
        default: "Roboto-Regular"
        }
    }
}

extension Font {
    /// Roboto at a fixed size, in place of `.system(size:weight:)`: fixed as that one is, since
    /// the app's sizes are Android's dp at 1.5 points and must not move with the text size.
    static func sov(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        guard Roboto.isAvailable else { return .system(size: size, weight: weight) }
        return .custom(Roboto.name(weight), fixedSize: size)
    }

    /// Roboto at a text style's size and weight, in place of `.headline`, `.caption`, ...: it
    /// keeps scaling with the style (Dynamic Type) as the system's does. With no `weight`, the
    /// style's own (a headline is semibold, on tvOS a title medium).
    static func sov(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font {
        let preferred = UIFont.preferredFont(forTextStyle: style.uiKit)
        let weight = weight ?? preferred.sovWeight
        guard Roboto.isAvailable else { return .system(style, weight: weight) }
        return .custom(Roboto.name(weight), size: preferred.pointSize, relativeTo: style)
    }
}

private extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

private extension UIFont {
    /// The weight of a system text style's font, as SwiftUI's weight nearest it.
    var sovWeight: Font.Weight {
        let traits = fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        let w = traits?[.weight] as? CGFloat ?? 0
        let weights: [(CGFloat, Font.Weight)] = [
            (UIFont.Weight.ultraLight.rawValue, .ultraLight), (UIFont.Weight.thin.rawValue, .thin),
            (UIFont.Weight.light.rawValue, .light), (UIFont.Weight.regular.rawValue, .regular),
            (UIFont.Weight.medium.rawValue, .medium), (UIFont.Weight.semibold.rawValue, .semibold),
            (UIFont.Weight.bold.rawValue, .bold), (UIFont.Weight.heavy.rawValue, .heavy),
            (UIFont.Weight.black.rawValue, .black),
        ]
        return weights.min { abs($0.0 - w) < abs($1.0 - w) }?.1 ?? .regular
    }
}

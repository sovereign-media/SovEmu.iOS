import SovEmuKit
import SwiftUI

/// SovEmu.Web's theme (src/styles/global.css) and Tailwind's slate greys, as the Android app's `Sov`.
enum Sov {
    static let surface = Color(hex: 0x0B0D12)
    static let panel = Color(hex: 0x151922)
    static let edge = Color(hex: 0x2A3142)
    static let accent = Color(hex: 0x4169E1)
    static let slate100 = Color(hex: 0xF1F5F9)
    static let slate200 = Color(hex: 0xE2E8F0)
    static let slate300 = Color(hex: 0xCBD5E1)
    static let slate400 = Color(hex: 0x94A3B8)
    static let slate500 = Color(hex: 0x64748B)
    static let slate950 = Color(hex: 0x020617)
    static let red300 = Color(hex: 0xFCA5A5)
    static let red400 = Color(hex: 0xF87171)
    static let red500 = Color(hex: 0xEF4444)
    static let red700 = Color(hex: 0xB91C1C)
    static let amber200 = Color(hex: 0xFDE68A)
    static let amber500 = Color(hex: 0xF59E0B)
    static let emerald400 = Color(hex: 0x34D399)
    static let blue900 = Color(hex: 0x1E3A8A)
    /// For drawings (the controller diagrams), never text: muted text is `slate400`.
    static let muted = Color(hex: 0x8B93A7)

    // MARK: Roles
    // One value each, as Android's `Sov` (SovEmu.Android#184), so a screen never picks its own
    // grey or alpha.

    /// The top of the signed-out screens' gradient, and of the empty hero's glow.
    static let backdrop = Color(hex: 0x1E2A4A)
    /// Thin borders and dividers on the dark ground; `edge` is the opaque one, for dialogs.
    static let hairline = Color.white.opacity(0.1)
    /// A focused control's or row's fill, under its focus halo.
    static let focusFill = Color.white.opacity(0.1)
    /// Bars and panels the page shows through: the dock, the chip strip, the Account panels.
    static let glass = surface.opacity(0.9)
    /// Side panels and drawers over the page.
    static let sheet = surface.opacity(0.96)
    /// Behind a sheet or a drawer, the page still showing (Android's `SCRIM_ALPHA`).
    static let scrim = Color.black.opacity(0.6)
    /// Behind a question (Quit, no controller) or a full-screen page over a game.
    static let dialogScrim = Color.black.opacity(0.7)
    /// A black chip over a game or artwork: a toast, a notice, the track playing.
    static let overlay = Color.black.opacity(0.85)
    /// A small label over artwork or a game: a disc count, a chip in a corner.
    static let badge = Color.black.opacity(0.7)
    /// A failure's box, behind its `red300` text.
    static let errorFill = red500.opacity(0.15)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// `linear-gradient(145deg, c, color-mix(c [mix]%, black))`, the web's card fill.
func tile(_ c: Color, mix: Double = 0.3) -> LinearGradient {
    LinearGradient(colors: [c, c.mix(with: .black, by: 1 - mix)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// The system's coloured badge ("SNES").
struct SystemBadge: View {
    let short: String
    let colour: Color
    var large = false

    var body: some View {
        Text(short)
            .font(.sov(large ? 14 : 12, .black))
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 10 : 8).padding(.vertical, large ? 4 : 2)
            .background(colour, in: RoundedRectangle(cornerRadius: large ? 8 : 6, style: .circular))
    }
}

/// A Lucide icon (`Lucide`, Lucide.xcassets), the one the web and Android apps draw in the same
/// place: Lucide's 24-unit square at `size` points, its 2-unit strokes in the foreground style.
/// Hidden from VoiceOver: whatever it stands beside says what it means.
struct LucideIcon: View {
    let icon: Lucide
    let size: CGFloat

    init(_ icon: Lucide, size: CGFloat) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        Image(icon.rawValue)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension Label where Title == Text, Icon == LucideIcon {
    /// A label with a Lucide icon, as big as Android's in a button (18 dp) unless told.
    init(_ title: String, icon: Lucide, size: CGFloat = onTV(18, tv: 18 * 1.5)) {
        self.init { Text(title) } icon: { LucideIcon(icon, size: size) }
    }
}

/// A row's title with its icon ("Continue playing").
struct SectionTitle: View {
    let title: String
    let symbol: Lucide

    var body: some View {
        HStack(spacing: 8) {
            LucideIcon(symbol, size: 20).foregroundStyle(Sov.slate400)
            Text(title).font(.sov(18, .bold)).foregroundStyle(.white).lineLimit(1)
        }
    }
}

/// The uppercase label over a section ("SAVES", "GENRE").
struct Eyebrow: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased()).font(.sov(12, .semibold)).kerning(1.2).foregroundStyle(Sov.slate500)
    }
}

/// Text with a border round every letter, so it reads over any picture, as SovEmu.Android's
/// `OutlinedText`: copies of the text in `outline`, `reach` points out on every side, under the
/// text itself. Android strokes each letter `width` across and half shows, so `reach` is half
/// its width.
struct OutlinedText: View {
    let text: String
    var colour: Color = .white
    let font: Font
    var lineLimit: Int?
    var lineSpacing: CGFloat = 0
    var reach: CGFloat
    var outline: Color = .black

    /// Sixteen directions: few enough to draw each frame, enough that a diagonal leaves no gap.
    private static let directions = (0..<16).map { i in
        let angle = Double(i) * .pi / 8
        return CGSize(width: cos(angle), height: sin(angle))
    }

    var body: some View {
        let label = Text(text).font(font).lineSpacing(lineSpacing).lineLimit(lineLimit)
        label.foregroundStyle(colour)
            .background {
                // Proposed the text's own size, so every copy wraps where the text does.
                ZStack {
                    ForEach(Self.directions.indices, id: \.self) { i in
                        let d = Self.directions[i]
                        label.foregroundStyle(outline).offset(x: d.width * reach, y: d.height * reach)
                    }
                }
                .accessibilityHidden(true)
            }
    }
}

extension View {
    /// Fades what this draws out towards its foot, as SovEmu.Android's `Modifier.fadeOut`: whole
    /// down to `from` of its height, gone at the bottom, so whatever is behind it (the server's
    /// background) shows through rather than an edge. A mask, never a gradient to a flat colour,
    /// which leaves a seam over a background picture.
    func fadeOut(from: CGFloat = 0.55) -> some View {
        mask {
            LinearGradient(stops: [.init(color: .black, location: from), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

/// A card's detail line with the game's release label (what tells it from same-titled games on
/// its system: "Translation", "Rev 1") in amber, before the rest (`first`) or after it.
func releaseLine(_ release: String?, _ line: String, first: Bool) -> Text {
    guard let release else { return Text(line) }
    let label = Text(release).foregroundStyle(Sov.amber200).fontWeight(.medium)
    return first ? Text("\(label) · \(line)") : Text("\(line) · \(label)")
}

/// SovEmu.Web's Button: a rounded pill per role.
struct SovButtonStyle: ButtonStyle {
    enum Variant { case primary, outline, light, glass }
    var variant: Variant = .primary
    var large = true

    func makeBody(configuration: Configuration) -> some View {
        let (bg, fg): (Color, Color) = switch variant {
        case .primary: (Sov.accent, .white)
        case .outline: (.clear, Sov.slate200)
        case .light: (.white, Sov.slate950)
        case .glass: (.white.opacity(0.15), .white)
        }
        configuration.label
            .font(.sov(large ? 16 : 14, .semibold))
            .lineLimit(1)
            .foregroundStyle(fg)
            .padding(.horizontal, large ? 20 : 12)
            .frame(height: large ? 44 : 36)
            .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .circular))
            .overlay {
                if variant == .outline { RoundedRectangle(cornerRadius: 6, style: .circular).stroke(Sov.edge, lineWidth: 1) }
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == SovButtonStyle {
    static func sov(_ variant: SovButtonStyle.Variant = .primary, large: Bool = true) -> SovButtonStyle {
        SovButtonStyle(variant: variant, large: large)
    }
}

/// A chip of the system page's toolbar: quiet at rest, filled when its action is in effect.
struct ChipLabel: View {
    let title: String
    let symbol: Lucide
    var on = false

    var body: some View {
        HStack(spacing: 6) {
            LucideIcon(symbol, size: 14)
            Text(title).font(.sov(14, on ? .semibold : .regular)).lineLimit(1)
        }
        .foregroundStyle(on ? .white : Sov.slate300)
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(on ? Color.white.opacity(0.15) : .clear, in: Capsule())
    }
}

/// A toggle pill (the filter sheet's): accent when on.
struct TogglePill<Label: View>: View {
    let on: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if on { LucideIcon(.check, size: 14) }
                label()
            }
            .font(.sov(14))
            .foregroundStyle(on ? .white : Sov.slate200)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(on ? Sov.accent : .clear, in: Capsule())
            .overlay { if !on { Capsule().stroke(.white.opacity(0.15), lineWidth: 1) } }
        }
        .buttonStyle(.plain)
    }
}

/// A line of the game panel's facts: an icon and its text.
struct Fact: View {
    let symbol: Lucide
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            LucideIcon(symbol, size: 16).foregroundStyle(Sov.slate500)
            Text(text).font(.sov(14)).foregroundStyle(Sov.slate300)
        }
    }
}

/// The symbol for what a multi-part game's files are: a disc, a floppy, a cassette or a stack.
/// What a game's parts are called, as VoiceOver reads its count ("2 discs").
func partWord(_ kind: PartKind?) -> String {
    switch kind {
    case .disk: "disks"
    case .side: "sides"
    case .tape: "tapes"
    case .part: "parts"
    default: "discs"
    }
}

func partSymbol(_ kind: PartKind?) -> Lucide {
    switch kind {
    case .disk, .side: .save
    case .tape: .cassetteTape
    case .part: .layers
    default: .disc3
    }
}

/// CRT scan lines over the menus (never over a game), as Android's `Modifier.scanlines`: one dark
/// row a physical pixel tall in every three pixels, so a 4K Apple TV draws them as fine as a
/// 1080p one.
struct Scanlines: View {
    @Environment(\.displayScale) private var scale

    var body: some View {
        Canvas { context, size in
            let pixel = 1 / scale
            var path = Path()
            var y: CGFloat = 0
            while y < size.height {
                path.addRect(CGRect(x: 0, y: y, width: size.width, height: pixel))
                y += 3 * pixel
            }
            context.fill(path, with: .color(.black.opacity(0x73 / 255)))
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// Up to two initials for an account's avatar: "Bruce Lee" → "BL", "mum" → "M".
func initials(_ name: String) -> String {
    let parts = name.split(whereSeparator: { " ._-".contains($0) })
    let letters = parts.count > 1 ? "\(parts[0].prefix(1))\(parts[1].prefix(1))" : String((parts.first ?? "?").prefix(1))
    return letters.uppercased()
}

extension SystemSummary {
    var accent: Color {
        let (r, g, b) = rgb
        return Color(red: r, green: g, blue: b)
    }
}

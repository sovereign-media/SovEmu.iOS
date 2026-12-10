// The in-game menu on a TV, as SovEmu.Android's (`InGameMenu.kt`: `InGameMenu`, `MenuPanel`,
// `MenuItem`, `SlotItem`; `DisplayFilters.kt`: `DisplayFilterChoices`; `Cheats.kt`: `CheatsPage`;
// `Ui.kt`: `SovButton`, `SovSwitch`), which its TV app draws on a 1280 dp screen: every size here
// is Android's, at 1.5 points to the dp. The rows and their navigation are the shared
// `GameMenu`'s; this only draws them.
import SovEmuKit
import SwiftUI

/// One Android TV dp (or sp) in tvOS points: Android lays the TV out 1280 dp wide, tvOS 1920.
private func dp(_ value: CGFloat) -> CGFloat { value * 1.5 }

/// Which kind of page the menu shows: each draws its rows its own way.
enum TVMenuStyle {
    case main, slots, disc, cheats
    /// A choice of one (the display filter): the main page's rows, the one in force checked.
    case choice
}

/// The menu's panel over the paused game: the system's badge and the page's title, then its
/// rows, the focused one under the focus halo. 360 dp wide on the main page, 480 on the others.
struct TVGameMenu: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let system: SystemSummary
    let style: TVMenuStyle
    let items: [MenuItem]
    let focus: Int
    /// A line where the rows would be: loading, or no cheats yet.
    var note: String?
    /// The focused cheat's delete button has the focus, rather than its row.
    var deleteFocused = false
    /// Drawn beside the rows: the display filter page's preview.
    var preview: AnyView?

    var body: some View {
        HStack(alignment: .top, spacing: dp(12)) {
            column
            if let preview { preview.padding(.top, dp(40)) }
        }
        // 20 dp, as every question's panel: room for a row's halo, which reaches 15 dp out.
        .padding(dp(20))
        .frame(width: preview != nil ? dp(720) : style == .main ? dp(360) : dp(480), alignment: .leading)
        .background(Sov.panel, in: RoundedRectangle(cornerRadius: dp(16), style: .circular))
        .overlay(RoundedRectangle(cornerRadius: dp(16), style: .circular).strokeBorder(Sov.edge, lineWidth: dp(1)))
        .menuPage(title: title)
        .announcesMenuFocus(page: title, speech: speech)
    }

    /// What VoiceOver says of the focused control: a cheat's delete button, or the row.
    private func speech(page: String?) -> String? {
        guard items.indices.contains(focus) else { return nil }
        let item = items[focus]
        if deleteFocused { return MenuSpeech.announcement(page: page, label: "Delete \(item.title)", value: nil) }
        return item.announcement(page: page)
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: dp(2)) {
            HStack(spacing: dp(8)) {
                TVMenuBadge(short: system.short, colour: system.accent)
                Text(title).font(.sov(dp(16), .bold)).foregroundStyle(.white).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(dp(8))
            if let note {
                Text(note).font(.sov(dp(14))).foregroundStyle(Sov.slate400).padding(dp(12))
            }
            switch style {
            case .main, .disc, .choice: menuRows
            case .slots: slotRows
            case .cheats: cheatRows
            }
        }
        .frame(width: preview != nil ? dp(260) : nil, alignment: .leading)
    }

    // MARK: - Main and disc

    @ViewBuilder private var menuRows: some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            // Quit sits under a rule, apart from the rest.
            if item.id == "quit" {
                Rectangle().fill(Sov.hairline).frame(height: dp(1)).padding(.vertical, dp(4)).decorative()
            }
            TVMenuRow(item: item, focused: index == focus)
        }
    }

    // MARK: - Save slots

    @ViewBuilder private var slotRows: some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            TVSlotRow(item: item, focused: index == focus)
        }
    }

    // MARK: - Cheats

    /// The cheats (each with its switch and a delete button beside it), then a rule, and adding
    /// one. A long list scrolls, the focused row kept in view (520 dp at most, as Android's). The
    /// scroll view reaches out by the halo's reach on every side (its rows padded back in), so it
    /// clips the rows it scrolls away, never the focused row's halo.
    @ViewBuilder private var cheatRows: some View {
        let cheats = Array(items.enumerated()).filter { $0.element.isOn != nil }
        let add = items.firstIndex { $0.id == "add" }
        if !cheats.isEmpty {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: dp(4)) {
                        ForEach(cheats, id: \.element.id) { index, item in
                            TVCheatRow(item: item, focused: index == focus, deleteFocused: index == focus && deleteFocused)
                                .id(item.id)
                        }
                    }
                    .padding(FocusHalo.reach)
                }
                .frame(height: min(CGFloat(cheats.count) * dp(60) - dp(4), dp(380)) + 2 * FocusHalo.reach)
                .padding(-FocusHalo.reach)
                .onChange(of: focus, initial: true) { _, new in
                    if items.indices.contains(new) { withAnimation(motion(.default, reduced: reduceMotion)) { proxy.scrollTo(items[new].id, anchor: .center) } }
                }
            }
        }
        Rectangle().fill(Sov.edge).frame(height: dp(1)).padding(.vertical, dp(6)).decorative()
        TVMenuEyebrow(text: "Add a cheat").padding(.horizontal, dp(8)).accessibilityAddTraits(.isHeader)
        if let add {
            TVButtonLabel(title: items[add].title, symbol: "checkmark", focused: add == focus, large: false)
                .menuControl(items[add], focused: add == focus)
                .padding(.top, dp(4))
        }
    }
}

/// A row of the menu: its icon, its label and an optional second line; the focus fill under the
/// halo when focused. The one in force of a choice (a display filter) takes a check for its icon,
/// and a row without one keeps its space, so a list of choices lines up with the one marked.
private struct TVMenuRow: View {
    let item: MenuItem
    let focused: Bool

    var body: some View {
        HStack(spacing: dp(12)) {
            if let icon = item.checked ? "checkmark" : item.icon {
                Image(systemName: icon).decorative().font(.sov(dp(18)))
                    .foregroundStyle(focused ? .white : Sov.slate400)
                    .frame(width: dp(20), height: dp(20))
            } else {
                Color.clear.frame(width: dp(18), height: dp(18))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.sov(dp(16))).foregroundStyle(.white).lineLimit(1)
                if let detail = item.detail {
                    Text(detail).font(TVType.rowHint).lineSpacing(TVType.rowHintSpacing).foregroundStyle(Sov.slate400)
                }
            }
            .padding(.vertical, item.detail == nil ? 0 : dp(6))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, dp(12))
        .frame(minHeight: dp(44))
        .background(focused ? Sov.focusFill : .clear, in: RoundedRectangle(cornerRadius: dp(10), style: .circular))
        .focusHalo(focused, corner: dp(10))
        .opacity(item.enabled ? 1 : 0.4)
        .menuControl(item, focused: focused)
    }
}

/// A save slot: its screenshot (or a blank), its name and age; dimmed when it cannot be picked.
private struct TVSlotRow: View {
    let item: MenuItem
    let focused: Bool

    var body: some View {
        HStack(spacing: dp(14)) {
            // At the shape the player shows it, the raw frame stretched to it (SovEmu.Web's MenuRow).
            let aspect = item.imageAspect ?? 4 / 3
            ZStack {
                Color.black
                if let image = item.image, !image.isEmpty { SaveShot(path: image, aspect: aspect) }
            }
            .frame(width: dp(56) * aspect, height: dp(56))
            .clipShape(RoundedRectangle(cornerRadius: dp(6), style: .circular))
            .overlay(RoundedRectangle(cornerRadius: dp(6), style: .circular).strokeBorder(Sov.hairline, lineWidth: dp(1)))
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.sov(dp(16), .semibold)).foregroundStyle(.white)
                if let detail = item.detail {
                    Text(detail).font(.sov(dp(13))).foregroundStyle(Sov.slate400)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, dp(10))
        .frame(height: dp(72))
        .background(focused ? Sov.focusFill : .clear, in: RoundedRectangle(cornerRadius: dp(10), style: .circular))
        .focusHalo(focused, corner: dp(10))
        .opacity(item.enabled ? 1 : 0.4)
        .menuControl(item, focused: focused)
    }
}

/// A cheat: its name (or code), the code under it, and its switch; the delete button beside it
/// takes the focus with right, and gives it back with left. Each shows the halo over the focus
/// fill; Delete's glyph turns red as it takes the focus, as a warning.
private struct TVCheatRow: View {
    let item: MenuItem
    let focused: Bool
    let deleteFocused: Bool

    var body: some View {
        HStack(spacing: dp(6)) {
            HStack(spacing: dp(12)) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).font(TVType.rowLabel).foregroundStyle(.white).lineLimit(1)
                    if let detail = item.detail {
                        Text(detail).font(.system(size: dp(12), design: .monospaced)).foregroundStyle(Sov.slate400).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                TVSwitch(on: item.isOn ?? false)
            }
            .padding(.horizontal, dp(12))
            .frame(height: dp(56))
            .background(focused && !deleteFocused ? Sov.focusFill : .clear, in: RoundedRectangle(cornerRadius: dp(10), style: .circular))
            .focusHalo(focused && !deleteFocused, corner: dp(10))
            .menuControl(item, focused: focused && !deleteFocused)
            Image(systemName: "xmark").decorative().font(.sov(dp(16)))
                .foregroundStyle(deleteFocused ? Sov.red400 : Sov.slate400)
                .frame(width: dp(44), height: dp(44))
                .background(deleteFocused ? Sov.focusFill : .white.opacity(0.06), in: Circle())
                .focusHalo(deleteFocused, corner: dp(22))
                .menuControl(id: "delete:\(item.id)", label: "Delete \(item.title)", focused: deleteFocused)
        }
    }
}

/// A switch's look (the row is what takes the press), as Android's `SovSwitch`: the accent when on,
/// the opaque edge when off.
private struct TVSwitch: View {
    let on: Bool

    var body: some View {
        Circle().fill(.white).frame(width: dp(18), height: dp(18))
            .padding(dp(3))
            .frame(width: dp(44), height: dp(24), alignment: on ? .trailing : .leading)
            .background(on ? Sov.accent : Sov.edge, in: Capsule())
    }
}

// MARK: - The design system's pieces, at the TV's size

/// The system's coloured badge ("SNES"), as Android's `SystemBadge`.
struct TVMenuBadge: View {
    let short: String
    let colour: Color
    var large = false

    var body: some View {
        Text(short)
            .font(.sov(dp(large ? 14 : 12), .black))
            .foregroundStyle(.white)
            .padding(.horizontal, dp(large ? 10 : 8)).padding(.vertical, dp(large ? 4 : 2))
            .background(colour, in: RoundedRectangle(cornerRadius: dp(large ? 8 : 6), style: .circular))
    }
}

/// The uppercase label over a section, as Android's `Eyebrow`.
struct TVMenuEyebrow: View {
    let text: String

    var body: some View {
        Text(text.uppercased()).font(.sov(dp(12), .semibold)).kerning(dp(1.2)).foregroundStyle(Sov.slate500)
    }
}

/// Android's `SovButton`, drawn for a row the menu's own focus drives: a rounded pill per role,
/// with the focus halo outside it when focused (the 3 dp round it kept, as `TVSovButton`'s:
/// screens are laid out with it).
struct TVButtonLabel: View {
    enum Variant { case primary, outline, glass }

    let title: String
    var symbol: String?
    var variant = Variant.primary
    var focused = false
    var large = true
    /// Fills its row, as Android's full-width buttons.
    var wide = true

    var body: some View {
        let fg: Color = variant == .outline ? Sov.slate200 : .white
        let bg: Color = switch variant {
        case .primary: Sov.accent
        case .outline: .clear
        case .glass: .white.opacity(focused ? 0.25 : 0.15)
        }
        HStack(spacing: dp(8)) {
            if let symbol { Image(systemName: symbol).decorative().font(.sov(dp(16), .semibold)) }
            Text(title).font(.sov(dp(large ? 16 : 14), .semibold)).lineLimit(1)
        }
        .foregroundStyle(fg)
        .padding(.horizontal, dp(large ? 20 : 12))
        .frame(maxWidth: wide ? .infinity : nil)
        .frame(height: dp(large ? 44 : 36))
        .background(bg, in: RoundedRectangle(cornerRadius: dp(6), style: .circular))
        .overlay {
            if variant == .outline { RoundedRectangle(cornerRadius: dp(6), style: .circular).strokeBorder(Sov.edge, lineWidth: dp(1)) }
        }
        .focusHalo(focused, corner: dp(6))
        .padding(dp(3))
    }
}

/// `TVButtonLabel` for a real button, which tvOS's focus engine drives (the loading screen's
/// Continue / Start over, the quit question).
struct TVMenuButtonStyle: ButtonStyle {
    var variant = TVButtonLabel.Variant.primary
    var symbol: String?

    func makeBody(configuration: Configuration) -> some View {
        TVSovButtonBody(configuration: configuration, variant: variant, symbol: symbol)
    }

    private struct TVSovButtonBody: View {
        let configuration: Configuration
        let variant: TVButtonLabel.Variant
        let symbol: String?
        @Environment(\.isFocused) private var focused

        var body: some View {
            let fg: Color = variant == .outline ? Sov.slate200 : .white
            let bg: Color = switch variant {
            case .primary: Sov.accent
            case .outline: .clear
            case .glass: .white.opacity(focused ? 0.25 : 0.15)
            }
            HStack(spacing: dp(8)) {
                if let symbol { Image(systemName: symbol).decorative().font(.sov(dp(16), .semibold)) }
                configuration.label.font(.sov(dp(16), .semibold)).lineLimit(1)
            }
            .foregroundStyle(fg)
            .padding(.horizontal, dp(20))
            .frame(height: dp(44))
            .background(bg, in: RoundedRectangle(cornerRadius: dp(6), style: .circular))
            .overlay {
                if variant == .outline { RoundedRectangle(cornerRadius: dp(6), style: .circular).strokeBorder(Sov.edge, lineWidth: dp(1)) }
            }
            .opacity(configuration.isPressed ? 0.8 : 1)
            .focusHalo(focused, corner: dp(6))
            .padding(dp(3))
            .animation(.easeOut(duration: 0.12), value: focused)
        }
    }
}

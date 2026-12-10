// How the Apple TV's screens describe themselves to VoiceOver and UI automation (SovEmu.iOS#96),
// in one place so every screen does the same thing. SovEmu.Android needs no counterpart: its
// controls are on Android's focus, which TalkBack follows, and Compose gives them their roles.
//
// The game menu and Controllers draw their own focus (`GameMenu.focus`): the player owns the
// remote while a game is on screen, so tvOS's focus engine never moves there, and neither does
// VoiceOver. Their controls carry the Selected trait while the menu's focus is on them (the tree's
// `Selected`), and the menu announces each move. A real selection (the display filter in use)
// goes in the value instead (`MenuSpeech.inForce`), never in the trait.
import SovEmuKit
import SwiftUI

extension View {
    /// A control the menu's own focus drives: one element, read as a button with `label` and
    /// `value`, found by `MenuSpeech.identifier(id)`, Selected while `focused`, and dimmed when it
    /// cannot be picked. Its icons and texts are hidden inside it.
    func menuControl(id: String, label: String, value: String? = nil, focused: Bool, enabled: Bool = true) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value ?? "")
            .accessibilityAddTraits(focused ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier(MenuSpeech.identifier(id))
            .disabled(!enabled)
    }

    /// The `MenuItem`'s own description, for a row drawn from one.
    func menuControl(_ item: MenuItem, focused: Bool) -> some View {
        menuControl(id: item.id, label: item.spokenTitle ?? item.title, value: item.speech, focused: focused, enabled: item.enabled)
    }

    /// The control whose `MenuItem` is `id` among `items`, described by it (as above); left as it is
    /// when the page has no such row.
    @ViewBuilder func menuControl(in items: [MenuItem], id: String, focused: Bool) -> some View {
        if let item = items.first(where: { $0.id == id }) { menuControl(item, focused: focused) } else { self }
    }

    /// A self-drawn page: one node in the tree, named for the page ("Load a save", "Controllers"),
    /// holding its controls.
    func menuPage(title: String) -> some View {
        accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityIdentifier("menu.page")
    }

    /// Decoration: a symbol beside text that already names the control, a rule, a scrim.
    func decorative() -> some View {
        accessibilityHidden(true)
    }

    /// Says what the menu's focus moved to, while VoiceOver is on: `speech` is the focused
    /// control's (`MenuSpeech.announcement`, nil for none), and `page` the page's title. Arriving
    /// on another page tells VoiceOver the screen changed, and says the page's title first.
    func announcesMenuFocus(page: String, speech: (_ page: String?) -> String?) -> some View {
        modifier(MenuFocusAnnouncer(page: page, speech: speech(nil), arrival: speech(page)))
    }

    /// Says `text` while VoiceOver is on, each time it changes to something: what the page says
    /// outside its controls (the remapping prompt, Saved, a latency check's result).
    /// `initial` says it when the view appears, too (a latency check's instruction, as it starts).
    func announces(_ text: String?, initial: Bool = false) -> some View {
        modifier(Announcing(text: text, initial: initial))
    }
}

extension MenuItem {
    /// What the row says after its label: its switch, whether it is the choice in force, and its
    /// second line.
    var speech: String? { MenuSpeech.value(detail: detail, isOn: isOn, checked: checked, keys: keys) }

    /// What VoiceOver says when the menu's focus lands on the row.
    func announcement(page: String? = nil) -> String {
        MenuSpeech.announcement(page: page, label: spokenTitle ?? title, value: speech, enabled: enabled)
    }
}

/// Posts `speech` when the focus moves within a page, and a screen change and `arrival` when the
/// page changes.
private struct MenuFocusAnnouncer: ViewModifier {
    let page: String
    let speech: String?
    let arrival: String?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    /// What the menu shows, compared as one: a page change and the focus moving with it are one
    /// change, said once.
    private struct Shown: Equatable {
        let page: String
        let speech: String?
    }

    func body(content: Content) -> some View {
        content.onChange(of: Shown(page: page, speech: speech)) { old, new in
            guard voiceOver else { return }
            if old.page != new.page {
                AccessibilityNotification.ScreenChanged(nil).post()
                if let arrival { AccessibilityNotification.Announcement(arrival).post() }
            } else if let speech = new.speech {
                AccessibilityNotification.Announcement(speech).post()
            }
        }
    }
}

/// Posts `text` while VoiceOver is on, when it changes to something.
private struct Announcing: ViewModifier {
    let text: String?
    let initial: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        content.onChange(of: text, initial: initial) { _, new in
            guard voiceOver, let new, !new.isEmpty else { return }
            AccessibilityNotification.Announcement(new).post()
        }
    }
}

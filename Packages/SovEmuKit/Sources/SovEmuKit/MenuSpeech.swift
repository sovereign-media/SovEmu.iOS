import Foundation

// What a control of the Apple TV's self-drawn menus (the game menu, Controllers) says to VoiceOver
// and to UI automation. tvOS's focus engine never moves inside those pages, since the player owns
// the remote and the controllers while a game is on screen (SovEmu.iOS#96), so each control
// describes itself, and a move of the menu's own focus is announced. SovEmu.Android needs no
// counterpart: its menus are Compose controls on Android's own focus, which TalkBack follows.

/// What VoiceOver reads after a card's title: its caption, the parts the eye reads between " · "
/// read between commas, and its release label ("Prototype") first or last as the card shows it.
public func spokenCaption(_ line: String, release: String? = nil, releaseFirst: Bool = false) -> String {
    let line = line.replacingOccurrences(of: " · ", with: ", ")
    guard let release, !release.isEmpty else { return line }
    return releaseFirst ? "\(release), \(line)" : "\(line), \(release)"
}

/// How a menu control is described: its label, its value, its identifier, and what is said
/// when the menu's focus lands on it.
public enum MenuSpeech {
    /// The value of a choice that is in force (the display filter in use). Never "Selected":
    /// the Selected trait is the menu's focus, and the two must not be confused.
    public static let inForce = "In use"

    /// The control's state, read after its label: a switch's "On" or "Off", "In use" for the
    /// choice in force, then the line under its label ("Saved 3 hours ago", a cheat's code), or
    /// for a button being remapped, what drives it (`bound`) in place of that line. Nil when
    /// there is nothing to say.
    public static func value(detail: String? = nil, isOn: Bool? = nil, checked: Bool = false, keys: [String]? = nil) -> String? {
        var parts: [String] = []
        if let isOn { parts.append(isOn ? "On" : "Off") }
        if checked { parts.append(inForce) }
        if let keys {
            parts.append(bound(keys))
        } else if let detail, !detail.isEmpty {
            parts.append(detail)
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// What drives a button being remapped, as its row shows it: its inputs, or "Not bound".
    public static func bound(_ keys: [String]) -> String {
        keys.isEmpty ? "Not bound" : keys.joined(separator: ", ")
    }

    /// The accessibility identifier of the row whose `MenuItem` id is `id`, the name UI
    /// automation (Kasaneri's captures) finds it by: `menu.buttons:<device>`, `menu.quit`.
    public static func identifier(_ id: String) -> String { "menu.\(id)" }

    /// What VoiceOver says when the menu's focus lands on a control: its label and value, and
    /// "dimmed" when it cannot be picked, as VoiceOver says of a disabled control. `page` is the
    /// page's title, said first when the focus has just arrived on a new page.
    public static func announcement(page: String? = nil, label: String, value: String?, enabled: Bool = true) -> String {
        var parts: [String] = []
        if let page, !page.isEmpty { parts.append(page) }
        parts.append(label)
        if let value, !value.isEmpty { parts.append(value) }
        if !enabled { parts.append("dimmed") }
        return parts.joined(separator: ", ")
    }
}

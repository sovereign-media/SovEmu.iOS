// Things VoiceOver should hear as they happen, outside any control: a notice over the game, the
// remapping prompt, a latency check's result (SovEmu.iOS#96). SovEmu.Android's counterpart is
// Compose's live regions, which TalkBack reads as they change.
import SwiftUI

extension View {
    /// Says `text` while VoiceOver is on, each time it changes to something. `initial` says it
    /// when the view appears, too (a latency check's instruction, as it starts).
    func announces(_ text: String?, initial: Bool = false) -> some View {
        modifier(Announcing(text: text, initial: initial))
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

import Foundation

/// The presses each device made since the controllers were last read, so a press let go before
/// the read still reaches it. SovEmu's docs/GAMEPLAY.md §4: "A client sends every press it sees
/// in at least one state." The reading is of each input's state at that moment, so a quick tap
/// whose release GameController applied before the read was never seen; its handler saw the
/// press, and records it here.
///
/// A read takes what has been recorded (`take`) and joins it to what is held before mapping, so
/// a latched input is mapped, and its hotkeys read and masked, as a held one is. While the game
/// is shown nothing (the in-game menu), presses are dropped (`clear`): they were the menu's.
public struct PressLatch<Device: Hashable & Sendable>: Sendable {
    private var pressed: [Device: Set<String>] = [:]

    public init() {}

    /// `device` pressed `input` (a pad's position name, `home`, a key's `KeyboardEvent.code`).
    public mutating func press(_ input: String, on device: Device) {
        pressed[device, default: []].insert(input)
    }

    /// Every device's presses since the last take; none are kept.
    public mutating func take() -> [Device: Set<String>] {
        defer { pressed = [:] }
        return pressed
    }

    /// Drops what has been recorded.
    public mutating func clear() {
        pressed = [:]
    }
}

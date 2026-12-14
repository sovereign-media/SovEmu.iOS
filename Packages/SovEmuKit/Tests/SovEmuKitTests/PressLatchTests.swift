import Foundation
import Testing
@testable import SovEmuKit

/// Presses latched between reads (SovEmu's docs/GAMEPLAY.md §4: a client sends every press it
/// sees in at least one state).
struct PressLatchTests {
    /// A tap whose release GameController applied before the read: the read sees nothing held,
    /// and without the latch the press was lost.
    @Test func aPressLetGoBeforeTheReadIsReadOnce() {
        var latch = PressLatch<String>()
        latch.press("south", on: "pad")
        let held: Set<String> = []
        let first = held.union(latch.take()["pad"] ?? [])
        #expect(first == ["south"])
        #expect(latch.take().isEmpty, "the next read sees only what is held")
    }

    @Test func keepsEachDeviceApart() {
        var latch = PressLatch<String>()
        latch.press("south", on: "a")
        latch.press("KeyZ", on: "keyboard")
        latch.press("south", on: "a")
        #expect(latch.take() == ["a": ["south"], "keyboard": ["KeyZ"]])
    }

    /// Presses made while the menu is open are the menu's: none reaches the game once it closes.
    @Test func clearDropsWhatTheMenuHad() {
        var latch = PressLatch<String>()
        latch.press("east", on: "pad")
        latch.clear()
        #expect(latch.take().isEmpty)
    }

    /// A latched input is mapped and its hotkeys masked as a held one is: a quick Select+Start
    /// opens the menu and shows the game neither button.
    @Test func latchedHotkeysAreReadAndMaskedAfterMapping() {
        var latch = PressLatch<String>()
        latch.press("start", on: "pad")
        let held: Set<String> = ["select"]
        let reading = HotkeyReading.read(ControllerMap.pad.state(held.union(latch.take()["pad"] ?? [])))
        #expect(reading.menu)
        #expect(reading.state == 0)
    }
}

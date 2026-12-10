import Testing
@testable import SovEmuKit

/// The Apple TV's own (SovEmu.Android's menus are on Android's focus, which TalkBack follows).
struct MenuSpeechTests {
    @Test func aPlainRowHasNoValueSoVoiceOverReadsOnlyItsLabel() {
        #expect(MenuSpeech.value() == nil)
        #expect(MenuSpeech.value(detail: "") == nil)
    }

    @Test func aCheatSaysWhetherItIsOnBeforeItsCode() {
        #expect(MenuSpeech.value(detail: "ABCD-1234", isOn: true) == "On, ABCD-1234")
        #expect(MenuSpeech.value(isOn: false) == "Off")
    }

    /// The Selected trait is the menu's focus: a choice in force saying "Selected" too would make
    /// every focused row of the display filter page sound like the one in use (SovEmu.iOS#95 item 8).
    @Test func theChoiceInForceIsNeverCalledSelected() {
        let value = MenuSpeech.value(checked: true)
        #expect(value == "In use")
        #expect(value?.contains("Selected") == false)
    }

    @Test func aSaveSlotReadsItsAge() {
        #expect(MenuSpeech.value(detail: "Saved 3 hours ago") == "Saved 3 hours ago")
    }

    /// The row's second line is "←  A, B" for the eye: VoiceOver reads the inputs instead, and says
    /// when nothing drives the button rather than an arrow and a dash.
    @Test func aButtonBeingRemappedSaysWhatDrivesIt() {
        #expect(MenuSpeech.value(detail: "←  A, X", keys: ["A", "X"]) == "A, X")
        #expect(MenuSpeech.value(detail: "←  —", keys: []) == "Not bound")
    }

    @Test func identifiersCarryTheRowsIdSoAutomationFindsTheSameControlAsDevicesComeAndGo() {
        #expect(MenuSpeech.identifier("buttons:pad-1") == "menu.buttons:pad-1")
        #expect(MenuSpeech.identifier("quit") == "menu.quit")
    }

    /// A card's caption is drawn "PlayStation · 2 hours ago": VoiceOver reads commas as pauses,
    /// where it reads a middle dot aloud or not at all (SovEmu.iOS#95 item 6).
    @Test func aCardsCaptionIsReadWithPausesNotDots() {
        #expect(spokenCaption("PlayStation · 2 hours ago") == "PlayStation, 2 hours ago")
        #expect(spokenCaption("1994 · 2 players", release: "Prototype", releaseFirst: true) == "Prototype, 1994, 2 players")
        #expect(spokenCaption("Mega Drive", release: "Homebrew") == "Mega Drive, Homebrew")
    }

    @Test func aMoveWithinAPageSaysTheControlOnly() {
        #expect(MenuSpeech.announcement(label: "Load state", value: nil) == "Load state")
        #expect(MenuSpeech.announcement(label: "Slot 2", value: "Saved 3 hours ago") == "Slot 2, Saved 3 hours ago")
    }

    @Test func arrivingOnAPageSaysItsTitleFirst() {
        #expect(MenuSpeech.announcement(page: "Load a save", label: "Slot 1", value: "Empty")
            == "Load a save, Slot 1, Empty")
    }

    /// A load picker's empty slot can be focused but not picked: saying so spares a press that
    /// does nothing.
    @Test func aRowThatCannotBePickedIsDimmed() {
        #expect(MenuSpeech.announcement(label: "Slot 3", value: "Empty", enabled: false) == "Slot 3, Empty, dimmed")
    }
}

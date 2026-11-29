import Testing
@testable import SovEmuKit

/// The filters' contract (SovEmu's docs/DISPLAY_FILTERS.md): every client lists the same six, in
/// the same order, under the same labels, and draws a system without a choice sharp.
struct DisplayFiltersTests {
    @Test func listsTheSixInTheSpecsOrderWithItsLabels() {
        #expect(DisplayFilter.allCases.map(\.rawValue) == ["SHARP", "SMOOTH", "SCANLINES", "CRT", "LCD", "COMPOSITE"])
        #expect(DisplayFilter.allCases.map(\.label) == [
            "Sharp pixels", "Smooth", "Scanlines", "CRT", "Handheld LCD", "Composite",
        ])
    }

    /// The shader picks its program by the reference's `#define`s: a wrong index draws another filter.
    @Test func eachFilterIsTheReferenceShadersNumber() {
        #expect(DisplayFilter.allCases.map(\.shaderIndex) == [0, 1, 2, 3, 4, 5])
    }

    @Test func anUnknownFilterIsDrawnSharp() {
        #expect(DisplayFilter(serverName: "HOLOGRAM") == .sharp)
        #expect(DisplayFilter(serverName: "COMPOSITE") == .composite)
    }

    /// Choosing the default forgets the choice, as the server does, so the list stays the server's.
    @Test func choosingSharpRemovesTheChoice() {
        var filters = DisplayFilters(["nes": .crt])
        filters.set(.lcd, for: "gb")
        #expect(filters.choices == ["nes": .crt, "gb": .lcd])
        filters.set(.sharp, for: "nes")
        #expect(filters.choices == ["gb": .lcd])
        #expect(filters.filter(for: "nes") == .sharp)
    }
}

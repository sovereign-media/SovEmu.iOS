// How the game's picture is drawn: one choice per user per system, kept on the server (SovEmu's
// docs/DISPLAY_FILTERS.md, the contract). The shader is SovEmu's docs/display-filters.glsl,
// translated into the app's `Filters.metal`; SovEmu.Web's `src/lib/filter.ts` and SovEmu.Android's
// `FilterDrawer.kt` draw the same six.
import Foundation

/// A way of drawing the picture (`DisplayFilter`), in the order every client lists them.
public enum DisplayFilter: String, Codable, Sendable, Hashable, CaseIterable {
    case sharp = "SHARP"
    case smooth = "SMOOTH"
    case scanlines = "SCANLINES"
    case crt = "CRT"
    case lcd = "LCD"
    case composite = "COMPOSITE"

    /// What a system without a choice is drawn with, and what a value this app does not know
    /// (a filter a newer server adds) is drawn with.
    public static let fallback = DisplayFilter.sharp

    /// The label every client shows.
    public var label: String {
        switch self {
        case .sharp: "Sharp pixels"
        case .smooth: "Smooth"
        case .scanlines: "Scanlines"
        case .crt: "CRT"
        case .lcd: "Handheld LCD"
        case .composite: "Composite"
        }
    }

    /// The shader's `FILTER` (the reference's `#define SHARP 0` … `COMPOSITE 5`): which program
    /// draws it.
    public var shaderIndex: Int {
        switch self {
        case .sharp: 0
        case .smooth: 1
        case .scanlines: 2
        case .crt: 3
        case .lcd: 4
        case .composite: 5
        }
    }

    /// The server's name for a filter, or the fallback for one this app does not know.
    public init(serverName: String) {
        self = DisplayFilter(rawValue: serverName) ?? .fallback
    }
}

/// The user's choices (`displayFilters`): only the systems with one are listed.
public struct DisplayFilters: Sendable, Equatable {
    public private(set) var choices: [String: DisplayFilter]

    public init(_ choices: [String: DisplayFilter] = [:]) {
        self.choices = choices
    }

    /// The filter a system is drawn with: its choice, or `SHARP`.
    public func filter(for system: String) -> DisplayFilter {
        choices[system] ?? .fallback
    }

    /// The list after choosing `filter` for `system`: `SHARP` is the default, so choosing it
    /// removes the choice, as the server does.
    public mutating func set(_ filter: DisplayFilter, for system: String) {
        choices[system] = filter == .fallback ? nil : filter
    }
}

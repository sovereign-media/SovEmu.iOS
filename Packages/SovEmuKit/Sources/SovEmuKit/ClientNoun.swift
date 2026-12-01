// What the text a player sees calls the client they play on, as SovEmu's documentation words it:
// the client by name ("This TV is falling behind."), never "device". SovEmu.Android names a TV, a
// phone or a tablet the same way, and SovEmu.Web "this browser".

/// The client a player is on, as their text names it. Which one this app is is the app's to
/// decide (`ClientNoun.current`, in `Apps/Shared/Platform.swift`, from `userInterfaceIdiom`):
/// SovEmuKit has no UIKit, so its strings take it as an argument.
public enum ClientNoun: String, Sendable, CaseIterable, CustomStringConvertible {
    case tv = "TV"
    case phone
    case tablet

    /// The noun alone, to write after "this" or "This": "TV", "phone", "tablet".
    public var description: String { rawValue }
}

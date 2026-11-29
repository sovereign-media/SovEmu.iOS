import Foundation

// The menus' music as the server lists it (`menuMusic`), as SovEmu.Android's `MenuTracks` and the
// web client's `Playlist`: no client ships its own tracks. Each URL is signed and expires
// (`SovEmu__Assets__UrlHours`, a day by default), so the list is read again once it is an hour
// old, before the music starts again.

/// A track the menus play: its id stays the same while its signed `url` is renewed. Its `title`
/// and `artist` come from its file's name (`Song_Title(Artist).mp3`); without an artist, the
/// title is the name itself.
public struct MenuTrack: Sendable, Equatable {
    public let id: String
    public let url: URL
    public let title: String
    public let artist: String?

    public init(id: String, url: URL, title: String? = nil, artist: String? = nil) {
        self.id = id
        self.url = url
        self.title = title ?? id
        self.artist = artist
    }

    /// The artist the now-playing toast names: none when blank.
    public var shownArtist: String? {
        guard let artist = artist?.trimmingCharacters(in: .whitespaces), !artist.isEmpty else { return nil }
        return artist
    }
}

/// The server's list of tracks, and whether it is time to read it again. Kept by the app's
/// music player on the main actor.
public struct MenuTracks: Sendable {
    /// How old the list may get before it is read again.
    public static let maxAge: TimeInterval = 60 * 60

    public private(set) var tracks: [MenuTrack] = []
    private var readAt: Date?
    private let now: @Sendable () -> Date
    private let maxAge: TimeInterval

    public init(now: @escaping @Sendable () -> Date = Date.init, maxAge: TimeInterval = MenuTracks.maxAge) {
        self.now = now
        self.maxAge = maxAge
    }

    /// Never read, or read `maxAge` ago or more (its URLs may be close to expiring).
    public var stale: Bool {
        guard let readAt else { return true }
        return now().timeIntervalSince(readAt) >= maxAge
    }

    /// Reads it again at the next chance (every track failed: the URLs may have expired).
    public mutating func forget() {
        tracks = []
        readAt = nil
    }

    /// Takes the list just read. True when it names the same tracks as before (only their URLs
    /// renewed): the player keeps its place and order, rather than starting over.
    @discardableResult
    public mutating func update(_ fresh: [MenuTrack]) -> Bool {
        let same = !tracks.isEmpty && Set(fresh.map(\.id)) == Set(tracks.map(\.id))
        tracks = fresh
        readAt = now()
        return same
    }
}

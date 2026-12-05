import Foundation

// The menus' music as the server lists it (`menuMusic`), as SovEmu.Android's `MenuTracks` and the
// web client's `Playlist`: no client ships its own tracks. Each URL is signed and expires
// (`SovEmu__Assets__UrlHours`, a day by default), so the list is read again once it is an hour
// old, before the music starts again.

/// The music's volume, as every client keeps it (SovEmu.Android's `MusicVolume`, the web client's
/// `MUSIC_VOLUME`): 0 to 1, moved in steps of 5%, three quarters until the player picks one. Music
/// itself plays by default only on a TV.
public enum MusicVolume {
    public static let `default`: Float = 0.75
    public static let step: Float = 0.05

    /// `volume` as the player can hear it: within 0 to 1, and the default for an unusable one.
    public static func clamp(_ volume: Float) -> Float {
        volume.isNaN ? Self.default : min(max(volume, 0), 1)
    }

    /// `volume` moved `steps` steps of `step` (negative: quieter), onto the steps' grid.
    public static func step(_ volume: Float, _ steps: Int) -> Float {
        clamp(Float(Int((clamp(volume) / step).rounded()) + steps) * step)
    }

    /// What the slider shows: "75%".
    public static func label(_ volume: Float) -> String { "\(Int((clamp(volume) * 100).rounded()))%" }
}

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

/// The order the menus' tracks play in, as SovEmu.Android's `spacedShuffle` and the web client's:
/// shuffled, every track once a round, and none again until `apart` others have played, across a
/// reshuffle too (the app keeps the last ones on the device, so across launches as well).
public enum MenuShuffle {
    /// How many other tracks play, at least, before one plays again (with fewer tracks than that
    /// and one more, as many as there are).
    public static let apart = 2

    /// `ids` in a shuffled order whose first tracks keep `apart` from the ones played last
    /// (`recent`, oldest first).
    public static func spaced(_ ids: [String], after recent: [String]) -> [String] {
        var rng = SystemRandomNumberGenerator()
        return spaced(ids, after: recent, using: &rng)
    }

    public static func spaced(
        _ ids: [String], after recent: [String], using rng: inout some RandomNumberGenerator
    ) -> [String] {
        let apart = min(Self.apart, ids.count - 1)
        var pool = ids.shuffled(using: &rng)
        var out: [String] = []
        while !pool.isEmpty {
            // The pool is shuffled, so its first track that may play is a random one of those that may.
            let near = apart > 0 ? (recent.filter { !out.contains($0) } + out).suffix(apart) : []
            let i = pool.firstIndex { !near.contains($0) } ?? 0
            out.append(pool.remove(at: i))
        }
        return out
    }

    /// The tracks played last, oldest first, once `id` has started.
    public static func played(_ id: String, after recent: [String]) -> [String] {
        Array((recent.filter { $0 != id } + [id]).suffix(apart))
    }
}

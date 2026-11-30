// Home's hero and the details it opens, as SovEmu.Android's `Home.kt` (its TV and phone heroes)
// and `HomeFeed.game` (`:common:core` Models.kt): the hero's ends are ends, it moves on by itself
// only while nothing holds it, and a game's details open over Home from any of its rows.
import Foundation

extension HomeFeed {
    /// The game `id` from any of Home's rows, or nil if none shows it: the game whose details
    /// panel is open over Home, looked up again as the feed refreshes (a favourite, a patch).
    public func game(_ id: Int64) -> Game? {
        for row in [featured, recent, added, favourites, topRated] {
            if let game = row.first(where: { $0.id == id }) { return game }
        }
        for collection in collections {
            if let game = collection.games.first(where: { $0.id == id }) { return game }
        }
        return nil
    }
}

/// The hero's featured games, one at a time. Nothing wraps round: moving past either end stays
/// on it, and moving on by itself stops at the last game, so a player never sees the band jump
/// back to the start under them. It holds still while it has the focus (what OK opens is what
/// the player is looking at) or a panel is open over it.
public enum HeroCarousel {
    /// How long a game shows before the band moves on by itself.
    public static let advance: Duration = .seconds(9)

    /// The game `by` games on from `index` among `count`, held at the ends.
    public static func step(_ index: Int, by: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(index + by, 0), count - 1)
    }

    /// Where the band moves on to by itself from `index`: nil while it is `held`, or on the
    /// last game (or the only one).
    public static func next(after index: Int, count: Int, held: Bool) -> Int? {
        guard !held, index < count - 1 else { return nil }
        return max(index + 1, 0)
    }
}

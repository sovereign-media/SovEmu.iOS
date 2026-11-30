import Foundation
import Testing
@testable import SovEmuKit

/// Home's hero and the details it opens over Home, as SovEmu.Android's `Home.kt` behaves (its
/// ContinuePlayingTest covers the same from the screen).
struct HomeHeroTests {
    private func game(_ id: Int64, _ title: String = "Game") -> Game {
        Game(id: id, system: "nes", title: title)
    }

    // MARK: - The hero's ends

    /// Moving past either end stays on it: the band used to wrap round, so Right on the last game
    /// showed the first and Left on the first left nothing for Left to do but change game.
    @Test func steppingStopsAtTheEnds() {
        #expect(HeroCarousel.step(0, by: -1, count: 3) == 0)
        #expect(HeroCarousel.step(2, by: 1, count: 3) == 2)
        #expect(HeroCarousel.step(1, by: 1, count: 3) == 2)
        #expect(HeroCarousel.step(1, by: -1, count: 3) == 0)
    }

    /// A feed that shrank under the band (a refresh) never leaves it pointing past its end.
    @Test func steppingClampsAnIndexPastTheEnd() {
        #expect(HeroCarousel.step(5, by: 0, count: 3) == 2)
        #expect(HeroCarousel.step(3, by: 0, count: 0) == 0)
    }

    /// Moving on by itself stops at the last game instead of going back to the first.
    @Test func movingOnStopsAtTheLastGame() {
        #expect(HeroCarousel.next(after: 0, count: 3, held: false) == 1)
        #expect(HeroCarousel.next(after: 1, count: 3, held: false) == 2)
        #expect(HeroCarousel.next(after: 2, count: 3, held: false) == nil)
        #expect(HeroCarousel.next(after: 0, count: 1, held: false) == nil)
        #expect(HeroCarousel.next(after: 0, count: 0, held: false) == nil)
    }

    /// Held while the band has the focus or a panel is open over it: a game changing under the
    /// focus would open details of one the player never pointed at.
    @Test func heldBandNeverMovesOn() {
        #expect(HeroCarousel.next(after: 0, count: 3, held: true) == nil)
    }

    // MARK: - Details over Home

    /// Every row's card can open its details over Home, the hero's and the collections' too: the
    /// game is found wherever the feed shows it.
    @Test func feedFindsAGameInAnyRow() {
        let feed = HomeFeed(
            featured: [game(1, "Hero")], recent: [game(2, "Recent")], added: [game(3, "Added")],
            topRated: [game(4, "Rated")], favourites: [game(5, "Favourite")],
            collections: [HomeCollection(id: 9, name: "Shelf", games: [game(6, "Collected")])])
        #expect(feed.game(1)?.title == "Hero")
        #expect(feed.game(2)?.title == "Recent")
        #expect(feed.game(3)?.title == "Added")
        #expect(feed.game(4)?.title == "Rated")
        #expect(feed.game(5)?.title == "Favourite")
        #expect(feed.game(6)?.title == "Collected")
    }

    /// A game gone from the feed (unfavourited, out of its collection) closes its panel rather than
    /// showing a stale copy.
    @Test func feedHasNoGameItDoesNotShow() {
        #expect(HomeFeed(featured: [game(1)]).game(2) == nil)
    }
}

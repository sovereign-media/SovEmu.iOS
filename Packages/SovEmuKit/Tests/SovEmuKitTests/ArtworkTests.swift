import Foundation
import Testing
@testable import SovEmuKit

/// The same cases as SovEmu.Android's ArtworkTest and SovEmu.Web's boxArt tests.
struct ArtworkTests {
    @Test func artOfNearlyTheCardsShapeFillsIt() {
        #expect(artFills(1.4, 1.4))
        #expect(artFills(1.33, 1.4), "a US SNES box in a SNES card")
        #expect(artFills(0.7, 0.72))
    }

    @Test func artOfAnotherShapeIsShownWhole() {
        #expect(!artFills(0.72, 1.4), "a Super Famicom box in a SNES card")
        #expect(!artFills(1.4, 0.72))
        #expect(!artFills(4.0 / 3.0, 1.0), "a screenshot in a jewel-case card")
    }

    @Test func unknownShapesFill() {
        #expect(artFills(0, 1.4))
        #expect(artFills(.nan, 1.4))
    }

    @Test func systemsSayTheirBoxShape() async throws {
        let stub = Stub { _, _ in
            (200, ##"{"data":{"systems":[{"id":"snes","name":"Super Nintendo","short":"SNES","manufacturer":"Nintendo","year":1990,"color":"#000","gameCount":1,"playable":true,"needsGpu":false,"rendering":null,"biosMissing":false,"boxAspect":1.4,"photoUrl":null}]}}"##)
        }
        let snes = try #require(try await SovEmuAPI(baseURL: stub.base, session: stub.session).systems().first)
        #expect(snes.boxAspect == 1.4)
        #expect(SystemSummary(id: "x", name: "X", short: "X").boxAspect == defaultBoxAspect, "the portrait card by default")
    }

    // MARK: - Cards that take their art's shape: SovEmu.Web's home.test.ts "home art" cases

    private func game(
        imageSmall: String? = nil, thumb: String? = nil, imageAspect: Double? = nil, thumbAspect: Double? = nil,
        autoSave: SaveSlot? = nil
    ) -> Game {
        Game(id: 7, system: "snes", title: "X", thumb: thumb, autoSave: autoSave, imageSmall: imageSmall,
             imageAspect: imageAspect, thumbAspect: thumbAspect)
    }

    @Test func showsWhereThePlayerLeftOffOnAWideCard() {
        let autoSave = SaveSlot(slot: 0, savedAt: 1700, screenshotUrl: "/media/games/7/saves/0?t=1700",
                                screenshotAspect: 4.0 / 3.0)
        #expect(cardArt(game(imageSmall: "/i", autoSave: autoSave), wide: true)
            == CardArt(url: "/media/games/7/saves/0?t=1700", kind: .screenshot, aspect: 4.0 / 3.0))
        let noShot = SaveSlot(slot: 0, savedAt: 1700)
        #expect(cardArt(game(thumb: "/t", autoSave: noShot), wide: true)?.kind == .art, "a save with no picture")
        // A portrait card is box art, even for a game with an auto save.
        #expect(cardArt(game(thumb: "/t", thumbAspect: 1.37, autoSave: autoSave))
            == CardArt(url: "/t", kind: .art, aspect: 1.37))
        #expect(cardArt(game()) == nil)
    }

    @Test func portraitCardsPreferTheBoxAndWideOnesTheScreenshot() {
        // tvOS once showed the screenshot first on portrait cards, unlike Web and Android.
        let both = game(imageSmall: "/i480", thumb: "/t")
        #expect(cardArt(both)?.url == "/t")
        #expect(cardArt(both, wide: true)?.url == "/i480")
        #expect(cardArt(game(imageSmall: "/i480"))?.url == "/i480", "no box: the screenshot")
        #expect(cardArt(game(thumb: "/t"), wide: true)?.url == "/t", "no screenshot: the box")
    }

    @Test func carriesTheShapeOfThePictureItChose() {
        let both = game(imageSmall: "/i480", thumb: "/t", imageAspect: 4.0 / 3.0, thumbAspect: 0.73)
        #expect(cardArt(both)?.aspect == 0.73)
        #expect(cardArt(both, wide: true)?.aspect == 4.0 / 3.0)
        #expect(cardArt(game(thumb: "/t"))?.aspect == nil, "not measured yet")
    }

    @Test func shapesACardToItsArtWithinTheCardsRange() {
        // A SNES box makes a landscape card, a NES box a portrait one, a jewel case a square one.
        #expect(cardAspect(1.37) == 1.37)
        #expect(cardAspect(0.73) == 0.73)
        #expect(cardAspect(1) == 1)
        // Beyond the range the card stops and the art is trimmed; an unknown shape is the old card.
        #expect(cardAspect(19) == CardShapes.portrait.max)
        #expect(cardAspect(0.4) == CardShapes.portrait.min)
        #expect(cardAspect(nil) == 3.0 / 4.0)
        // The Continue card: a 4:3 save fills a 4:3 card; an unknown one keeps 16:9.
        #expect(cardAspect(4.0 / 3.0, wide: true) == 4.0 / 3.0)
        #expect(cardAspect(0.75, wide: true) == 1)
        #expect(cardAspect(nil, wide: true) == 16.0 / 9.0)
    }

    @Test func fitsAPictureWholeInABoxOfAnotherShape() {
        #expect(fitWithin(4.0 / 3.0, 4.0 / 3.0) == Fit(width: 1, height: 1))
        #expect(fitWithin(16.0 / 9.0, 4.0 / 3.0) == Fit(width: 1, height: 0.75), "bars above and below")
        #expect(fitWithin(0.75, 1) == Fit(width: 0.75, height: 1), "bars at the sides")
        #expect(fitWithin(0, 1) == Fit(width: 1, height: 1))
    }
}

import Foundation

/// A card's shape when its system gives none: the old portrait card.
public let defaultBoxAspect = 3.0 / 4.0

/// How far (as a ratio) art's shape may be from its card's and still fill it, as the web's.
private let close = 1.15

/// Whether box art fills its card (cropping a little) rather than showing whole inside it. A
/// system's cards take the shape of its boxes (`SystemSummary.boxAspect`: SNES landscape, NES
/// portrait); art close to that shape fills the card, art of another shape (a Super Famicom box in
/// a SNES grid, a screenshot) is shown whole. Unknown shapes fill. The same rule as SovEmu.Web's
/// `artFit` and SovEmu.Android's `artFills`.
public func artFills(_ imageAspect: Double, _ cardAspect: Double) -> Bool {
    guard imageAspect > 0, cardAspect > 0, imageAspect.isFinite else { return true }
    return abs(log(imageAspect / cardAspect)) <= log(close)
}

// MARK: - Cards that take their art's shape (SovEmu.Web's `cardArt`, `cardAspect`, `fitWithin`)

/// A Home card's picture: its URL, whether it is where the player left off (a save's screenshot)
/// or the game's art, and its shape (width over height; nil when the server has not measured it).
public struct CardArt: Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case screenshot, art }

    public let url: String
    public let kind: Kind
    public let aspect: Double?

    public init(url: String, kind: Kind, aspect: Double?) {
        (self.url, self.kind, self.aspect) = (url, kind, aspect)
    }
}

/// A card's picture, at a card's size. A wide (landscape) card shows where the player left off
/// (the auto save's screenshot, at the shape the player shows it), else the screenshot, else the
/// box art; a portrait card shows the box art, else the screenshot. As SovEmu.Web's `cardArt`.
public func cardArt(_ game: Game, wide: Bool = false) -> CardArt? {
    if wide, let save = game.autoSave, let shot = save.screenshotUrl {
        return CardArt(url: shot, kind: .screenshot, aspect: save.screenshotAspect)
    }
    let image = game.imageSmall.map { CardArt(url: $0, kind: .art, aspect: game.imageAspect) }
    let box = game.thumb.map { CardArt(url: $0, kind: .art, aspect: game.thumbAspect) }
    return wide ? image ?? box : box ?? image
}

/// The shapes a Home card takes, width over height: a box-art card from a tall clamshell to a
/// wide SNES box, a Continue card from square to 16:9. Art beyond them is trimmed to fit, and a
/// card whose art's shape is not known takes the fallback (the old card). SovEmu.Web's
/// `CARD_SHAPES`.
public enum CardShapes {
    public static let portrait = (min: 0.65, max: 1.5, fallback: 3.0 / 4.0)
    public static let wide = (min: 1.0, max: 16.0 / 9.0, fallback: 16.0 / 9.0)
}

/// A Home card's height in dp: its width varies with its art, so a row's cards line up. The
/// portrait card's is that of the old 160 dp 3:4 card, the wide card's that of the old 288 dp
/// 16:9 one. SovEmu.Web's `CARD_HEIGHT`.
public enum CardHeight {
    public static let portrait = 640.0 / 3.0
    public static let wide = 162.0
}

/// The shape of a Home card for its art: the art's own, within the card's range.
public func cardAspect(_ aspect: Double?, wide: Bool = false) -> Double {
    let shape = wide ? CardShapes.wide : CardShapes.portrait
    guard let aspect, aspect > 0, aspect.isFinite else { return shape.fallback }
    return min(shape.max, max(shape.min, aspect))
}

/// Where a picture sits, whole, in a box of another shape: its width and height as fractions of
/// the box's.
public struct Fit: Sendable, Hashable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) { (self.width, self.height) = (width, height) }
}

/// Where a picture of shape `picture` sits, whole, in a box of shape `box` (each width over
/// height): a wider picture spans the box's width with bars above and below, a taller one its
/// height with bars at the sides. An unknown shape fills the box.
public func fitWithin(_ picture: Double, _ box: Double) -> Fit {
    guard picture > 0, box > 0, picture.isFinite, box.isFinite else { return Fit(width: 1, height: 1) }
    return picture >= box ? Fit(width: 1, height: box / picture) : Fit(width: picture / box, height: 1)
}

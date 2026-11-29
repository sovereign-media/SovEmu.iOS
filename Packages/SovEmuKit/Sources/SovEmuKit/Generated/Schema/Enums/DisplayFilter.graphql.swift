// @generated
// This file was automatically generated and should not be edited.

@_spi(Internal) import ApolloAPI

extension SovEmuGraphQL {
  /// A way of drawing the game's picture. A system without a choice is drawn `SHARP`.
  nonisolated enum DisplayFilter: String, EnumType {
    /// Crisp square pixels, each the same width at any scale.
    case sharp = "SHARP"
    /// Bilinear: soft edges.
    case smooth = "SMOOTH"
    /// Dark gaps between the lines, nothing else.
    case scanlines = "SCANLINES"
    /// A television: beams that bloom with brightness, and an aperture grille.
    case crt = "CRT"
    /// A handheld's panel: a fine grid between the pixels.
    case lcd = "LCD"
    /// A composite signal: colour bleeds along each line, dithering blends.
    case composite = "COMPOSITE"
  }

}
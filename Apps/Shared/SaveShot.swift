// A save's screenshot, as SovEmu.Web's `SaveShot` (src/components/ui/SaveShot.tsx). The server
// keeps the core's frame as it drew it (256×224 for a SNES, 512×240 for some PlayStation
// screens), so it is stretched here to the shape the player shows the game at
// (`SaveSlot.screenshotAspect`), unsmoothed, and sits whole on black in a box of another shape.
import SovEmuKit
import SwiftUI

struct SaveShot: View {
    let path: String?
    /// The shape the player shows it at, width over height; 4:3 when not known.
    let aspect: Double?
    /// The shape of the box it fills; nil when the box takes the shot's own shape.
    var box: Double?

    var body: some View {
        let shape = aspect.flatMap { $0 > 0 ? $0 : nil } ?? 4.0 / 3.0
        let fit = fitWithin(shape, box ?? shape)
        GeometryReader { proxy in
            RemoteImage(path: path, pixelated: true, stretch: true)
                .frame(width: proxy.size.width * fit.width, height: proxy.size.height * fit.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black)
    }
}

// The game's picture with sharp edges: SovEmu.Android's `SharpDrawer` (its "sharp bilinear"
// shader), done here before the frame reaches the screen. iOS shows frames with
// `AVSampleBufferDisplayLayer`, whose scaling is always linear (its `magnificationFilter` is
// ignored: on the tvOS simulator a 256-pixel SNES frame shown 5.6× had edges 8.5 screen pixels
// wide, as Android's bilinear drawer's, sovereign-media/SovEmu.iOS#47). So each frame is first
// scaled up by a whole number on each axis, every console pixel repeated into a block
// (nearest neighbour), to the first size at least as large as the view. The layer then only
// shrinks it a little, which blends about one screen pixel at an edge (1.5 measured at 2×), as
// Android's shader does. Rounding down instead, and leaving the layer a small enlargement,
// measured softer (2.1). A whole number also keeps every console pixel the same width, where
// nearest neighbour straight to 5.6× would make some a screen pixel wider than others (shimmer
// when the picture scrolls).
//
// Each plane is scaled on its own grid: NV12's CbCr plane is half the luma's size, and is
// expanded by the same factors, so its blocks line up with the luma's.

/// Sizes and the per-plane nearest-neighbour expansion.
public enum SharpScale {
    /// The largest factor used on either axis: past it the frame grows for no visible gain
    /// (a 256-pixel frame at 8× is already 2,048 wide).
    public static let maxFactor = 8

    /// How many times to repeat each pixel across and down: the smallest whole number that makes
    /// the frame at least as large as the view on that axis, from 1 (a view no larger than the
    /// frame, or not laid out yet) to `maxFactor`.
    public static func factors(frameWidth: Int, frameHeight: Int, viewWidth: Int, viewHeight: Int) -> (x: Int, y: Int) {
        func factor(_ frame: Int, _ view: Int) -> Int {
            guard frame > 0, view > frame else { return 1 }
            return min(maxFactor, (view + frame - 1) / frame)
        }
        return (factor(frameWidth, viewWidth), factor(frameHeight, viewHeight))
    }

    /// Copies one 8-bit plane into a larger one by nearest neighbour: each destination pixel
    /// takes the source pixel it falls in. `bytesPerPixel` is 1 for luma and 2 for NV12's
    /// interleaved CbCr (each pair moved together). Rows that come from the same source row are
    /// copied whole from the row before.
    public static func expand(
        from source: UnsafeRawPointer, width: Int, height: Int, stride: Int,
        into destination: UnsafeMutableRawPointer, width outWidth: Int, height outHeight: Int, stride outStride: Int,
        bytesPerPixel: Int
    ) {
        guard width > 0, height > 0, outWidth > 0, outHeight > 0 else { return }
        let columns = (0..<outWidth).map { $0 * width / outWidth }
        let rowBytes = outWidth * bytesPerPixel
        var previous = -1
        for y in 0..<outHeight {
            let from = y * height / outHeight
            let out = destination + y * outStride
            if from == previous {
                out.copyMemory(from: out - outStride, byteCount: rowBytes)
                continue
            }
            previous = from
            let row = source + from * stride
            switch bytesPerPixel {
            case 1:
                let src = row.assumingMemoryBound(to: UInt8.self)
                let dst = out.assumingMemoryBound(to: UInt8.self)
                for x in 0..<outWidth { dst[x] = src[columns[x]] }
            default:
                // CbCr pairs: rows are 2-byte aligned (CoreVideo's strides are), so as UInt16.
                let src = row.assumingMemoryBound(to: UInt16.self)
                let dst = out.assumingMemoryBound(to: UInt16.self)
                for x in 0..<outWidth { dst[x] = src[columns[x]] }
            }
        }
    }
}

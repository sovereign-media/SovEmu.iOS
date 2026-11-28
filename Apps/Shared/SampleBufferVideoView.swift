// The game's picture, drawn by AVFoundation's sample-buffer layer rather than WebRTC's Metal view
// (`RTCMTLVideoView` drew nothing on an Apple TV, nor in the simulators, with LiveKit's build).
// Each decoded frame becomes a pixel buffer: a hardware decoder's own, or a software decoder's
// I420 planes copied into an NV12 one, and is shown at once (no timing of its own: the stream
// is already paced). The picture is stretched to the view, which the player shapes to the
// console's: never cropped. SovEmu.Android's `StreamView` and its `SharpDrawer`.
//
// The layer always scales linearly (it ignores `magnificationFilter`), which blurs pixel art
// over a whole console pixel, so each frame is first scaled up by whole numbers, nearest
// neighbour, to just past the view's size (`SharpScale`): the layer then only shrinks it a
// little, and an edge spreads over one or two screen pixels instead of six to nine
// (sovereign-media/SovEmu.iOS#47).
import Accelerate
import AVFoundation
import CoreVideo
import SovEmuKit
import Synchronization
import UIKit
import WebRTC

final class SampleBufferVideoView: UIView, RTCVideoRenderer, @unchecked Sendable {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    private var display: AVSampleBufferDisplayLayer {
        // A `layerClass` override makes the layer this type.
        layer as! AVSampleBufferDisplayLayer
    }

    /// Frames arrive on WebRTC's render thread; the pools, the copies and the format are touched
    /// only there. `decoded`: a software decoder's frame as NV12; `sharp`: a frame scaled up.
    private var decoded = BufferPool()
    private var sharp = BufferPool()
    /// The view's size in screen pixels, set on the main thread when it is laid out and read on
    /// the render thread.
    private let viewPixels = Mutex((width: 0, height: 0))
    /// The last frame's format, kept while frames match it: made again only when the size or
    /// the decoder's pixel format changes.
    private var format: CMVideoFormatDescription?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        display.videoGravity = .resize
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? contentScaleFactor
        let size = (width: Int((bounds.width * scale).rounded()), height: Int((bounds.height * scale).rounded()))
        viewPixels.withLock { $0 = size }
    }

    func setSize(_ size: CGSize) {}

    func renderFrame(_ frame: RTCVideoFrame?) {
        guard let frame, let pixels = pixelBuffer(frame.buffer), let sample = sample(sharpened(pixels)) else { return }
        let renderer = display.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sample)
    }

    // MARK: - Pixel buffers

    private func pixelBuffer(_ buffer: RTCVideoFrameBuffer) -> CVPixelBuffer? {
        if let native = buffer as? RTCCVPixelBuffer, !native.requiresCropping() { return native.pixelBuffer }
        let i420 = buffer.toI420()
        let (width, height) = (Int(i420.width), Int(i420.height))
        guard let out = decoded.buffer(width: width, height: height, format: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        else { return nil }
        CVPixelBufferLockBaseAddress(out, [])
        defer { CVPixelBufferUnlockBaseAddress(out, []) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(out, 0),
              let uv = CVPixelBufferGetBaseAddressOfPlane(out, 1) else { return nil }
        let yStride = CVPixelBufferGetBytesPerRowOfPlane(out, 0)
        let uvStride = CVPixelBufferGetBytesPerRowOfPlane(out, 1)
        if yStride == Int(i420.strideY) {
            y.copyMemory(from: i420.dataY, byteCount: yStride * height)
        } else {
            for row in 0..<height {
                (y + row * yStride).copyMemory(from: i420.dataY + row * Int(i420.strideY), byteCount: width)
            }
        }
        // U and V interleaved into NV12's CbCr plane in one vectorised pass.
        let (cw, ch) = (vImagePixelCount(i420.chromaWidth), vImagePixelCount(i420.chromaHeight))
        var u = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: i420.dataU), height: ch, width: cw,
                              rowBytes: Int(i420.strideU))
        var v = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: i420.dataV), height: ch, width: cw,
                              rowBytes: Int(i420.strideV))
        let error = withUnsafePointer(to: &u) { u in
            withUnsafePointer(to: &v) { v in
                var planes: [UnsafePointer<vImage_Buffer>?] = [u, v]
                var channels: [UnsafeMutableRawPointer?] = [uv, uv + 1]
                return vImageConvert_PlanarToChunky8(&planes, &channels, 2, 2, cw, ch, uvStride, vImage_Flags(kvImageNoFlags))
            }
        }
        return error == kvImageNoError ? out : nil
    }

    /// `frame` scaled up by whole numbers to just past the view (`SharpScale.factors`), each
    /// plane by nearest neighbour; as it is when the view is no larger, or the format is not
    /// 8-bit NV12 (what every decoder here gives).
    private func sharpened(_ frame: CVPixelBuffer) -> CVPixelBuffer {
        let format = CVPixelBufferGetPixelFormatType(frame)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                || format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange else { return frame }
        let (width, height) = (CVPixelBufferGetWidth(frame), CVPixelBufferGetHeight(frame))
        let view = viewPixels.withLock { $0 }
        let factors = SharpScale.factors(frameWidth: width, frameHeight: height, viewWidth: view.width, viewHeight: view.height)
        guard factors != (1, 1),
              let out = sharp.buffer(width: width * factors.x, height: height * factors.y, format: format) else { return frame }
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        CVPixelBufferLockBaseAddress(out, [])
        defer {
            CVPixelBufferUnlockBaseAddress(out, [])
            CVPixelBufferUnlockBaseAddress(frame, .readOnly)
        }
        for plane in 0..<2 {
            guard let from = CVPixelBufferGetBaseAddressOfPlane(frame, plane),
                  let to = CVPixelBufferGetBaseAddressOfPlane(out, plane) else { return frame }
            SharpScale.expand(
                from: from, width: CVPixelBufferGetWidthOfPlane(frame, plane),
                height: CVPixelBufferGetHeightOfPlane(frame, plane), stride: CVPixelBufferGetBytesPerRowOfPlane(frame, plane),
                into: to, width: CVPixelBufferGetWidthOfPlane(out, plane), height: CVPixelBufferGetHeightOfPlane(out, plane),
                stride: CVPixelBufferGetBytesPerRowOfPlane(out, plane), bytesPerPixel: plane == 0 ? 1 : 2)
        }
        // A hardware decoder's colour space and range go with the picture.
        CVBufferPropagateAttachments(frame, out)
        return out
    }

    /// A sample buffer shown as soon as it is enqueued.
    private func sample(_ pixels: CVPixelBuffer) -> CMSampleBuffer? {
        if format.map({ !CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: pixels) }) ?? true {
            var made: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &made)
            format = made
        }
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: pixels, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample)
        guard let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }
}

/// NV12 buffers of one size and format, the pool remade when either changes. Used on the render
/// thread only.
private struct BufferPool {
    private var pool: CVPixelBufferPool?
    private var made = (width: 0, height: 0, format: OSType(0))

    mutating func buffer(width: Int, height: Int, format: OSType) -> CVPixelBuffer? {
        if pool == nil || made != (width, height, format) {
            let attributes: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: format,
                kCVPixelBufferWidthKey: width,
                kCVPixelBufferHeightKey: height,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            ]
            var created: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &created)
            pool = created
            made = (width, height, format)
        }
        guard let pool else { return nil }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        return out
    }
}

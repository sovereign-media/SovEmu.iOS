// VP9 decoded by the app's own libvpx (SovEmu.iOS#68), as SovEmu.Android's `AppVp9Decoder` and
// `LowLatencyVideoDecoderFactory`: on up to four threads, where LiveKit's libwebrtc picks one at
// every size SovEmu sends, and in 4:4:4 (profile 1), which it doesn't offer, so the server sends
// the 2D systems at their own size with every pixel's colour. The decoding is
// Packages/Libvpx's `AppVp9` (a port of Android's app_vp9.c); which codec goes where, the names
// and the log line are SovEmuKit's `AppVp9`. The Apple TV app's alone: the paused iPhone and
// iPad app keeps WebRTC's decoders (`videoDecoderFactory()`).

import AppVp9
import Foundation
import os
import SovEmuKit
import WebRTC

/// WebRTC's default decoders, except VP9 in 4:2:0 and 4:4:4, which are the app's; and VP9 in
/// 4:4:4 (profile 1) offered beside WebRTC's own codecs.
final class AppVideoDecoderFactory: NSObject, RTCVideoDecoderFactory {
    private let library = RTCDefaultVideoDecoderFactory()

    func supportedCodecs() -> [RTCVideoCodecInfo] {
        let listed = library.supportedCodecs()
        let added = AppVp9.supported(listed.map(\.format)).dropFirst(listed.count)
        return listed + added.map { RTCVideoCodecInfo(name: $0.name, parameters: $0.parameters) }
    }

    func createDecoder(_ info: RTCVideoCodecInfo) -> RTCVideoDecoder? {
        switch AppVp9.decoder(for: info.format) {
        case .app(let fullColour): AppVp9Decoder(fullColour: fullColour)
        case .webRtc: library.createDecoder(info)
        }
    }
}

/// One VP9 stream decoded by libvpx on WebRTC's decoder thread, each frame handed on as I420 as
/// soon as it is decoded: a 4:4:4 frame doubled, luma in 2×2 blocks with its own chroma (see
/// app_vp9.h), which `MetalVideoView` and the display filters draw as any other frame.
final class AppVp9Decoder: NSObject, RTCVideoDecoder {
    /// The device's cores, up to `AppVp9.maxThreads`: not the count WebRTC hands
    /// `startDecode`, which is 1 for a decoder made outside it. Known from the start, since
    /// WebRTC reads `implementationName` once, when it makes the decoder.
    static let threads = AppVp9.threads(cores: ProcessInfo.processInfo.activeProcessorCount)

    private static let log = Logger(subsystem: "media.sovereign.sovemu", category: "AppVp9")

    // WebRTC's codec status codes (modules/video_coding/include/video_error_codes.h).
    private static let ok = 0, error = -1, uninitialized = -7

    private let fullColour: Bool
    private var decoder: OpaquePointer?
    private var callback: RTCVideoDecoderCallback?

    init(fullColour: Bool) {
        self.fullColour = fullColour
    }

    deinit {
        if let decoder { app_vp9_close(decoder) }
    }

    func setCallback(_ callback: @escaping RTCVideoDecoderCallback) {
        self.callback = callback
    }

    func startDecode(withNumberOfCores numberOfCores: Int32) -> Int {
        if let decoder { app_vp9_close(decoder) }
        decoder = app_vp9_open(Int32(Self.threads))
        let line = AppVp9.startLine(fullColour: fullColour, threads: Self.threads)
        Self.log.notice("\(line, privacy: .public)")
        streamTrace(line)
        return decoder == nil ? Self.error : Self.ok
    }

    func release() -> Int {
        if let decoder { app_vp9_close(decoder) }
        decoder = nil
        return Self.ok
    }

    func decode(_ encodedImage: RTCEncodedImage, missingFrames: Bool, codecSpecificInfo info: RTCCodecSpecificInfo?,
                renderTimeMs: Int64) -> Int {
        guard let decoder, let callback else { return Self.uninitialized }
        var frame = app_vp9_frame()
        let decoded = encodedImage.buffer.withUnsafeBytes { bytes in
            app_vp9_decode(decoder, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, &frame)
        }
        guard decoded >= 0 else {
            streamTrace("a VP9 frame did not decode")
            return Self.error
        }
        guard decoded == 1 else { return Self.ok }
        let buffer = RTCMutableI420Buffer(width: frame.width, height: frame.height)
        guard app_vp9_copy(decoder, buffer.mutableDataY, buffer.strideY, buffer.mutableDataU, buffer.strideU,
                           buffer.mutableDataV, buffer.strideV) == 1 else { return Self.error }
        let out = RTCVideoFrame(buffer: buffer, rotation: encodedImage.rotation,
                                timeStampNs: encodedImage.captureTimeMs * 1_000_000)
        // WebRTC matches a decoded frame to its encoded one by the RTP timestamp.
        out.timeStamp = Int32(bitPattern: encodedImage.timeStamp)
        callback(out)
        return Self.ok
    }

    func implementationName() -> String {
        AppVp9.name(fullColour: fullColour, threads: Self.threads)
    }
}

private extension RTCVideoCodecInfo {
    var format: CodecFormat { CodecFormat(name: name, parameters: parameters) }
}

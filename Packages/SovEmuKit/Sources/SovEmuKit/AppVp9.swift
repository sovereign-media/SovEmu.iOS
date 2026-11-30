import Foundation

// Which decoder takes each codec WebRTC negotiates, and what the app's own VP9 decoder is called
// (SovEmu.iOS#68), as SovEmu.Android's `LowLatencyVideoDecoderFactory.appVp9` and
// `AppVp9Decoder`. VP9 in 4:2:0 (profile 0) and 4:4:4 (profile 1) is the app's: libvpx on up to
// four threads, where LiveKit's libwebrtc picks one at every size SovEmu sends and offers no
// profile 1, so the server would send the 2D systems doubled in 4:2:0. Anything else is WebRTC's.

/// One codec as WebRTC lists or negotiates it: its name (`VP9`) and SDP parameters.
public struct CodecFormat: Equatable, Sendable {
    public var name: String
    public var parameters: [String: String]

    public init(name: String, parameters: [String: String] = [:]) {
        (self.name, self.parameters) = (name, parameters)
    }
}

public enum AppVp9 {
    /// The most threads a frame is decoded on: the Fire TV Stick's four cores, on Android.
    public static let maxThreads = 4

    /// VP9's profile in a codec's SDP parameters: 0 is 4:2:0, 1 is 4:4:4.
    public static let profileId = "profile-id"

    /// Who decodes a codec.
    public enum Decoder: Equatable, Sendable {
        /// The app's libvpx, in 4:4:4 when `fullColour`.
        case app(fullColour: Bool)
        /// WebRTC's own default decoder.
        case webRtc
    }

    /// The decoder for `format`: VP9 profile 0 (also when no profile is given, as SDP means it)
    /// or 1 goes to the app, anything else (profile 2's 10-bit, another codec) to WebRTC.
    public static func decoder(for format: CodecFormat) -> Decoder {
        guard format.name.uppercased() == "VP9" else { return .webRtc }
        switch format.parameters[profileId] ?? "0" {
        case "0": return .app(fullColour: false)
        case "1": return .app(fullColour: true)
        default: return .webRtc
        }
    }

    /// WebRTC's codecs, and VP9 in 4:4:4 (profile 1) after them unless the library already has
    /// it: offered, so the server sends the 2D systems at their own size with every pixel's colour.
    public static func supported(_ library: [CodecFormat]) -> [CodecFormat] {
        let fullColour = CodecFormat(name: "VP9", parameters: [profileId: "1"])
        return library.contains { decoder(for: $0) == .app(fullColour: true) } ? library : library + [fullColour]
    }

    /// The threads for a device with `cores`: all of them, from one up to `maxThreads`.
    /// WebRTC's own count, which it passes to `startDecode`, is 1 for a decoder made outside it.
    public static func threads(cores: Int) -> Int { min(max(cores, 1), maxThreads) }

    /// The decoder's name in the stats and the capabilities document, with its threads: WebRTC
    /// reads it once, when it makes the decoder.
    public static func name(fullColour: Bool, threads: Int) -> String {
        "libvpx\(fullColour ? " 4:4:4" : "") (app, \(threads) threads)"
    }

    /// The log line when a decoder starts, as SovEmu.Android's: which decoder ran a session.
    public static func startLine(fullColour: Bool, threads: Int) -> String {
        "decoding VP9 (\(fullColour ? "4:4:4" : "4:2:0")) on \(threads) threads"
    }
}

import Foundation

// The gameplay contract's messages (SovEmu's `docs/GAMEPLAY.md`, revision 2), mirroring
// SovEmu.Protocol's `controller.rs` and `control.rs` byte for byte, as SovEmu.Web's protocol.ts
// and SovEmu.Android's Protocol.kt do. `ProtocolTests` checks them against a copy of SovEmu's
// `vectors.json`; change every client together.

/// The two DataChannels' messages: on `input` the controller state (`0x10`) and its ack
/// (`0x90`), binary and little-endian; on `control` one JSON object per text message, its kind
/// in `type`.
public enum WireProtocol {
    /// Unordered, no retransmits: a lost state is replaced by the next.
    public static let inputChannel = "input"
    /// Ordered and reliable: what must arrive (`pause`, `facts`, `stats`; `link`, `pipeline`).
    public static let controlChannel = "control"
    public static let maxPorts = 4
    /// The longest control message, in bytes.
    public static let maxControlLength = 16 * 1024

    static let typeState: UInt8 = 0x10
    static let typeAck: UInt8 = 0x90
    private static let stateHeader = 11
    private static let ackLength = 13
    private static let flagFastForward: UInt8 = 1
    private static let flagRewind: UInt8 = 1 << 1
    private static let flagAnalog: UInt8 = 1 << 2

    /// One port's analog controls: sticks −32768...32767 (x right, y down, libretro's
    /// convention), triggers 0...32767.
    public struct Analog: Equatable, Sendable {
        public var lx: Int, ly: Int, rx: Int, ry: Int, l2: Int, r2: Int

        public init(lx: Int = 0, ly: Int = 0, rx: Int = 0, ry: Int = 0, l2: Int = 0, r2: Int = 0) {
            (self.lx, self.ly, self.rx, self.ry, self.l2, self.r2) = (lx, ly, rx, ry, l2, r2)
        }

        public static let centred = Analog()

        /// A stick axis (−1...1) in libretro's range, with the dead zone (0.15) taken out.
        public static func stick(_ v: Float) -> Int {
            let deadzone: Float = 0.15
            let m = abs(v)
            guard m >= deadzone else { return 0 }
            let scaled = min(1, (m - deadzone) / (1 - deadzone))
            return Int((v < 0 ? -scaled : scaled) * 32767)
        }

        public static func trigger(_ v: Float) -> Int { Int(min(1, max(0, v)) * 32767) }
    }

    /// Everything the controllers hold (`0x10`): every port's buttons, the hotkeys and, when
    /// `analog` is given, every port's sticks (without them the worker centres the sticks).
    public struct ControllerState: Equatable, Sendable {
        /// Up by one for each new state or heartbeat, wrapping; a resend keeps its number.
        public var seq: UInt32
        /// The app's monotonic clock in ms, modulo 2³², echoed in the ack.
        public var clientTimeMs: UInt32
        public var fastForward: Bool
        public var rewind: Bool
        /// Ports 0 up, one bit per libretro `RETRO_DEVICE_ID_JOYPAD_*` id; 1 to 4 of them.
        public var buttons: [UInt16]
        /// One per port in `buttons` (a missing one is centred); nil: every stick centred.
        public var analog: [Analog]?

        public init(seq: UInt32, clientTimeMs: UInt32, fastForward: Bool = false, rewind: Bool = false,
                    buttons: [UInt16], analog: [Analog]? = nil) {
            (self.seq, self.clientTimeMs, self.fastForward, self.rewind) = (seq, clientTimeMs, fastForward, rewind)
            (self.buttons, self.analog) = (buttons, analog)
        }

        public func encode() -> Data {
            let n = min(buttons.count, maxPorts)
            var flags: UInt8 = 0
            if fastForward { flags |= flagFastForward }
            if rewind { flags |= flagRewind }
            if analog != nil { flags |= flagAnalog }
            var out = Data([typeState])
            out.append(contentsOf: withUnsafeBytes(of: seq.littleEndian, Array.init))
            out.append(contentsOf: withUnsafeBytes(of: clientTimeMs.littleEndian, Array.init))
            out.append(flags)
            out.append(UInt8(n))
            for state in buttons.prefix(n) {
                out.append(contentsOf: withUnsafeBytes(of: state.littleEndian, Array.init))
            }
            if let analog {
                for i in 0..<n {
                    let a = i < analog.count ? analog[i] : .centred
                    for v in [a.lx, a.ly, a.rx, a.ry, a.l2, a.r2] {
                        let clamped = Int16(max(-32768, min(32767, v)))
                        out.append(contentsOf: withUnsafeBytes(of: clamped.littleEndian, Array.init))
                    }
                }
            }
            return out
        }

        /// The worker's reading of a state, for the tests' sake: nil for anything else, cut short,
        /// or with no ports or more than four.
        static func decode(_ data: Data) -> ControllerState? {
            let b = [UInt8](data)
            guard b.count >= stateHeader, b[0] == typeState else { return nil }
            let (flags, n) = (b[9], Int(b[10]))
            guard (1...maxPorts).contains(n) else { return nil }
            let buttonsEnd = stateHeader + 2 * n
            let analogEnd = buttonsEnd + (flags & flagAnalog != 0 ? 12 * n : 0)
            guard b.count >= analogEnd else { return nil }
            func i16(_ at: Int) -> Int { Int(Int16(bitPattern: UInt16(b[at]) | UInt16(b[at + 1]) << 8)) }
            let buttons = (0..<n).map { UInt16(b[stateHeader + 2 * $0]) | UInt16(b[stateHeader + 2 * $0 + 1]) << 8 }
            let analog = flags & flagAnalog == 0 ? nil : (0..<n).map { port in
                let at = buttonsEnd + 12 * port
                return Analog(lx: i16(at), ly: i16(at + 2), rx: i16(at + 4), ry: i16(at + 6), l2: i16(at + 8), r2: i16(at + 10))
            }
            return ControllerState(seq: u32(b, 1), clientTimeMs: u32(b, 5), fastForward: flags & flagFastForward != 0,
                                   rewind: flags & flagRewind != 0, buttons: buttons, analog: analog)
        }
    }

    /// The worker took the state `seq` into a frame whose video follows (`0x90`), once a frame:
    /// `clientTimeMs` echoed, for the input round trip and button to frame.
    public struct Ack: Equatable, Sendable {
        public let seq: UInt32
        public let clientTimeMs: UInt32
        /// The emulated frame that took it. It rises by more than the frames shown while
        /// fast-forwarding or running ahead; this app does not use it.
        public let frame: UInt32

        public init(seq: UInt32, clientTimeMs: UInt32, frame: UInt32) {
            (self.seq, self.clientTimeMs, self.frame) = (seq, clientTimeMs, frame)
        }

        /// The worker's writing of an ack, for the tests' sake.
        func encode() -> Data {
            var out = Data([typeAck])
            for v in [seq, clientTimeMs, frame] { out.append(contentsOf: withUnsafeBytes(of: v.littleEndian, Array.init)) }
            return out
        }
    }

    /// Decodes an ack, or returns nil for anything else (another type, or cut short). A data
    /// slice that does not start at index 0 reads the same.
    public static func decodeAck(_ data: Data) -> Ack? {
        let b = [UInt8](data)
        guard b.count >= ackLength, b[0] == typeAck else { return nil }
        return Ack(seq: u32(b, 1), clientTimeMs: u32(b, 5), frame: u32(b, 9))
    }

    private static func u32(_ b: [UInt8], _ at: Int) -> UInt32 {
        UInt32(b[at]) | UInt32(b[at + 1]) << 8 | UInt32(b[at + 2]) << 16 | UInt32(b[at + 3]) << 24
    }

    /// How the worker makes the stream (`pipeline` on the control channel), sent when the stream
    /// starts and when any of it changes. Every key may be missing (an empty or zero default) and
    /// unknown keys are ignored, as `Pipeline` in SovEmu.Protocol.
    public struct Pipeline: Equatable, Sendable, Decodable {
        /// The OpenGL renderer a 3D core draws with; nil for a core that draws on the CPU.
        public var renderer: String?
        /// The renderer is the software one (llvmpipe), not a GPU.
        public var rendererSoftware: Bool
        public var video: Video
        public var audio: Audio
        /// Frames the picture runs ahead of the game (0: off).
        public var runAhead: Int

        public init(renderer: String? = nil, rendererSoftware: Bool = false, video: Video = Video(),
                    audio: Audio = Audio(), runAhead: Int = 0) {
            (self.renderer, self.rendererSoftware, self.video, self.audio, self.runAhead) =
                (renderer, rendererSoftware, video, audio, runAhead)
        }

        enum CodingKeys: String, CodingKey {
            case renderer, video, audio
            case rendererSoftware = "renderer_software", runAhead = "run_ahead"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            renderer = try c.decodeIfPresent(String.self, forKey: .renderer)
            rendererSoftware = try c.decodeIfPresent(Bool.self, forKey: .rendererSoftware) ?? false
            video = try c.decodeIfPresent(Video.self, forKey: .video) ?? Video()
            audio = try c.decodeIfPresent(Audio.self, forKey: .audio) ?? Audio()
            runAhead = try c.decodeIfPresent(Int.self, forKey: .runAhead) ?? 0
        }

        public struct Video: Equatable, Sendable, Decodable {
            /// `vp9`.
            public var codec: String
            /// `libvpx`.
            public var encoder: String
            /// The encoder runs on a GPU.
            public var hardware: Bool
            /// Encoders tried before this one, in order, and why each was given up.
            public var fallbacks: [Fallback]
            /// The encoded picture, before the client scales it.
            public var width: Int
            public var height: Int
            public var fps: Double
            /// The video bitrate as last told to the player, kbit/s (the worker sends a `notice`
            /// when it moves). 0: unknown.
            public var kbps: Int
            /// What held it down when it last fell: `connection`, `client`, or empty.
            public var limitedBy: String
            /// The send-bandwidth estimate now, kbit/s, video and audio together (0: unknown, an
            /// older server): the overlay's "Estimate now".
            public var estimateKbps: Int

            public init(codec: String = "", encoder: String = "", hardware: Bool = false, fallbacks: [Fallback] = [],
                        width: Int = 0, height: Int = 0, fps: Double = 0, kbps: Int = 0, limitedBy: String = "",
                        estimateKbps: Int = 0) {
                (self.codec, self.encoder, self.hardware, self.fallbacks) = (codec, encoder, hardware, fallbacks)
                (self.width, self.height, self.fps) = (width, height, fps)
                (self.kbps, self.limitedBy, self.estimateKbps) = (kbps, limitedBy, estimateKbps)
            }

            enum CodingKeys: String, CodingKey {
                case codec, encoder, hardware, fallbacks, width, height, fps, kbps
                case limitedBy = "limited_by", estimateKbps = "estimate_kbps"
            }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                codec = try c.decodeIfPresent(String.self, forKey: .codec) ?? ""
                encoder = try c.decodeIfPresent(String.self, forKey: .encoder) ?? ""
                hardware = try c.decodeIfPresent(Bool.self, forKey: .hardware) ?? false
                fallbacks = try c.decodeIfPresent([Fallback].self, forKey: .fallbacks) ?? []
                width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
                height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 0
                fps = try c.decodeIfPresent(Double.self, forKey: .fps) ?? 0
                kbps = try c.decodeIfPresent(Int.self, forKey: .kbps) ?? 0
                limitedBy = try c.decodeIfPresent(String.self, forKey: .limitedBy) ?? ""
                estimateKbps = try c.decodeIfPresent(Int.self, forKey: .estimateKbps) ?? 0
            }
        }

        /// An encoder given up, and why.
        public struct Fallback: Equatable, Sendable, Decodable {
            public var encoder: String
            public var reason: String

            public init(encoder: String = "", reason: String = "") {
                (self.encoder, self.reason) = (encoder, reason)
            }

            enum CodingKeys: String, CodingKey { case encoder, reason }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                encoder = try c.decodeIfPresent(String.self, forKey: .encoder) ?? ""
                reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
            }
        }

        public struct Audio: Equatable, Sendable, Decodable {
            /// `opus`.
            public var codec: String
            /// The core's own sample rate, resampled to 48 kHz.
            public var sourceHz: Double
            public var kbps: Int

            public init(codec: String = "", sourceHz: Double = 0, kbps: Int = 0) {
                (self.codec, self.sourceHz, self.kbps) = (codec, sourceHz, kbps)
            }

            enum CodingKeys: String, CodingKey { case codec, kbps, sourceHz = "source_hz" }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                codec = try c.decodeIfPresent(String.self, forKey: .codec) ?? ""
                sourceHz = try c.decodeIfPresent(Double.self, forKey: .sourceHz) ?? 0
                kbps = try c.decodeIfPresent(Int.self, forKey: .kbps) ?? 0
            }
        }
    }

    /// The check of the player's connection before a game starts (`link` on the control channel;
    /// `Link` in SovEmu.Protocol, #243). While `state` is `probing` the worker sends
    /// no video and the loading bar shows "Checking your connection" from `elapsedMs` of
    /// `budgetMs`; once `done` the stream starts at `startKbps`. Every key may be missing (an
    /// empty or zero default) and unknown keys are ignored.
    public struct Link: Equatable, Sendable, Decodable {
        /// `probing`, then `done`; empty for a state this app does not know.
        public var state: String
        /// How long the check has run, and may run, milliseconds.
        public var elapsedMs: Int
        public var budgetMs: Int
        /// `lan`, `direct`, `relay-udp` or `relay-tcp`; empty while unknown. How the player is
        /// connected is the worker's to say, never this app's guess from its candidate statistics
        /// (SovEmu#393).
        public var path: String
        /// Whose address this app's end is: `host`, `nat` (its router's) or `relay`.
        public var clientEnd: String
        /// Whose address the server's end is: `host`, `public` (its router's) or `relay`.
        public var serverEnd: String
        /// The send-bandwidth estimate, kbit/s, video and audio together.
        public var estimateKbps: Int
        /// The video rate the stream starts at, kbit/s, once done.
        public var startKbps: Int
        /// The round trip the worker measures, milliseconds.
        public var rttMs: Double?
        /// `ceiling`, `steady`, `trouble`, `budget`, `unavailable` or `off`; empty while probing.
        public var stoppedBy: String

        public static let probing = "probing"
        public static let done = "done"

        public init(state: String = "", elapsedMs: Int = 0, budgetMs: Int = 0, path: String = "", clientEnd: String = "",
                    serverEnd: String = "", estimateKbps: Int = 0, startKbps: Int = 0, rttMs: Double? = nil,
                    stoppedBy: String = "") {
            (self.state, self.elapsedMs, self.budgetMs, self.path) = (state, elapsedMs, budgetMs, path)
            (self.clientEnd, self.serverEnd) = (clientEnd, serverEnd)
            (self.estimateKbps, self.startKbps, self.rttMs, self.stoppedBy) = (estimateKbps, startKbps, rttMs, stoppedBy)
        }

        enum CodingKeys: String, CodingKey {
            case state, path
            case clientEnd = "client_end", serverEnd = "server_end"
            case elapsedMs = "elapsed_ms", budgetMs = "budget_ms", estimateKbps = "estimate_kbps"
            case startKbps = "start_kbps", rttMs = "rtt_ms", stoppedBy = "stopped_by"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let state = try c.decodeIfPresent(String.self, forKey: .state) ?? ""
            self.state = state == Self.probing || state == Self.done ? state : ""
            elapsedMs = try c.decodeIfPresent(Int.self, forKey: .elapsedMs) ?? 0
            budgetMs = try c.decodeIfPresent(Int.self, forKey: .budgetMs) ?? 0
            path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
            clientEnd = try c.decodeIfPresent(String.self, forKey: .clientEnd) ?? ""
            serverEnd = try c.decodeIfPresent(String.self, forKey: .serverEnd) ?? ""
            estimateKbps = try c.decodeIfPresent(Int.self, forKey: .estimateKbps) ?? 0
            startKbps = try c.decodeIfPresent(Int.self, forKey: .startKbps) ?? 0
            rttMs = try c.decodeIfPresent(Double.self, forKey: .rttMs)
            stoppedBy = try c.decodeIfPresent(String.self, forKey: .stoppedBy) ?? ""
        }
    }
}

extension WireProtocol {
    /// The loading bar from the connection check to the first picture (`loading` on the control
    /// channel; `Progress` in SovEmu.Protocol's loading.rs): worked out by the worker, shown as it
    /// comes. Every key may be missing; unknown keys are ignored.
    public struct Loading: Equatable, Sendable, Decodable {
        /// `checking`, `booting`, `continuing` or `playing`; another a newer worker knows.
        public var stage: String
        /// 0 to 1 along the whole start.
        public var fraction: Double
        public var label: String
        /// The seconds waited, or empty.
        public var detail: String

        public static let checking = "checking"

        public init(stage: String = "", fraction: Double = 0, label: String = "", detail: String = "") {
            (self.stage, self.fraction, self.label, self.detail) = (stage, fraction, label, detail)
        }

        enum CodingKeys: String, CodingKey { case stage, fraction, label, detail }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            stage = try c.decodeIfPresent(String.self, forKey: .stage) ?? ""
            fraction = try c.decodeIfPresent(Double.self, forKey: .fraction) ?? 0
            label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
            detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
        }
    }
}

/// RetroPad buttons (libretro `RETRO_DEVICE_ID_JOYPAD_*`): bit `rawValue` of a port's state.
public enum RetroButton: Int, CaseIterable, Sendable {
    case b = 0, y, select, start, up, down, left, right, a, x, l, r, l2, r2, l3, r3

    public var bit: UInt16 { 1 << UInt16(rawValue) }
}

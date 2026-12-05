import Foundation
import Synchronization

// The messages of both channels that are not the controller state, as SovEmu.Protocol's
// control.rs, SovEmu.Android's `Stream.received` and SovEmu.Web's session read and write them:
// on `input` the worker's acks (`0x90`); on `control` the client's `pause`, `facts` and `stats`
// (`StreamStats.swift`) and the worker's `link`, `pipeline`, `loading` and `notice`. A kind this
// app does not know (a newer worker's) is counted and ignored, never mistaken for another.

extension WireProtocol {
    /// One binary message from the worker on the input channel.
    public enum InputMessage: Equatable, Sendable {
        case ack(Ack)
        /// A type this app does not know: ignored.
        case unknown(type: UInt8)
        /// An ack cut short: ignored.
        case malformed(type: UInt8)
    }

    /// Reads an input channel message by its type byte.
    public static func decodeInputMessage(_ data: Data) -> InputMessage {
        guard let type = data.first else { return .malformed(type: 0) }
        guard type == typeAck else { return .unknown(type: type) }
        return decodeAck(data).map(InputMessage.ack) ?? .malformed(type: type)
    }

    /// One message from the worker on the control channel.
    public enum ControlMessage: Equatable, Sendable {
        case link(Link)
        case pipeline(Pipeline)
        case loading(Loading)
        case notice(Notice)
        /// The connection test's verdict (`test_result`, docs/GAMEPLAY.md section 9).
        case testResult(TestResult)
        /// A `type` this app does not know: ignored.
        case unknown(type: String)
        /// Not a JSON object with a `type`, too long, or a known type of the wrong shape: ignored.
        case malformed
    }

    private struct Typed: Decodable {
        let type: String
    }

    /// Reads a control channel message (one JSON object, its kind in `type`); unknown keys are
    /// ignored.
    public static func decodeControl(_ text: String) -> ControlMessage {
        let data = Data(text.utf8)
        // A message that does not decode is not one this app can act on: malformed is the answer,
        // not an error.
        guard data.count <= maxControlLength, let typed = try? JSONDecoder().decode(Typed.self, from: data) else {
            return .malformed
        }
        switch typed.type {
        case "link": return (try? JSONDecoder().decode(Link.self, from: data)).map(ControlMessage.link) ?? .malformed
        case "pipeline":
            return (try? JSONDecoder().decode(Pipeline.self, from: data)).map(ControlMessage.pipeline) ?? .malformed
        case "loading":
            return (try? JSONDecoder().decode(Loading.self, from: data)).map(ControlMessage.loading) ?? .malformed
        case "notice":
            return (try? JSONDecoder().decode(Notice.self, from: data)).map(ControlMessage.notice) ?? .malformed
        case "test_result":
            // A verdict with nothing to say is not one.
            guard let result = try? JSONDecoder().decode(TestResult.self, from: data), !result.line.isEmpty else {
                return .malformed
            }
            return .testResult(result)
        default: return .unknown(type: typed.type)
        }
    }

    /// `pause`, sent when it changes: the in-game menu is open, so the game holds still until
    /// `false` comes or the channel closes.
    public static func encodePause(_ paused: Bool) -> String {
        #"{"type":"pause","paused":\#(paused)}"#
    }

    /// What this client knows of its own end once it plays (`facts`), sent once known and again
    /// when changed rather than with every `stats`. Each is optional; this app knows its decoder.
    public struct Facts: Equatable, Sendable {
        /// The video decoder (`decoderImplementation`).
        public var decoder: String?
        /// The decoder runs in its low-latency mode.
        public var lowLatencyDecode: Bool?
        /// The TV's low-latency (game) mode was asked for.
        public var gameMode: Bool?
        /// A low-latency Wi-Fi lock is held.
        public var wifiLock: Bool?

        public init(decoder: String? = nil, lowLatencyDecode: Bool? = nil, gameMode: Bool? = nil, wifiLock: Bool? = nil) {
            (self.decoder, self.lowLatencyDecode, self.gameMode, self.wifiLock) = (decoder, lowLatencyDecode, gameMode, wifiLock)
        }

        /// Nothing known yet: nothing to send.
        public var isEmpty: Bool { self == Facts() }
    }

    /// The known facts, in `ClientFacts`'s order.
    public static func encodeFacts(_ facts: Facts) -> String {
        let fields: [(String, String?)] = [
            ("decoder", jsonString(facts.decoder)),
            ("low_latency_decode", facts.lowLatencyDecode.map(String.init)),
            ("game_mode", facts.gameMode.map(String.init)),
            ("wifi_lock", facts.wifiLock.map(String.init)),
        ]
        return controlMessage("facts", fields)
    }

    /// `{"type":"<type>", …}` with the fields that have a value.
    static func controlMessage(_ type: String, _ fields: [(String, String?)]) -> String {
        let body = fields.compactMap { key, value in value.map { ",\"\(key)\":\($0)" } }.joined()
        return #"{"type":"\#(type)"\#(body)}"#
    }

    /// A string as JSON, escaped.
    static func jsonString(_ x: String?) -> String? {
        guard let x, let json = try? JSONEncoder().encode(x) else { return nil }
        return String(decoding: json, as: UTF8.self)
    }
}

/// Sends `facts` once known and again only when they change: one per connection (a new control
/// channel is told them again).
public struct FactsSender: Sendable {
    private var sent: WireProtocol.Facts?

    public init() {}

    /// The message to send for `facts` now, or nil: nothing known yet, or the same as was sent.
    public mutating func next(_ facts: WireProtocol.Facts) -> String? {
        guard !facts.isEmpty, facts != sent else { return nil }
        sent = facts
        return WireProtocol.encodeFacts(facts)
    }
}

/// How many messages of each kind this app did not know (an input channel type byte, or a control
/// message's `type`), for a newer worker's sake: ignored, and each kind said once. Counted on
/// WebRTC's data channel thread, read on any, so behind a Mutex.
public final class UnknownMessages: Sendable {
    /// One kind, and how many came.
    public struct Kind: Equatable, Sendable {
        public let kind: String
        public let count: Int
    }

    private let seen = Mutex<[String: Int]>([:])

    public init() {}

    /// Counts one; true for the first of its kind, which is the one to log.
    @discardableResult
    public func add(_ kind: String) -> Bool {
        seen.withLock { counts in
            counts[kind, default: 0] += 1
            return counts[kind] == 1
        }
    }

    /// Every kind seen, by name.
    public func kinds() -> [Kind] {
        seen.withLock { counts in counts.keys.sorted().map { Kind(kind: $0, count: counts[$0] ?? 0) } }
    }

    /// All the unknown messages so far.
    public var total: Int { seen.withLock { $0.values.reduce(0, +) } }
}

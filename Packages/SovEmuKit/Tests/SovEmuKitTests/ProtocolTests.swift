import Foundation
import Testing
@testable import SovEmuKit

/// The gameplay contract's messages against `vectors.json`, a copy of SovEmu's
/// `SovEmu.Protocol/vectors.json`, which SovEmu.Protocol, SovEmu.Web and SovEmu.Android check too.
struct ProtocolTests {
    /// The shared vectors file.
    struct Vectors: Decodable {
        struct Binary: Decodable {
            let name: String
            let message: [String: JSONValue]
            let hex: String
        }

        struct Text: Decodable {
            let name: String
            let json: String
        }

        let controllerState: [Binary]
        let stateAck: [Binary]
        let controlIn: [Text]
        let controlOut: [Text]

        enum CodingKeys: String, CodingKey {
            case controllerState = "controller_state", stateAck = "state_ack"
            case controlIn = "control_in", controlOut = "control_out"
        }

        static func load() throws -> Vectors {
            let url = try #require(Bundle.module.url(forResource: "vectors", withExtension: "json"))
            return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        }
    }

    /// A JSON value of a vector's `message`.
    enum JSONValue: Decodable, Equatable {
        case number(Double), bool(Bool), array([JSONValue])

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let b = try? c.decode(Bool.self) {
                self = .bool(b)
            } else if let n = try? c.decode(Double.self) {
                self = .number(n)
            } else {
                self = .array(try c.decode([JSONValue].self))
            }
        }

        var number: Double? { if case .number(let n) = self { n } else { nil } }
        var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
        var array: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    }

    private static func bytes(_ hex: String) -> Data {
        let digits = Array(hex.filter { !$0.isWhitespace })
        return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! })
    }

    /// A JSON text as an object, for comparing two writings of one message whatever their order.
    private static func object(_ json: String) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
    }

    @Test func controllerStatesMatchTheSharedVectors() throws {
        let vectors = try Vectors.load()
        #expect(!vectors.controllerState.isEmpty)
        for v in vectors.controllerState {
            let m = v.message
            let state = WireProtocol.ControllerState(
                seq: UInt32(try #require(m["seq"]?.number)), clientTimeMs: UInt32(try #require(m["client_time_ms"]?.number)),
                fastForward: m["fast_forward"]?.bool == true, rewind: m["rewind"]?.bool == true,
                buttons: try #require(m["buttons"]?.array).map { UInt16($0.number ?? -1) },
                analog: try m["analog"]?.array.map { ports in
                    try ports.map { port in
                        let a = try #require(port.array).map { Int($0.number ?? 0) }
                        return WireProtocol.Analog(lx: a[0], ly: a[1], rx: a[2], ry: a[3], l2: a[4], r2: a[5])
                    }
                })
            #expect(state.encode() == Self.bytes(v.hex), "\(v.name): encode")
            #expect(WireProtocol.ControllerState.decode(Self.bytes(v.hex)) == state, "\(v.name): decode")
        }
    }

    @Test func acksMatchTheSharedVectors() throws {
        let vectors = try Vectors.load()
        #expect(!vectors.stateAck.isEmpty)
        for v in vectors.stateAck {
            let ack = WireProtocol.Ack(seq: UInt32(try #require(v.message["seq"]?.number)),
                                       clientTimeMs: UInt32(try #require(v.message["client_time_ms"]?.number)),
                                       frame: UInt32(try #require(v.message["frame"]?.number)))
            #expect(ack.encode() == Self.bytes(v.hex), "\(v.name): encode")
            #expect(WireProtocol.decodeAck(Self.bytes(v.hex)) == ack, "\(v.name): decode")
            #expect(WireProtocol.decodeInputMessage(Self.bytes(v.hex)) == .ack(ack), "\(v.name): read by its type")
        }
    }

    /// What this app sends on the control channel writes each of the shared messages: the same
    /// keys and values (numbers this app keeps whole are compared to within rounding).
    @Test func theClientsControlMessagesMatchTheSharedVectors() throws {
        let vectors = try Vectors.load()
        let cases = Dictionary(uniqueKeysWithValues: vectors.controlIn.map { ($0.name, $0.json) })
        #expect(WireProtocol.encodePause(true) == cases["pause"], "written as SovEmu.Protocol writes it")
        #expect(WireProtocol.encodePause(false) == #"{"type":"pause","paused":false}"#)
        let facts = WireProtocol.Facts(decoder: "c2.android.vp9.decoder", lowLatencyDecode: true, gameMode: true,
                                       wifiLock: false)
        #expect(WireProtocol.encodeFacts(facts) == cases["facts"])

        let expected = try Self.object(try #require(cases["stats"]))
        func n(_ key: String) -> Double? { (expected[key] as? NSNumber)?.doubleValue }
        func whole(_ key: String) -> Int64? { n(key).map { Int64($0.rounded()) } }
        let stats = WireProtocol.Stats(
            estimateMs: n("estimate_ms"), inputToFrameMs: whole("input_to_frame_ms"), inputRttP50Ms: whole("input_rtt_p50_ms"),
            inputRttP95Ms: whole("input_rtt_p95_ms"), netRttMs: n("net_rtt_ms"), jitterMs: n("jitter_ms"), decodeMs: n("decode_ms"),
            width: n("width").map { Int($0) }, height: n("height").map { Int($0) }, fps: n("fps"), kbps: n("kbps"),
            packetsLost: n("packets_lost").map { Int($0) }, framesDropped: n("frames_dropped").map { Int($0) },
            decoder: "VideoToolbox", path: expected["path"] as? String)
        let written = try Self.object(WireProtocol.encodeStats(stats))
        #expect(Set(written.allKeys as? [String] ?? []) == Set(expected.allKeys as? [String] ?? []),
                "every key of the vector, and nothing else: no client, no decoder")
        #expect(written["type"] as? String == "stats" && written["path"] as? String == "relay-udp")
        for case let key as String in expected.allKeys where key != "type" && key != "path" {
            let (w, e) = ((written[key] as? NSNumber)?.doubleValue ?? .nan, n(key) ?? .nan)
            #expect(abs(w - e) <= 0.5, "\(key): \(w) for \(e)")
        }
    }

    @Test func theWorkersControlMessagesMatchTheSharedVectors() throws {
        let vectors = try Vectors.load()
        let cases = Dictionary(uniqueKeysWithValues: vectors.controlOut.map { ($0.name, $0.json) })
        #expect(cases.count == vectors.controlOut.count)
        #expect(WireProtocol.decodeControl(try #require(cases["link, probing"])) == .link(WireProtocol.Link(
            state: "probing", elapsedMs: 400, budgetMs: 2000, path: "direct", estimateKbps: 3000)))
        #expect(WireProtocol.decodeControl(try #require(cases["link, done"])) == .link(WireProtocol.Link(
            state: "done", elapsedMs: 1250, budgetMs: 2000, path: "relay-udp", estimateKbps: 9000, startKbps: 6500,
            rttMs: 18.5, stoppedBy: "steady")))
        #expect(WireProtocol.decodeControl(try #require(cases["pipeline"])) == .pipeline(WireProtocol.Pipeline(
            rendererSoftware: false,
            video: .init(codec: "vp9", encoder: "libvpx", hardware: false, width: 256, height: 224, fps: 60.0988,
                         kbps: 5000, limitedBy: "", estimateKbps: 9000),
            audio: .init(codec: "opus", sourceHz: 32040.5, kbps: 128))))
        #expect(WireProtocol.decodeControl(try #require(cases["unknown type"])) == .unknown(type: "something_new"))
        // Every case reads as something: none is refused.
        for v in vectors.controlOut { #expect(WireProtocol.decodeControl(v.json) != .malformed, "\(v.name)") }
    }

    @Test func aControlMessageOfTheWrongShapeIsIgnoredNotMistakenForAnother() {
        // A pipeline that tolerates missing and unknown keys, as a newer worker's may have.
        #expect(WireProtocol.decodeControl(#"{"type":"pipeline","video":{"codec":"vp9","newer":1},"later":true}"#)
            == .pipeline(WireProtocol.Pipeline(video: .init(codec: "vp9"))))
        #expect(WireProtocol.decodeControl(#"{"type":"link","state":"probing","elapsed_ms":100,"newer":1}"#)
            == .link(WireProtocol.Link(state: "probing", elapsedMs: 100)))
        #expect(WireProtocol.decodeControl(#"{"state":"done"}"#) == .malformed, "no type")
        #expect(WireProtocol.decodeControl("[1]") == .malformed)
        #expect(WireProtocol.decodeControl("") == .malformed)
        #expect(WireProtocol.decodeControl(#"{"type":"link","elapsed_ms":"soon"}"#) == .malformed)
        let long = #"{"type":"pipeline","renderer":""# + String(repeating: "x", count: WireProtocol.maxControlLength) + #""}"#
        #expect(WireProtocol.decodeControl(long) == .malformed, "longer than 16 KiB")
    }

    @Test func theInputChannelCarriesOnlyAcksFromTheWorker() {
        // An older worker's ack (`0x81`) and anything else are unknown, never read as an ack.
        #expect(WireProtocol.decodeInputMessage(Data([0x81, 1, 1, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0])) == .unknown(type: 0x81))
        #expect(WireProtocol.decodeInputMessage(Data([0x90, 1, 0, 0, 0, 2, 0, 0])) == .malformed(type: 0x90))
        // Without `frame`, as the first draft of revision 2 had it: cut short.
        #expect(WireProtocol.decodeInputMessage(Data([0x90, 1, 0, 0, 0, 2, 0, 0, 0])) == .malformed(type: 0x90))
        #expect(WireProtocol.decodeInputMessage(Data()) == .malformed(type: 0))
        // A slice that does not start at index 0 (a buffer read part way) reads the same.
        let slice = Data([9, 9, 0x90, 7, 0, 0, 0, 0xe8, 3, 0, 0, 42, 0, 0, 0]).dropFirst(2)
        #expect(WireProtocol.decodeAck(slice) == WireProtocol.Ack(seq: 7, clientTimeMs: 1000, frame: 42))
    }

    @Test func aStateCapsItsPortsAndCarriesSticksOnlyWhenGiven() throws {
        let five = WireProtocol.ControllerState(seq: 1, clientTimeMs: 0, buttons: [1, 2, 3, 4, 5]).encode()
        #expect(five.count == 11 + 2 * 4 && five[10] == 4)
        let sticks = WireProtocol.ControllerState(seq: 1, clientTimeMs: 0, buttons: [0, 0],
                                                  analog: [WireProtocol.Analog(lx: 40000)]).encode()
        // Every port's sticks, a missing one centred, and out of range clamped.
        #expect(sticks.count == 11 + 2 * 2 + 12 * 2 && sticks[9] == 0b100)
        #expect(Array(sticks[15...16]) == [0xff, 0x7f])
        #expect(sticks[27...].allSatisfy { $0 == 0 })
        #expect(WireProtocol.ControllerState.decode(Data([0x10] + [UInt8](repeating: 0, count: 10))) == nil, "no ports")
        #expect(WireProtocol.ControllerState.decode(sticks.dropLast()) == nil, "cut short")
        #expect(RetroButton.b.bit == 1)
        #expect(RetroButton.start.bit == 1 << 3)
        #expect(RetroButton.a.bit == 1 << 8)
        #expect(WireProtocol.Analog.stick(0.1) == 0)
        #expect(WireProtocol.Analog.stick(1) == 32767)
        #expect(WireProtocol.Analog.stick(-1) == -32767)
    }

    @Test func statsAreWrittenWithoutWhatMovedToFactsOrTheOffer() {
        // `stats_are_json_after_the_header` in SovEmu.Protocol: only the known values, in order.
        let stats = WireProtocol.Stats(jitterMs: 1.5, fps: .nan, packetsLost: 2, framesDropped: 3)
        #expect(WireProtocol.encodeStats(stats) == #"{"type":"stats","jitter_ms":1.5,"packets_lost":2,"frames_dropped":3}"#)
        let rounded = WireProtocol.Stats(decodeMs: 4.04, fps: 60, kbps: 4999.96)
        #expect(WireProtocol.encodeStats(rounded) == #"{"type":"stats","decode_ms":4,"fps":60,"kbps":5000}"#)
        // The decoder goes in `facts`, once; the path stays, last as `ClientStats` orders it.
        let path = WireProtocol.Stats(netRttMs: 24, decoder: "VideoToolbox", path: "relay-tcp")
        #expect(WireProtocol.encodeStats(path) == #"{"type":"stats","net_rtt_ms":24,"path":"relay-tcp"}"#)
        #expect(WireProtocol.facts(path) == WireProtocol.Facts(decoder: "VideoToolbox"))
        #expect(WireProtocol.encodeFacts(WireProtocol.Facts(decoder: #"app "vp9""#))
            == #"{"type":"facts","decoder":"app \"vp9\""}"#)
    }

    @Test func factsAreSentOnceKnownThenOnlyWhenTheyChange() {
        var sender = FactsSender()
        #expect(sender.next(WireProtocol.Facts()) == nil, "nothing known yet: nothing to send")
        #expect(sender.next(WireProtocol.Facts(decoder: "libvpx")) == #"{"type":"facts","decoder":"libvpx"}"#)
        #expect(sender.next(WireProtocol.Facts(decoder: "libvpx")) == nil, "not with every second's stats")
        #expect(sender.next(WireProtocol.Facts(decoder: "libvpx 4:4:4")) != nil, "a change is sent")
        // A new connection's sender tells its worker again.
        var next = FactsSender()
        #expect(next.next(WireProtocol.Facts(decoder: "libvpx 4:4:4")) != nil)
    }

    @Test func statsComeFromTheChangeBetweenReadings() {
        var sampler = StatsSampler()
        let first = sampler.sample(StatsReading(at: 10, bytesReceived: 1000, totalDecodeTime: 1, framesDecoded: 100,
                                                framesPerSecond: 60, packetsLost: 1, framesDropped: 2))
        // The first reading has nothing to compare with.
        #expect(first == WireProtocol.Stats(fps: 60, packetsLost: 1, framesDropped: 2))
        let second = sampler.sample(
            StatsReading(at: 11, bytesReceived: 626_000, jitterBufferDelay: 0.6, jitterBufferEmittedCount: 60,
                         totalDecodeTime: 1.24, framesDecoded: 160, framesPerSecond: 60, width: 640, height: 480,
                         packetsLost: 1, framesDropped: 5, networkRttMs: 2.5, decoder: "VideoToolbox"))
        #expect(second.kbps == 5000)
        #expect(abs((second.decodeMs ?? 0) - 4) < 0.001)
        #expect(abs((second.jitterMs ?? 0) - 10) < 0.001)
        #expect(second.framesDropped == 5)
        #expect(second.decoder == "VideoToolbox")
    }

    /// SovEmu.Android's "the audio's delays are per sample played between two readings": sound's
    /// delay is what a change to the audio path (the jitter buffer's cap) is judged by.
    @Test func theAudiosDelaysArePerSamplePlayedBetweenTwoReadings() throws {
        var sampler = StatsSampler()
        var first = StatsReading(at: 1)
        (first.audioJitterBufferDelay, first.audioJitterBufferTargetDelay, first.audioJitterBufferEmittedCount) = (100, 80, 2_000)
        (first.audioPlayoutDelay, first.audioPlayoutSamples) = (50, 1_000)
        let none = sampler.sample(first)
        #expect(none.audioBufferMs == nil)
        #expect(none.rows().first { $0.label == "Audio delay" }?.value == "–")
        // A second later 48000 more samples were played, having waited 60 ms each in the
        // buffer (aiming for 40 ms) and 25 ms in the output.
        var second = first
        second.at = 2
        (second.audioJitterBufferDelay, second.audioJitterBufferTargetDelay) = (100 + 48_000 * 0.060, 80 + 48_000 * 0.040)
        second.audioJitterBufferEmittedCount = 50_000
        (second.audioPlayoutDelay, second.audioPlayoutSamples) = (50 + 48_000 * 0.025, 49_000)
        let stats = sampler.sample(second)
        #expect(abs(try #require(stats.audioBufferMs) - 60) < 0.001)
        #expect(abs(try #require(stats.audioTargetMs) - 40) < 0.001)
        #expect(abs(try #require(stats.audioPlayoutMs) - 25) < 0.001)
        // The overlay shows the wait and what it is aiming for.
        #expect(stats.rows().first { $0.label == "Audio delay" }?.value == "60 ms · target 40")
        // The worker is not sent them.
        #expect(!WireProtocol.encodeStats(stats).contains("audio"))
    }

    @Test func duplicatedPacketsNeverMakeTheLossNegative() {
        // WebRTC counts a duplicate as one fewer lost: video and audio are each clamped before
        // they are added, as the web's stats, so audio's real loss is not hidden by video's
        // duplicates.
        #expect(StatsReading.packetsLost(video: -3, audio: 2) == 2)
        #expect(StatsReading.packetsLost(video: 4, audio: nil) == 4)
        #expect(StatsReading.packetsLost(video: nil, audio: -1) == 0)
        var sampler = StatsSampler()
        #expect(sampler.sample(StatsReading(at: 1, packetsLost: -2)).packetsLost == 0)
    }

    @Test func aChangeInQualityIsSaidWithWhyItFell() {
        func at(_ kbps: Int, _ limitedBy: String = "") -> WireProtocol.Pipeline {
            WireProtocol.Pipeline(video: .init(codec: "vp8", kbps: kbps, limitedBy: limitedBy))
        }
        typealias Notice = WireProtocol.QualityNotice
        #expect(WireProtocol.qualityNotice(before: at(5000), now: at(8400), client: .tv)
            == Notice(line: "Connection improved. Playing at a higher quality.", icon: "wifi-up"))
        #expect(WireProtocol.qualityNotice(before: at(5000), now: at(3300, "connection"), client: .tv)
            == Notice(line: "Slow connection. Playing at a lower quality.", icon: "wifi-alert"))
        #expect(WireProtocol.qualityNotice(before: at(5000), now: at(800, "client"), client: .tv)
            == Notice(line: "This TV is falling behind. Playing at a lower quality.", icon: "gauge"))
        #expect(WireProtocol.qualityNotice(before: at(5000), now: at(800, "client"), client: .tablet)?.line
            == "This tablet is falling behind. Playing at a lower quality.", "the client is named, never \"device\"")
        // Up again after the device fell behind: the connection did not improve.
        #expect(WireProtocol.qualityNotice(before: at(800, "client"), now: at(5000), client: .tv)
            == Notice(line: "Playing at a higher quality.", icon: "gauge"))
        // The first message, an unchanged one, and a server that does not tell say nothing.
        #expect(WireProtocol.qualityNotice(before: nil, now: at(5000), client: .tv) == nil)
        #expect(WireProtocol.qualityNotice(before: at(5000), now: at(5000), client: .tv) == nil)
        #expect(WireProtocol.qualityNotice(before: at(0), now: at(5000), client: .tv) == nil)
        #expect(WireProtocol.qualityNotice(before: at(5000), now: at(0), client: .tv) == nil)
    }

}

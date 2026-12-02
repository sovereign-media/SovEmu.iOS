import Foundation
import Testing
@testable import SovEmuKit

/// Reading WebRTC's stats report: fixtures shaped as LiveKit's iOS build reports them (the ids,
/// types and keys of `RTCStatisticsReport`), decoded from JSON so the values are the
/// `NSNumber`s and `NSString`s the app is handed.
struct StatsReportTests {
    /// Playing through the relay over TCP: the transport names the selected pair.
    static let playing = #"""
    {
      "T01": {"type": "transport", "selectedCandidatePairId": "CPa_b", "dtlsState": "connected"},
      "CPa_b": {"type": "candidate-pair", "state": "succeeded", "nominated": true,
                "currentRoundTripTime": 0.0234, "localCandidateId": "Ia", "remoteCandidateId": "Ib"},
      "CPc_d": {"type": "candidate-pair", "state": "succeeded", "nominated": true,
                "currentRoundTripTime": 0.5, "localCandidateId": "Ic", "remoteCandidateId": "Id"},
      "Ia": {"type": "local-candidate", "candidateType": "relay", "protocol": "udp", "relayProtocol": "tcp"},
      "Ib": {"type": "remote-candidate", "candidateType": "host", "protocol": "udp"},
      "Ic": {"type": "local-candidate", "candidateType": "host", "protocol": "udp"},
      "Id": {"type": "remote-candidate", "candidateType": "host", "protocol": "udp"},
      "IT01V": {"type": "inbound-rtp", "kind": "video", "bytesReceived": 1250000, "jitterBufferDelay": 2.4,
                "jitterBufferEmittedCount": 120, "totalDecodeTime": 0.36, "framesDecoded": 120,
                "framesPerSecond": 60, "frameWidth": 256, "frameHeight": 224, "packetsLost": -2,
                "framesDropped": 1, "decoderImplementation": "libvpx"},
      "IT01A": {"type": "inbound-rtp", "kind": "audio", "packetsLost": 3, "jitterBufferDelay": 4.8,
                "jitterBufferTargetDelay": 3.6, "jitterBufferEmittedCount": 96000},
      "AP": {"type": "media-playout", "kind": "audio", "totalPlayoutDelay": 960, "totalSamplesCount": 96000}
    }
    """#

    /// While the worker checks the connection: no video yet, no audio, a nominated pair but no
    /// transport naming it.
    static let probing = #"""
    {
      "CPa_b": {"type": "candidate-pair", "state": "in-progress", "nominated": false,
                "currentRoundTripTime": 0.9, "localCandidateId": "Ia", "remoteCandidateId": "Ib"},
      "CPc_d": {"type": "candidate-pair", "state": "succeeded", "nominated": true,
                "currentRoundTripTime": 0.012, "localCandidateId": "Ic", "remoteCandidateId": "Id"},
      "Ia": {"type": "local-candidate", "candidateType": "relay", "protocol": "udp"},
      "Ib": {"type": "remote-candidate", "candidateType": "host", "protocol": "udp"},
      "Ic": {"type": "local-candidate", "candidateType": "srflx", "protocol": "udp"},
      "Id": {"type": "remote-candidate", "candidateType": "host", "protocol": "udp"}
    }
    """#

    static func entries(_ json: String) throws -> [String: StatsEntry] {
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [String: Any]])
        return object.mapValues { StatsEntry(type: $0["type"] as? String ?? "", values: $0) }
    }

    @Test func aPlayingReportReadsEveryCounterAndTheSelectedPair() throws {
        let r = StatsReading(report: try Self.entries(Self.playing), timestampUs: 12_500_000)
        #expect(r.at == 12.5)
        #expect(r.hasVideo)
        #expect([r.bytesReceived, r.jitterBufferDelay, r.jitterBufferEmittedCount, r.totalDecodeTime, r.framesDecoded]
            == [1_250_000, 2.4, 120, 0.36, 120])
        #expect(r.framesPerSecond == 60 && r.width == 256 && r.height == 224)
        #expect(r.framesDropped == 1 && r.decoder == "libvpx")
        // The video's -2 (duplicates) counts as none, the audio's 3 as lost.
        #expect(r.packetsLost == 3)
        // The transport's pair, not the other nominated one with its 500 ms.
        #expect(abs((r.networkRttMs ?? 0) - 23.4) < 1e-9)
        #expect(r.local == IceCandidateStats(candidateType: "relay", protocol: "udp", relayProtocol: "tcp"))
        #expect(r.remote == IceCandidateStats(candidateType: "host", protocol: "udp"))
        #expect([r.audioJitterBufferDelay, r.audioJitterBufferTargetDelay, r.audioJitterBufferEmittedCount]
            == [4.8, 3.6, 96000])
        #expect([r.audioPlayoutDelay, r.audioPlayoutSamples] == [960, 96000])
    }

    @Test func beforeTheFirstFrameOnlyThePathIsRead() throws {
        let r = StatsReading(report: try Self.entries(Self.probing), timestampUs: 1_000_000)
        #expect(!r.hasVideo, "the worker sends no video while it checks the connection")
        #expect(r.bytesReceived == 0 && r.framesPerSecond == nil && r.decoder == nil && r.packetsLost == 0)
        // No transport names a pair: the nominated one that succeeded, not the one in progress.
        #expect(abs((r.networkRttMs ?? 0) - 12) < 1e-9)
        #expect(r.local?.candidateType == "srflx")
        #expect(LinkLabels.clientPath(r.local) == "direct")
    }

    @Test func anEmptyReportKnowsNothing() {
        let r = StatsReading(report: [:], timestampUs: 0)
        #expect(r == StatsReading(at: 0, hasVideo: false))
    }

    @Test func valuesOfAnotherTypeReadAsUnknown() {
        // A newer WebRTC might report a key as a string, or a pair id that is not in the report.
        let entries = [
            "V": StatsEntry(type: "inbound-rtp", values: ["kind": "video", "framesPerSecond": "60", "frameWidth": 320]),
            "T": StatsEntry(type: "transport", values: ["selectedCandidatePairId": "missing"]),
        ]
        let r = StatsReading(report: entries, timestampUs: 0)
        #expect(r.framesPerSecond == nil && r.width == 320)
        #expect(r.networkRttMs == nil && r.local == nil)
    }

    @Test func twoReadingsMakeTheStatsTheWorkerIsSent() throws {
        // From the fixture a second apart: the per-second rates come from the change.
        let first = StatsReading(report: try Self.entries(Self.playing), timestampUs: 1_000_000)
        var later = first
        later.at = 2
        later.bytesReceived += 125_000
        later.totalDecodeTime += 0.18
        later.framesDecoded += 60
        var sampler = StatsSampler()
        _ = sampler.sample(first)
        let stats = sampler.sample(later, inputRtts: [20, 30, 40])
        #expect(stats.kbps == 1000)
        #expect(abs((stats.decodeMs ?? 0) - 3) < 1e-9)
        #expect(stats.path == "relay-tcp")
        #expect(stats.inputRttP50Ms == 30)
    }

    // MARK: - The receivers' own reports

    /// The video receiver's report, as `statistics(for:)` gives it: its inbound-rtp and what that
    /// references (the codec, the transport, the transport's selected pair and its candidates),
    /// and nothing else (no audio, no other pair, no certificates read).
    static let videoReceiver = #"""
    {
      "IT01V": {"type": "inbound-rtp", "kind": "video", "transportId": "T01", "codecId": "CIT01_98",
                "bytesReceived": 1250000, "jitterBufferDelay": 2.4, "jitterBufferEmittedCount": 120,
                "totalDecodeTime": 0.36, "framesDecoded": 120, "framesPerSecond": 60, "frameWidth": 256,
                "frameHeight": 224, "packetsLost": 4, "framesDropped": 1, "decoderImplementation": "libvpx"},
      "CIT01_98": {"type": "codec", "mimeType": "video/VP9", "payloadType": 98},
      "T01": {"type": "transport", "selectedCandidatePairId": "CPa_b", "dtlsState": "connected"},
      "CPa_b": {"type": "candidate-pair", "state": "succeeded", "nominated": true,
                "currentRoundTripTime": 0.0234, "localCandidateId": "Ia", "remoteCandidateId": "Ib"},
      "Ia": {"type": "local-candidate", "candidateType": "relay", "protocol": "udp", "relayProtocol": "tcp"},
      "Ib": {"type": "remote-candidate", "candidateType": "host", "protocol": "udp"}
    }
    """#

    /// The audio receiver's: its inbound-rtp, the audio output it references, and the same
    /// transport.
    static let audioReceiver = #"""
    {
      "IT01A": {"type": "inbound-rtp", "kind": "audio", "transportId": "T01", "playoutId": "AP",
                "packetsLost": 3, "jitterBufferDelay": 4.8, "jitterBufferTargetDelay": 3.6,
                "jitterBufferEmittedCount": 96000},
      "AP": {"type": "media-playout", "kind": "audio", "totalPlayoutDelay": 960, "totalSamplesCount": 96000},
      "T01": {"type": "transport", "selectedCandidatePairId": "CPa_b"}
    }
    """#

    @Test func theVideoReceiversReportHasEveryVideoNumberTheRoundTripAndThePath() throws {
        let r = StatsReading(report: try Self.entries(Self.videoReceiver), timestampUs: 12_500_000)
        #expect(r.hasVideo)
        #expect([r.bytesReceived, r.jitterBufferDelay, r.jitterBufferEmittedCount, r.totalDecodeTime, r.framesDecoded]
            == [1_250_000, 2.4, 120, 0.36, 120])
        #expect(r.framesPerSecond == 60 && r.width == 256 && r.height == 224)
        #expect(r.framesDropped == 1 && r.decoder == "libvpx" && r.packetsLost == 4)
        #expect(abs((r.networkRttMs ?? 0) - 23.4) < 1e-9)
        #expect(LinkLabels.clientPath(r.local) == "relay-tcp")
        #expect(r.remote?.candidateType == "host")
        #expect(r.audioJitterBufferEmittedCount == 0, "the audio is the audio receiver's")
    }

    @Test func theTwoReceiversReportsReadAsTheWholeConnectionsReport() throws {
        // What the worker is sent and the overlay shows must not change with the reports asked.
        var receivers = ReceiverStats()
        let readsAudio = receivers.readsAudio()
        #expect(readsAudio, "the first second reads the audio too")
        let video = StatsReading(report: try Self.entries(Self.videoReceiver), timestampUs: 12_500_000)
        let both = receivers.reading(video: video, audio: AudioStats(report: try Self.entries(Self.audioReceiver)))
        var whole = StatsReading(report: try Self.entries(Self.playing), timestampUs: 12_500_000)
        whole.packetsLost += 4 // `playing`'s video counts its duplicates: -2, read as none
        #expect(both == whole)
        #expect(both.packetsLost == 7)
    }

    @Test func theAudioIsReadEveryFifthSecondAndKeptInBetween() throws {
        var receivers = ReceiverStats()
        let reads = (0..<11).map { _ in receivers.readsAudio() }
        #expect(reads == [true, false, false, false, false, true, false, false, false, false, true])
        let video = StatsReading(report: try Self.entries(Self.videoReceiver), timestampUs: 1_000_000)
        let first = receivers.reading(video: video, audio: AudioStats(report: try Self.entries(Self.audioReceiver)))
        // A second without the audio receiver: its packets lost and delays are its last.
        let between = receivers.reading(video: video, audio: nil)
        #expect(between == first)
        #expect(between.packetsLost == 7 && between.audioPlayoutSamples == 96000)
    }

    @Test func onlyTheEntriesReadAreCopiedOutOfTheReport() {
        #expect(!StatsEntry.read.contains("codec") && !StatsEntry.read.contains("certificate"))
        #expect(StatsEntry.read.isSuperset(of: ["inbound-rtp", "transport", "candidate-pair", "local-candidate",
                                                 "remote-candidate", "media-playout"]))
    }

    @Test func theAudiosDelaysStayShownBetweenTheSecondsItIsRead() throws {
        var sampler = StatsSampler()
        var reading = StatsReading(at: 1, framesDecoded: 60)
        (reading.audioJitterBufferDelay, reading.audioJitterBufferTargetDelay, reading.audioJitterBufferEmittedCount) = (0, 0, 0)
        _ = sampler.sample(reading)
        // Five seconds later the audio receiver is read again: 240000 samples, 50 ms each.
        var later = reading
        (later.at, later.framesDecoded) = (6, 360)
        (later.audioJitterBufferDelay, later.audioJitterBufferTargetDelay, later.audioJitterBufferEmittedCount) =
            (240_000 * 0.05, 240_000 * 0.04, 240_000)
        let read = sampler.sample(later)
        #expect(abs(try #require(read.audioBufferMs) - 50) < 1e-9)
        // The next second it is not: the audio counters have not moved, and the delays stay.
        var next = later
        (next.at, next.framesDecoded) = (7, 420)
        let kept = sampler.sample(next)
        #expect(kept.audioBufferMs == read.audioBufferMs && kept.audioTargetMs == read.audioTargetMs)
        #expect(kept.rows().first { $0.label == "Audio delay" }?.value == "50 ms · target 40")
    }

    @Test func theStatsMessageCarriesTheSameKeysFromTheReceiversReports() throws {
        var receivers = ReceiverStats()
        _ = receivers.readsAudio()
        var sampler = StatsSampler()
        let first = StatsReading(report: try Self.entries(Self.videoReceiver), timestampUs: 1_000_000)
        let audio = AudioStats(report: try Self.entries(Self.audioReceiver))
        _ = sampler.sample(receivers.reading(video: first, audio: audio))
        var later = first
        later.at = 2
        (later.bytesReceived, later.totalDecodeTime, later.framesDecoded) = (1_375_000, 0.54, 180)
        (later.jitterBufferDelay, later.jitterBufferEmittedCount) = (3.0, 180)
        let stats = sampler.sample(receivers.reading(video: later, audio: nil), inputRtts: [20, 30], inputToFrameMs: 40)
        let json = try #require(try JSONSerialization.jsonObject(with: Data(WireProtocol.encodeStats(stats).utf8))
            as? [String: Any])
        #expect(Set(json.keys) == ["type", "estimate_ms", "input_to_frame_ms", "input_rtt_p50_ms", "input_rtt_p95_ms",
                                   "net_rtt_ms", "jitter_ms", "decode_ms", "width", "height", "fps", "kbps",
                                   "packets_lost", "frames_dropped", "path"])
        #expect(json["packets_lost"] as? Int == 7 && json["path"] as? String == "relay-tcp")
    }
}

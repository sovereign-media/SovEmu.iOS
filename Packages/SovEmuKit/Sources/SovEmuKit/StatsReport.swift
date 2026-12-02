import Foundation

// Reading a peer connection's stats report, as SovEmu.Android's `Stream.reading` and the web's
// stats sampler: the inbound video and audio, the audio output, and the selected candidate pair
// with both its ends. Here, not in the app, so a captured report is a test fixture.
//
// Once there is video the app asks the video receiver alone for its report each second (its
// inbound-rtp and what that references: the codec, the transport, its selected pair and both
// candidates) and the audio receiver every `ReceiverStats.audioEvery`th second, rather than the
// whole peer connection; and copies only the entries read (`StatsEntry.read`), off WebRTC's
// thread.

/// One entry of WebRTC's stats report (`RTCStatistics`): its `type` and its values, which are
/// `NSNumber`s and `NSString`s as WebRTC hands them over (or as JSON decodes them).
public struct StatsEntry {
    public let type: String
    public let values: [String: Any]

    public init(type: String, values: [String: Any]) {
        (self.type, self.values) = (type, values)
    }

    /// The types `StatsReading` reads: an entry of another (a codec, a certificate) is not copied
    /// out of WebRTC's report.
    public static let read: Set<String> = [
        "inbound-rtp", "media-playout", "transport", "candidate-pair", "local-candidate", "remote-candidate",
    ]
}

/// The audio receiver's part of a reading: read every `ReceiverStats.audioEvery`th second, and
/// kept in between.
public struct AudioStats: Equatable, Sendable {
    /// Lost since the stream began (negative with duplicates, clamped when added).
    public var packetsLost: Double?
    public var jitterBufferDelay: Double = 0
    public var jitterBufferTargetDelay: Double = 0
    public var jitterBufferEmittedCount: Double = 0
    public var playoutDelay: Double = 0
    public var playoutSamples: Double = 0

    public init() {}

    /// The audio in a report: its inbound-rtp and the audio output (`media-playout`).
    public init(report entries: [String: StatsEntry]) {
        let audio = entries.values.first { $0.type == "inbound-rtp" && $0.values["kind"] as? String == "audio" }?.values ?? [:]
        let playout = entries.values.first { $0.type == "media-playout" }?.values ?? [:]
        let num = StatsReading.number
        packetsLost = num(audio, "packetsLost")
        jitterBufferDelay = num(audio, "jitterBufferDelay") ?? 0
        jitterBufferTargetDelay = num(audio, "jitterBufferTargetDelay") ?? 0
        jitterBufferEmittedCount = num(audio, "jitterBufferEmittedCount") ?? 0
        playoutDelay = num(playout, "totalPlayoutDelay") ?? 0
        playoutSamples = num(playout, "totalSamplesCount") ?? 0
    }
}

/// Each second's reading from the receivers' reports: the video receiver's every second, the
/// audio receiver's every `audioEvery`th (sound's counters move slowly, and the overlay shows
/// them averaged), its last values kept in between. Main thread.
public struct ReceiverStats: Sendable {
    public static let audioEvery = 5
    private var ticks = 0
    /// The audio receiver's last reading.
    public private(set) var audio = AudioStats()

    public init() {}

    /// Whether this second's sample asks the audio receiver too: the first, then every
    /// `audioEvery`th.
    public mutating func readsAudio() -> Bool {
        defer { ticks += 1 }
        return ticks % Self.audioEvery == 0
    }

    /// This second's reading: the video receiver's, with the audio receiver's `audio` when it was
    /// read now, else its last.
    public mutating func reading(video: StatsReading, audio: AudioStats?) -> StatsReading {
        if let audio { self.audio = audio }
        return video.adding(self.audio)
    }
}

extension StatsReading {
    /// The reading in a report: `entries` by id, taken at `timestampUs` (microseconds, on a
    /// clock that only moves forward). What a report lacks reads as zero or unknown: before the
    /// first frame there is no inbound video, and before ICE has chosen no pair.
    public init(report entries: [String: StatsEntry], timestampUs: Double) {
        let all = entries.values
        func inbound(_ kind: String) -> [String: Any] {
            all.first { $0.type == "inbound-rtp" && $0.values["kind"] as? String == kind }?.values ?? [:]
        }
        let video = inbound("video")
        // The transport's selected pair, as the web's `selectedPair`; else the nominated one
        // that succeeded (a report without the transport's link to it).
        let selectedId = all.lazy.compactMap { $0.type == "transport" ? $0.values["selectedCandidatePairId"] as? String : nil }.first
        let pair = selectedId.flatMap { entries[$0]?.values } ?? all.first {
            $0.type == "candidate-pair" && Self.bool($0.values, "nominated") && $0.values["state"] as? String == "succeeded"
        }?.values ?? [:]
        func candidate(_ key: String) -> IceCandidateStats? {
            guard let id = pair[key] as? String, let values = entries[id]?.values,
                  let type = values["candidateType"] as? String else { return nil }
            return IceCandidateStats(candidateType: type, protocol: values["protocol"] as? String,
                                     relayProtocol: values["relayProtocol"] as? String)
        }
        let num = Self.number
        self.init(
            at: timestampUs / 1_000_000,
            bytesReceived: num(video, "bytesReceived") ?? 0,
            jitterBufferDelay: num(video, "jitterBufferDelay") ?? 0,
            jitterBufferEmittedCount: num(video, "jitterBufferEmittedCount") ?? 0,
            totalDecodeTime: num(video, "totalDecodeTime") ?? 0,
            framesDecoded: num(video, "framesDecoded") ?? 0,
            framesPerSecond: num(video, "framesPerSecond"),
            width: num(video, "frameWidth").map { Int($0) },
            height: num(video, "frameHeight").map { Int($0) },
            packetsLost: Self.packetsLost(video: num(video, "packetsLost"), audio: nil),
            framesDropped: num(video, "framesDropped").map { Int($0) },
            networkRttMs: num(pair, "currentRoundTripTime").map { $0 * 1000 },
            decoder: video["decoderImplementation"] as? String,
            hasVideo: !video.isEmpty,
            local: candidate("localCandidateId"),
            remote: candidate("remoteCandidateId"))
        self = adding(AudioStats(report: entries))
    }

    /// This reading with the audio receiver's part: its packets lost added (clamped as the
    /// video's), its jitter buffer and output.
    public func adding(_ audio: AudioStats) -> StatsReading {
        var r = self
        r.packetsLost += Int(max(0, audio.packetsLost ?? 0))
        (r.audioJitterBufferDelay, r.audioJitterBufferTargetDelay, r.audioJitterBufferEmittedCount) =
            (audio.jitterBufferDelay, audio.jitterBufferTargetDelay, audio.jitterBufferEmittedCount)
        (r.audioPlayoutDelay, r.audioPlayoutSamples) = (audio.playoutDelay, audio.playoutSamples)
        return r
    }

    /// A finite number, or nil: a value WebRTC leaves out, or one of another type.
    static func number(_ values: [String: Any], _ key: String) -> Double? {
        guard let n = values[key] as? NSNumber else { return nil }
        let x = n.doubleValue
        return x.isFinite ? x : nil
    }

    private static func bool(_ values: [String: Any], _ key: String) -> Bool {
        (values[key] as? NSNumber)?.boolValue ?? false
    }
}

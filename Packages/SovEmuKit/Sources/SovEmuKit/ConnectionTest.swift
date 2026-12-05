// The connection test (SovEmu#395, SovEmu's docs/GAMEPLAY.md section 9) without the WebRTC:
// the verdict, the pings' round trips, the result's rows and the screen's words. Counterparts:
// SovEmu.Web's src/lib/connectionTest.ts and SovEmu.Android's ConnectionTestReport.kt, with the
// same names and cases. The peer itself is the app's (`ConnectionTestPeer`).

import Foundation

extension WireProtocol {
    /// The connection test's verdict (`test_result`): what the check found means for a game, as
    /// the server judges it. Shown as it is; `level` (`good`, `limited`, `slow`) picks the icon
    /// and nothing else.
    public struct TestResult: Equatable, Sendable, Decodable {
        public var level: String
        public var line: String

        public init(level: String = "", line: String = "") {
            (self.level, self.line) = (level, line)
        }

        enum CodingKeys: String, CodingKey { case level, line }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            level = try c.decodeIfPresent(String.self, forKey: .level) ?? ""
            line = try c.decodeIfPresent(String.self, forKey: .line) ?? ""
        }
    }
}

/// What a finished test found: the worker's last `link`, its verdict, and the pings.
public struct TestReport: Equatable, Sendable {
    /// The check as the worker last reported it; nil from a worker that sends none.
    public var link: WireProtocol.Link?
    /// The server's verdict; nil from a worker that gives none.
    public var verdict: WireProtocol.TestResult?
    /// The median round trip of the pings that came back, and the jitter, ms.
    public var rttMs: Double
    public var jitterMs: Double
    public var sent: Int
    public var lost: Int

    public init(link: WireProtocol.Link?, verdict: WireProtocol.TestResult?, rttMs: Double, jitterMs: Double,
                sent: Int, lost: Int) {
        (self.link, self.verdict, self.rttMs, self.jitterMs, self.sent, self.lost) =
            (link, verdict, rttMs, jitterMs, sent, lost)
    }
}

/// A test's outcome: its report, or why it did not finish, in words to show.
public enum ConnectionResult: Equatable, Sendable {
    case ok(TestReport)
    case failed(String)
}

/// How a run is getting on: connecting, then measuring, with the check's reports as they come.
public struct TestProgress: Equatable, Sendable {
    public var measuring: Bool
    public var link: WireProtocol.Link?

    public init(measuring: Bool, link: WireProtocol.Link?) {
        (self.measuring, self.link) = (measuring, link)
    }
}

/// The pings' round trips: sent and received by sequence number, on one clock (ms). Not
/// thread-safe: the app keeps it behind a lock.
public struct PingMeter: Sendable {
    /// How long a ping gets to come back before it counts as lost.
    public static let echoWaitMs = 2000.0
    /// Pings go this often, until the verdict is in.
    public static let pingEveryMs = 100
    /// The fewest pings the round trip is timed on.
    public static let minPings = 10
    /// After connecting, how long the verdict may take (the check runs for at most 10 s).
    public static let verdictWaitMs = 15_000.0

    /// When each ping went, by sequence number; NaN once it is back.
    private var sentAt: [Double] = []
    private var rtts: [Double] = []

    public init() {}

    /// The sequence number of the next ping, sent `at`.
    public mutating func send(at: Double) -> Int {
        sentAt.append(at)
        return sentAt.count - 1
    }

    /// A ping came back `at`. One that is not ours, already back, or past its wait is ignored.
    public mutating func received(_ text: String, at: Double) {
        guard let seq = Int(text.trimmingCharacters(in: .whitespaces)), sentAt.indices.contains(seq) else { return }
        let sent = sentAt[seq]
        guard !sent.isNaN, at - sent <= Self.echoWaitMs else { return }
        sentAt[seq] = .nan
        rtts.append(at - sent)
    }

    public var sent: Int { sentAt.count }
    public var back: Int { rtts.count }

    /// Whether every ping has come back or had its `echoWaitMs`, by `now`.
    public func settled(now: Double) -> Bool {
        !sentAt.contains { !$0.isNaN && now - $0 < Self.echoWaitMs }
    }

    public func report(link: WireProtocol.Link?, verdict: WireProtocol.TestResult?) -> TestReport {
        TestReport(link: link, verdict: verdict, rttMs: median(rtts), jitterMs: jitter(rtts), sent: sent,
                   lost: sent - back)
    }
}

/// The middle value (the upper of the two middle ones), or NaN for none: the web's `median`.
private func median(_ values: [Double]) -> Double {
    values.isEmpty ? .nan : values.sorted()[values.count / 2]
}

/// The mean difference between consecutive round trips, in the order taken (RFC 3550's).
public func jitter(_ rtts: [Double]) -> Double {
    guard rtts.count >= 2 else { return .nan }
    let steps = zip(rtts, rtts.dropFirst()).map { abs($1 - $0) }
    return steps.reduce(0, +) / Double(steps.count)
}

/// A round trip or jitter: one decimal under 10 ms, whole from 10.
private func ms(_ x: Double) -> String {
    guard x.isFinite else { return "–" }
    return x < 10 ? String(format: "%.1f ms", x) : "\(Int(x.rounded())) ms"
}

/// The rows a result shows, in order: the speed, the round trip and jitter, the pings, then where
/// the link goes, worded as the stats overlay's Network rows.
public func reportRows(_ report: TestReport) -> [(label: String, value: String)] {
    let link = report.link
    var rows: [(label: String, value: String)] = []
    if let link, link.state == WireProtocol.Link.done, link.estimateKbps > 0 {
        rows.append(("Speed", LinkLabels.rateLabel(link.estimateKbps)))
    } else {
        rows.append(("Speed", "Not measured"))
    }
    rows.append(("Round trip", ms(report.rttMs)))
    rows.append(("Jitter", ms(report.jitterMs)))
    rows.append(("Pings lost", "\(report.lost) of \(report.sent)"))
    let path = link?.path ?? ""
    if let network = LinkLabels.networkLabel(path) { rows.append(("Network", network)) }
    if !path.isEmpty { rows.append(("TURN server", path.hasPrefix("relay") ? "Yes" : "No")) }
    if let transport = LinkLabels.transportLabel(path) { rows.append(("Transport", transport)) }
    if let pair = LinkLabels.pathLabel(link) { rows.append(("Path", pair)) }
    return rows
}

/// The connection test screen's words, the web client's.
public enum ConnectionTestText {
    public static let title = "Connection test"
    public static let hint = "Measures how a game's stream reaches this device from the server."
    public static let connecting = "Connecting to a game port…"
    public static let test = "Test connection"
    public static let again = "Test again"
    public static let testing = "Testing…"
    public static let noEcho = "Connected, but none of the pings came back."
    public static let notReached = "This device could not reach the game port, nor through the relay."

    /// While the server measures, with its estimate so far.
    public static func measuring(estimateKbps: Int) -> String {
        "Measuring the connection…" + (estimateKbps > 0 ? " \(LinkLabels.rateLabel(estimateKbps))" : "")
    }
}

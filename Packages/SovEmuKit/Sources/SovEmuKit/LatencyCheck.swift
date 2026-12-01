import Foundation

// *Check latency* on the controllers screen, after SovEmu.Android's LatencyCheck.kt (same
// thresholds, words and test cases; the web client has none).

/// *Check latency*: how often a controller sends its state to this device, timed from the
/// timestamps GameController gives each report (`GCPhysicalInputProfile.lastEventTimestamp`).
///
/// Most of what a wireless controller adds is waiting for its next report: a press waits on
/// average half the gap between two. Only a moving stick or trigger reports on every one (a
/// button or the D-pad reports only when it changes), so the check times a stick being moved.
/// What it cannot see is the controller's own processing and the radio's fixed delay before the
/// system has the report, so its numbers are rough: they catch a slow link, not every difference
/// between two controllers.
///
/// Feed it each report's time (`add`, in milliseconds on the uptime clock) for
/// `LatencyCheckDefaults.durationMs` from the first, then read `result()`.
public struct LatencyCheck: Sendable {
    private var times: [Int64] = []
    private var ages: [Int64] = []

    public init() {}

    /// When the first report arrived, or nil before any.
    public var startedAtMs: Int64? { times.first }

    /// One report, stamped `eventTimeMs`; `ageMs` is how long the system took to hand it to the
    /// app (now − its time).
    public mutating func add(_ eventTimeMs: Int64, ageMs: Int64? = nil) {
        times.append(eventTimeMs)
        if let ageMs { ages.append(ageMs) }
    }

    /// True once the check has run its course from the first report, at `nowMs`.
    public func done(nowMs: Int64) -> Bool {
        guard let startedAtMs else { return false }
        return nowMs - startedAtMs >= LatencyCheckDefaults.durationMs
    }

    /// Whether a check begun at `begunMs` is over at `nowMs`: it has run its course, or no report
    /// came in `LatencyCheckDefaults.startTimeoutMs` (the stick was never moved). Android's
    /// `Controller.latencyTick` asks the same.
    public func over(nowMs: Int64, begunMs: Int64) -> Bool {
        done(nowMs: nowMs) || (startedAtMs == nil && nowMs - begunMs >= LatencyCheckDefaults.startTimeoutMs)
    }

    /// The timing, or nil with too few reports to tell (the stick barely moved). A pause in the
    /// movement (a gap over `LatencyCheckDefaults.pauseMs`) is not counted: a still stick sends
    /// nothing.
    public func result() -> Result? {
        let sorted = times.sorted()
        // Timestamps are whole milliseconds: a fast controller's reports can share one, so the
        // typical gap is the moving time over the reports in it, not a median of rounded gaps.
        var span: Int64 = 0
        var gaps: [Int64] = []
        for i in sorted.indices.dropFirst() {
            let gap = sorted[i] - sorted[i - 1]
            if gap > LatencyCheckDefaults.pauseMs { continue }
            span += gap
            gaps.append(gap)
        }
        let count = gaps.count
        if count < LatencyCheckDefaults.minReports || span == 0 { return nil }
        gaps.sort()
        let typical = Double(span) / Double(count)
        let worst = gaps[((gaps.count - 1) * 95) / 100]
        let sortedAges = ages.sorted()
        let dispatch = sortedAges.isEmpty ? nil : sortedAges[sortedAges.count / 2]
        return Result(typicalMs: typical, worstMs: worst, dispatchMs: dispatch, reports: count + 1)
    }

    /// A finished check: the typical and worst (95th percentile) gaps between reports.
    public struct Result: Sendable, Equatable {
        public let typicalMs: Double
        public let worstMs: Int64
        /// The system's hand-off to the app, the median: normally a few milliseconds.
        public let dispatchMs: Int64?
        public let reports: Int

        public init(typicalMs: Double, worstMs: Int64, dispatchMs: Int64?, reports: Int) {
            (self.typicalMs, self.worstMs, self.dispatchMs, self.reports) = (typicalMs, worstMs, dispatchMs, reports)
        }

        public var verdict: Verdict {
            if typicalMs <= LatencyCheckDefaults.goodMs { return .good }
            if typicalMs <= LatencyCheckDefaults.okMs { return .ok }
            return .slow
        }

        /// The headline: the verdict and the typical gap, as `client` words it.
        public func summary(_ client: ClientNoun) -> String {
            let ms = max(1, Int(typicalMs.rounded()))
            switch verdict {
            case .good: return "Good: a report about every \(ms) ms."
            case .ok: return "OK: a report about every \(ms) ms. Fine for most games."
            case .slow: return "Slow: a report only about every \(ms) ms. " + LatencyCheck.slowAdvice(client)
            }
        }

        /// The detail under the headline.
        public var detail: String {
            var out = "Longest gap \(worstMs) ms"
            if let dispatchMs { out += " · reaching the app \(dispatchMs) ms" }
            out += " · \(reports) reports."
            return out
        }
    }

    public enum Verdict: Sendable { case good, ok, slow }

    static func slowAdvice(_ client: ClientNoun) -> String {
        "A controller on a cable or with a USB receiver, or a clear line of sight to this \(client), may help."
    }

    /// Shown while the check runs.
    public static let instruction = "Move the left stick in circles (or squeeze a trigger)…"

    /// Shown with every result, and before a check: what the numbers are, and aren't.
    public static func help(_ client: ClientNoun) -> String {
        "Rough numbers. This times how often the controller sends its state to this \(client), which is most of the "
            + "delay a wireless controller adds. It can't see the controller's processing or the radio's fixed delay, "
            + "so two controllers with the same result can still differ. It needs an analog stick or trigger: buttons "
            + "and the D-pad only send when pressed or released, so they can't be timed."
    }

    /// A controller with no analog stick or trigger.
    public static let noAnalog =
        "This controller has no analog stick or trigger, so it can't be checked: buttons and the D-pad only send "
        + "when pressed or released."

    /// The check ran out with too little movement.
    public static let tooFew = "Not enough movement to time. Keep moving the stick for the whole check, then try again."
}

/// *Check latency*'s timings and thresholds.
public enum LatencyCheckDefaults {
    /// How long the check times, from the first report.
    public static let durationMs: Int64 = 3_000
    /// How long to wait for the first report before giving up.
    public static let startTimeoutMs: Int64 = 10_000
    /// A longer gap is the stick resting, not the link.
    public static let pauseMs: Int64 = 100
    /// Fewer reports than this can't be told from noise.
    public static let minReports = 30
    /// A typical gap up to this is *Good*; up to `okMs` is *OK*; more is *Slow*.
    public static let goodMs = 10.0
    public static let okMs = 20.0
}

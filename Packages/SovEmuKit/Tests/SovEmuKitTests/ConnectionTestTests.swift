// SovEmu.Web's src/lib/connectionTest.test.ts and SovEmu.Android's ConnectionTestReportTest,
// case for case.

import Testing
@testable import SovEmuKit

struct ConnectionTestTests {
    @Test func timesThePingsThatComeBackAndCountsTheRestAsLost() {
        var meter = PingMeter()
        for at in [0.0, 100, 200, 300] { _ = meter.send(at: at) }
        meter.received("0", at: 20)
        meter.received("1", at: 130)
        meter.received("1", at: 140) // a duplicate is not a second round trip
        meter.received("3", at: 325)
        meter.received("2", at: 2300) // back after the 2 s it had: lost
        meter.received("nonsense", at: 50)
        let report = meter.report(link: nil, verdict: nil)
        #expect(report.rttMs == 25)
        #expect(abs(report.jitterMs - 7.5) < 1e-9)
        #expect(report.sent == 4 && report.lost == 1)
    }

    @Test func waitsForEachPingUntilItIsBackOrItsTwoSecondsAreUp() {
        var meter = PingMeter()
        _ = meter.send(at: 0)
        _ = meter.send(at: 100)
        meter.received("0", at: 10)
        #expect(!meter.settled(now: 500))
        #expect(meter.settled(now: 2100))
    }

    @Test func measuresJitterBetweenConsecutiveRoundTripsAsTheyWereTaken() {
        #expect(jitter([10, 20, 10, 20]) == 10)
        #expect(jitter([10, 10, 10]) == 0)
        #expect(jitter([10]).isNaN)
    }

    @Test func showsTheSpeedTheRoundTripAndThePathAsTheWorkerReportsThem() {
        let link = WireProtocol.Link(state: "done", elapsedMs: 1200, budgetMs: 5000, path: "direct", clientEnd: "nat",
                                     serverEnd: "public", estimateKbps: 18_200, startKbps: 12_500, rttMs: 21,
                                     stoppedBy: "ceiling")
        let rows = reportRows(TestReport(link: link, verdict: nil, rttMs: 23.4, jitterMs: 1.26, sent: 12, lost: 1))
        #expect(rows.map { "\($0.label)=\($0.value)" } == [
            "Speed=18.2 Mbit/s", "Round trip=23 ms", "Jitter=1.3 ms", "Pings lost=1 of 12", "Network=Remote",
            "TURN server=No", "Transport=UDP", "Path=STUN → public address",
        ])
        // An older worker sends no link: the round trip still shows, the speed is not measured.
        let old = reportRows(TestReport(link: nil, verdict: nil, rttMs: 4, jitterMs: .nan, sent: 10, lost: 0))
        #expect(old.map { "\($0.label)=\($0.value)" } == [
            "Speed=Not measured", "Round trip=4.0 ms", "Jitter=–", "Pings lost=0 of 10",
        ])
    }

    @Test func saysWhatItMeasuresWhileItMeasures() {
        #expect(ConnectionTestText.measuring(estimateKbps: 0) == "Measuring the connection…")
        #expect(ConnectionTestText.measuring(estimateKbps: 7400) == "Measuring the connection… 7.4 Mbit/s")
    }
}

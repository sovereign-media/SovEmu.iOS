import Foundation
import Testing
@testable import SovEmuKit

/// *Check latency* times the gaps between a moving stick's reports, and says what they mean: the
/// same cases as SovEmu.Android's LatencyCheckTest.
struct LatencyCheckTests {
    private func check(_ gaps: [Int64], start: Int64 = 1_000) -> LatencyCheck {
        var check = LatencyCheck()
        var t = start
        check.add(t, ageMs: 2)
        for gap in gaps {
            t += gap
            check.add(t, ageMs: 2)
        }
        return check
    }

    @Test func aReportEvery8MsIsGood() throws {
        let result = try #require(check(Array(repeating: 8, count: 100)).result())
        #expect(abs(result.typicalMs - 8) < 0.01)
        #expect(result.worstMs == 8)
        #expect(result.verdict == .good)
        #expect(result.summary(.tv) == "Good: a report about every 8 ms.")
        #expect(result.detail == "Longest gap 8 ms · reaching the app 2 ms · 101 reports.")
    }

    @Test func aReportEvery15MsIsOkEvery30MsSlowAndSaysWhatMayHelp() throws {
        #expect(try #require(check(Array(repeating: 15, count: 60)).result()).verdict == .ok)
        let slow = try #require(check(Array(repeating: 30, count: 60)).result())
        #expect(slow.verdict == .slow)
        #expect(slow.summary(.tv).hasPrefix("Slow: a report only about every 30 ms. "))
        #expect(slow.summary(.tv).contains("USB receiver"))
    }

    /// 4 ms reports stamped in whole milliseconds, some landing on the same one.
    @Test func aFastControllersReportsThatShareAMillisecondStillTimeRight() throws {
        let gaps: [Int64] = (0..<200).map { $0 % 2 == 0 ? 0 : 8 }
        let result = try #require(check(gaps).result())
        #expect(abs(result.typicalMs - 4) < 0.01)
    }

    @Test func theStickRestingBetweenMovementsIsNotCountedAsTheLink() throws {
        let gaps = Array(repeating: Int64(10), count: 40) + [800] + Array(repeating: 10, count: 40)
        let result = try #require(check(gaps).result())
        #expect(abs(result.typicalMs - 10) < 0.01)
        #expect(result.worstMs == 10)
    }

    @Test func theWorstGapIsThe95thPercentileSoOneHiccupDoesntMakeIt() throws {
        let gaps = Array(repeating: Int64(8), count: 99) + [60]
        #expect(try #require(check(gaps).result()).worstMs == 8)
    }

    @Test func tooLittleMovementGivesNoResult() {
        #expect(check(Array(repeating: 8, count: 10)).result() == nil)
        #expect(LatencyCheck().result() == nil)
    }

    @Test func theCheckRunsItsCourseFromTheFirstReport() {
        var check = LatencyCheck()
        #expect(!check.done(nowMs: 5_000))
        check.add(1_000)
        #expect(!check.done(nowMs: 3_999))
        #expect(check.done(nowMs: 1_000 + LatencyCheckDefaults.durationMs))
    }

    /// Android's `latencyTick`: a stick never moved ends the check after the start timeout, not
    /// never; once a report has come, only the duration ends it.
    @Test func aCheckNobodyMovesForGivesUpAfterTheStartTimeout() {
        var check = LatencyCheck()
        #expect(!check.over(nowMs: 500 + LatencyCheckDefaults.startTimeoutMs - 1, begunMs: 500))
        #expect(check.over(nowMs: 500 + LatencyCheckDefaults.startTimeoutMs, begunMs: 500))
        check.add(9_000)
        #expect(!check.over(nowMs: 11_000, begunMs: 500))
        #expect(check.over(nowMs: 12_000, begunMs: 500))
    }

    @Test func theHelpSaysTheNumbersAreRoughAndThatItNeedsAnAnalogStick() {
        #expect(LatencyCheck.help(.tv).hasPrefix("Rough numbers."))
        #expect(LatencyCheck.help(.tv).contains("needs an analog stick or trigger"))
        #expect(LatencyCheck.help(.tv).contains("buttons and the D-pad only send when pressed"))
    }
}

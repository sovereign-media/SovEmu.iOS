import Foundation
import Testing
@testable import SovEmuKit

/// The Account screen's Profile facts in words, as SovEmu.Web's `account.test.ts` checks them: the
/// same answer reads the same on every client.
struct AccountTests {
    private static let utc = TimeZone(identifier: "UTC")!

    private static func info(
        joinedAt: String? = "2026-12-01 16:51:40", lastPlayedAt: String? = "2026-12-01 23:30:00",
        saveFiles: Int = 12, saveBytes: Double = 3_565_158, revision: String? = "0123456789abcdef",
        startedAt: Double = 1_000_000
    ) -> AccountInfo {
        AccountInfo(
            username: "ada", role: .admin, joinedAt: joinedAt, gamesPlayed: 7, starts: 19, lastPlayedAt: lastPlayedAt,
            saveBytes: saveBytes, saveFiles: saveFiles,
            server: ServerBuild(version: "0.1.0", revision: revision, startedAt: startedAt))
    }

    // MARK: - The facts' states

    /// Every fact says it is coming while the query is out, never a dash that reads as "none".
    @Test func everyFactLoadsAsAnEllipsis() {
        let facts = AccountFacts(.loading, now: Date(), timeZone: Self.utc)
        let all = [facts.memberSince, facts.gamesPlayed, facts.lastPlayed, facts.saves, facts.serverVersion, facts.serverUptime]
        #expect(all == Array(repeating: "…", count: 6))
    }

    /// A failed query says so, rather than leaving "…" in place forever.
    @Test func everyFactOfAFailedQueryIsUnavailable() {
        let facts = AccountFacts(.failed, now: Date(), timeZone: Self.utc)
        let all = [facts.memberSince, facts.gamesPlayed, facts.lastPlayed, facts.saves, facts.serverVersion, facts.serverUptime]
        #expect(all == Array(repeating: "Unavailable", count: 6))
    }

    @Test func readsAnAnswer() {
        let now = Date(timeIntervalSince1970: 1_000_000 + 3 * 86_400 + 4 * 3600 + 59)
        let facts = AccountFacts(.loaded(Self.info()), now: now, timeZone: Self.utc)
        #expect(facts.memberSince == "1 Dec 2026")
        #expect(facts.gamesPlayed == "7")
        #expect(facts.lastPlayed == "1 Dec 2026")
        #expect(facts.saves == "12 files · 3.4 MB")
        #expect(facts.serverVersion == "0.1.0 (0123456)")
        #expect(facts.serverUptime == "3 days, 4 hours")
    }

    /// Never having played is an answer ("Never"); a missing join date is not one ("—").
    @Test func tellsNeverPlayedFromNothingKnown() {
        let facts = AccountFacts(.loaded(Self.info(joinedAt: nil, lastPlayedAt: nil, saveFiles: 0, saveBytes: 0, revision: nil)),
                                 now: Date(timeIntervalSince1970: 1_000_000), timeZone: Self.utc)
        #expect(facts.memberSince == "—")
        #expect(facts.lastPlayed == "Never")
        #expect(facts.saves == "None")
        #expect(facts.serverVersion == "0.1.0", "a server run from a checkout has no revision")
    }

    // MARK: - Dates

    /// The server's times are UTC: late in the evening in UTC is already tomorrow further east.
    @Test func showsADateInTheDevicesTimeZone() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        #expect(AccountFormat.localDate("2026-12-01 16:51:40", timeZone: Self.utc) == "1 Dec 2026")
        #expect(AccountFormat.localDate("2026-12-01 16:51:40", timeZone: tokyo) == "2 Dec 2026")
    }

    @Test func anUnreadableDateIsNone() {
        #expect(AccountFormat.localDate(nil) == nil)
        #expect(AccountFormat.localDate("") == nil)
        #expect(AccountFormat.localDate("yesterday") == nil)
    }

    // MARK: - Sizes

    /// SovEmu.Web's `formatBytes`: 1024-based, one decimal under 10 and none from 10.
    @Test func sizesAsTheWebDoes() {
        #expect(AccountFormat.bytes(0) == "0 B")
        #expect(AccountFormat.bytes(512) == "512 B")
        #expect(AccountFormat.bytes(1536) == "1.5 KB")
        #expect(AccountFormat.bytes(64 * 1024) == "64 KB")
        #expect(AccountFormat.bytes(4 * 1024 * 1024) == "4.0 MB")
        #expect(AccountFormat.bytes(128 * 1024 * 1024 * 1024) == "128 GB")
    }

    @Test func countsOneSaveFileInTheSingular() {
        #expect(AccountFormat.saves(files: 1, bytes: 512) == "1 file · 512 B")
        #expect(AccountFormat.saves(files: 0, bytes: 512) == "None")
    }

    // MARK: - Uptime

    @Test func uptimeInItsTwoLargestUnits() {
        #expect(AccountFormat.uptime(seconds: 3 * 86_400 + 4 * 3600 + 5 * 60) == "3 days, 4 hours")
        #expect(AccountFormat.uptime(seconds: 5 * 3600 + 12 * 60 + 30) == "5 hours, 12 minutes")
        #expect(AccountFormat.uptime(seconds: 2 * 60 + 59) == "2 minutes")
    }

    @Test func uptimeLeavesOutAZeroSecondUnitAndCountsOneInTheSingular() {
        #expect(AccountFormat.uptime(seconds: 3 * 86_400 + 59 * 60) == "3 days")
        #expect(AccountFormat.uptime(seconds: 86_400 + 3600) == "1 day, 1 hour")
        #expect(AccountFormat.uptime(seconds: 3600 + 60) == "1 hour, 1 minute")
    }

    /// A clock behind the server's must not show a negative uptime.
    @Test func uptimeUnderAMinute() {
        #expect(AccountFormat.uptime(seconds: 59) == "under a minute")
        #expect(AccountFormat.uptime(seconds: -30) == "under a minute")
    }

    // MARK: - Words

    @Test func namesTheRole() {
        #expect(AccountFormat.role(.admin) == "Admin")
        #expect(AccountFormat.role(.viewer) == "Viewer")
    }

    /// The Settings tab's chip: every choice the screensaver offers (0, 3, 5, 10) reads as words.
    @Test func namesTheScreensaversChoice() {
        #expect(AccountFormat.screensaver(minutes: 0) == "Off")
        #expect(AccountFormat.screensaver(minutes: 3) == "After 3 minutes")
        #expect(AccountFormat.screensaver(minutes: 10) == "After 10 minutes")
        #expect(AccountFormat.screensaver(minutes: 1) == "After 1 minute")
    }

    @Test func anEmptyValueIsADash() {
        #expect(AccountFormat.orEmpty(nil) == "—")
        #expect(AccountFormat.orEmpty("  ") == "—")
        #expect(AccountFormat.orEmpty("http://tv:8080") == "http://tv:8080")
    }
}

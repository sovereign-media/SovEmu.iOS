// The Account screen's Profile facts, as SovEmu.Web's `lib/account.ts` and SovEmu.Android's
// account formatting: the `Account` query's answer, and its words (dates, sizes, the server's
// uptime, versions with their commits, and what a fact shows while it loads or when it failed).
import Foundation

/// `Account`: the signed-in user's own facts (`me`) and which server build answers (`buildInfo`).
public struct AccountInfo: Sendable, Equatable {
    public let username: String
    public let role: Role
    /// When the account was made (UTC, `YYYY-MM-DD HH:MM:SS`).
    public let joinedAt: String?
    /// Different games started, and starts in all.
    public let gamesPlayed: Int
    public let starts: Int
    /// The latest game start (UTC, `YYYY-MM-DD HH:MM:SS`); nil if none yet.
    public let lastPlayedAt: String?
    /// Battery saves and states on disk.
    public let saveBytes: Double
    public let saveFiles: Int
    public let server: ServerBuild

    public init(
        username: String, role: Role, joinedAt: String?, gamesPlayed: Int, starts: Int, lastPlayedAt: String?,
        saveBytes: Double, saveFiles: Int, server: ServerBuild
    ) {
        self.username = username
        self.role = role
        self.joinedAt = joinedAt
        self.gamesPlayed = gamesPlayed
        self.starts = starts
        self.lastPlayedAt = lastPlayedAt
        self.saveBytes = saveBytes
        self.saveFiles = saveFiles
        self.server = server
    }
}

/// The server's build: its published version, its commit, and when the process started.
public struct ServerBuild: Sendable, Equatable {
    public let version: String
    public let revision: String?
    /// Unix seconds.
    public let startedAt: Double

    public init(version: String, revision: String?, startedAt: Double) {
        (self.version, self.revision, self.startedAt) = (version, revision, startedAt)
    }
}

/// Where the `Account` query is: asked, failed, or answered.
public enum AccountLoad: Sendable, Equatable {
    case loading
    case failed
    case loaded(AccountInfo)
}

/// The Profile pane's fact values, every one a string to draw as it is.
public struct AccountFacts: Sendable, Equatable {
    public let memberSince: String
    public let gamesPlayed: String
    public let lastPlayed: String
    public let saves: String
    public let serverVersion: String
    public let serverUptime: String

    /// The values for `load`, the uptime measured at `now`, dates in `timeZone`.
    public init(_ load: AccountLoad, now: Date, timeZone: TimeZone = .current) {
        func fact(_ value: (AccountInfo) -> String?) -> String {
            switch load {
            case .loading: AccountFormat.loading
            case .failed: AccountFormat.unavailable
            case .loaded(let info): AccountFormat.orEmpty(value(info))
            }
        }
        memberSince = fact { AccountFormat.localDate($0.joinedAt, timeZone: timeZone) }
        gamesPlayed = fact { String($0.gamesPlayed) }
        // Never played is a fact, not a missing one.
        lastPlayed = fact { AccountFormat.localDate($0.lastPlayedAt, timeZone: timeZone) ?? "Never" }
        saves = fact { AccountFormat.saves(files: $0.saveFiles, bytes: $0.saveBytes) }
        serverVersion = fact { ClientBuild.withCommit($0.server.version, $0.server.revision) }
        serverUptime = fact { AccountFormat.uptime(seconds: now.timeIntervalSince1970 - $0.server.startedAt) }
    }
}

/// The Account screen's words, shared with SovEmu.Web's `lib/account.ts`.
public enum AccountFormat {
    /// A fact's value while its query is out.
    public static let loading = "…"
    /// A fact's value when its query failed.
    public static let unavailable = "Unavailable"
    /// A fact with nothing to show.
    public static let empty = "—"

    /// The value, or `empty` for nothing or blank.
    public static func orEmpty(_ value: String?) -> String {
        guard let value, !value.trimmingCharacters(in: .whitespaces).isEmpty else { return empty }
        return value
    }

    /// The role pill's word: "Admin" or "Viewer".
    public static func role(_ role: Role) -> String {
        role == .admin ? "Admin" : "Viewer"
    }

    /// The screensaver setting's value: `After 5 minutes`, or `Off` for never (0).
    public static func screensaver(minutes: Int) -> String {
        minutes <= 0 ? "Off" : "After \(minutes) \(minutes == 1 ? "minute" : "minutes")"
    }

    /// An SQLite UTC timestamp (`2026-12-01 16:51:40`) as a local date (`1 Dec 2026`); nil when
    /// there is none or it cannot be read.
    public static func localDate(_ sqliteUtc: String?, timeZone: TimeZone = .current) -> String? {
        guard let text = sqliteUtc?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.timeZone = TimeZone(identifier: "UTC")
        parse.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let date = parse.date(from: text) else { return nil }
        let show = DateFormatter()
        // The same words on every client, whatever the device's language: the app is in English.
        show.locale = Locale(identifier: "en_US_POSIX")
        show.timeZone = timeZone
        show.dateFormat = "d MMM yyyy"
        return show.string(from: date)
    }

    /// `12 files · 3.4 MB`, `1 file · 512 B`, or `None` for no files.
    public static func saves(files: Int, bytes: Double) -> String {
        guard files > 0 else { return "None" }
        return "\(files) \(files == 1 ? "file" : "files") · \(self.bytes(bytes))"
    }

    /// A size, 1024-based, one decimal under 10 and none from 10, as SovEmu.Web's `formatBytes`:
    /// `512 B`, `1.5 KB`, `64 KB`, `4.0 MB`, `3.3 GB`.
    public static func bytes(_ bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var n = max(0, bytes)
        var unit = 0
        while n >= 1024, unit < units.count - 1 {
            n /= 1024
            unit += 1
        }
        if unit == 0 { return "\(Int(n)) B" }
        return String(format: n < 10 ? "%.1f" : "%.0f", n) + " " + units[unit]
    }

    /// How long the server has run, in its two largest units: `3 days, 4 hours`, `5 hours, 12
    /// minutes`, `2 minutes`; a zero second unit is left out (`3 days`), and under a minute is
    /// `under a minute`.
    public static func uptime(seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 60 else { return "under a minute" }
        let total = Int(seconds)
        let days = total / 86_400
        let hours = total % 86_400 / 3600
        let minutes = total % 3600 / 60
        func plural(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
        func pair(_ first: String, _ n: Int, _ unit: String) -> String { n == 0 ? first : "\(first), \(plural(n, unit))" }
        if days > 0 { return pair(plural(days, "day"), hours, "hour") }
        if hours > 0 { return pair(plural(hours, "hour"), minutes, "minute") }
        return plural(minutes, "minute")
    }
}

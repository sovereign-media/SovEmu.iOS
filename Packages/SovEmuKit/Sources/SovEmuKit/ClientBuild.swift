// Which build of the app this is, as SovEmu.Android's `ClientBuild` (`core`) and SovEmu.Web's
// `__WEB_VERSION__`. The build stamps the commit into the app's Info.plist (`SovEmuGitSha`, by
// `scripts/stamp-build.sh`); the app reads it and its version back, and the deciding lives here.
import Foundation

public enum ClientBuild {
    /// The commit cut to the 7 characters git shows, as the server's revision is beside it. A
    /// `-dirty` suffix survives the cut: it is what says the commit alone cannot rebuild this.
    public static func shortSha(_ sha: String) -> String {
        let text = sha.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let dash = text.firstIndex(of: "-") else { return String(text.prefix(shortShaLength)) }
        return String(text[..<dash].prefix(shortShaLength)) + text[dash...]
    }

    /// `0.1.0 (abc1234)`: a version with its commit (cut to 7 characters) in brackets, or the
    /// version alone when no commit is known. The Account screen's App version and Server version.
    public static func withCommit(_ version: String, _ commit: String?) -> String {
        let short = shortSha(commit ?? "")
        return short.isEmpty ? version : "\(version) (\(short))"
    }

    private static let shortShaLength = 7
}

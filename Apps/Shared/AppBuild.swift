// This build of the app, read from its Info.plist: the version (project.yml's MARKETING_VERSION)
// and the commit `scripts/stamp-build.sh` writes (`SovEmuGitSha`). The deciding is SovEmuKit's
// `ClientBuild`; this only reads the bundle, as SovEmu.Android reads `BuildConfig`.
import Foundation
import SovEmuKit

enum AppBuild {
    /// `0.1.0`.
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    /// The commit cut to 7 characters (`-dirty` kept), or empty for an unstamped build.
    static var commit: String {
        ClientBuild.shortSha(Bundle.main.infoDictionary?["SovEmuGitSha"] as? String ?? "")
    }

    /// `0.1.0 (abc1234)`, or the version alone with no commit: the Account screen's App version.
    static var label: String { ClientBuild.withCommit(version, commit) }
}

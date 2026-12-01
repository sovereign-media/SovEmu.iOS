import Testing
@testable import SovEmuKit

/// The app's version and commit as the Account screen shows them beside the server's: an admin
/// reads the two side by side, so they are cut and bracketed alike (SovEmu.Web's `withCommit`).
struct ClientBuildTests {
    /// Seven characters, as git shows a commit and as the server's revision is drawn beside it.
    @Test func cutsACommitToSevenCharacters() {
        #expect(ClientBuild.shortSha("0d1f2a3b4c5d6e7f8091a2b3c4d5e6f708192a3b") == "0d1f2a3")
        #expect(ClientBuild.shortSha("0d1f2a3") == "0d1f2a3")
        #expect(ClientBuild.shortSha("  0d1f2a3b4c\n") == "0d1f2a3", "the stamp's whitespace is not part of it")
    }

    /// A build from a tree with uncommitted changes must not read as the clean commit.
    @Test func keepsTheDirtyMarkPastTheCut() {
        #expect(ClientBuild.shortSha("0d1f2a3b4c5d6e7f8091a2b3c4d5e6f708192a3b-dirty") == "0d1f2a3-dirty")
    }

    @Test func bracketsTheCommitAfterTheVersion() {
        #expect(ClientBuild.withCommit("0.1.0", "abc1234def5678") == "0.1.0 (abc1234)")
    }

    /// An unstamped build (no git, no `GITHUB_SHA`) shows its version alone, never `0.1.0 ()`.
    @Test func leavesOutAMissingCommit() {
        #expect(ClientBuild.withCommit("0.1.0", "") == "0.1.0")
        #expect(ClientBuild.withCommit("0.1.0", nil) == "0.1.0")
        #expect(ClientBuild.withCommit("0.1.0", "   ") == "0.1.0")
    }
}

import Foundation
import Testing
@testable import SovEmuKit

/// One start, as the loading screen follows it, and the session clock that times it.
struct StartTrackerTests {
    private func link(_ state: String, elapsedMs: Int = 0) -> WireProtocol.Link {
        WireProtocol.Link(state: state, elapsedMs: elapsedMs, budgetMs: 2000, path: "lan")
    }

    private func checking(_ fraction: Double) -> WireProtocol.Loading {
        WireProtocol.Loading(stage: "checking", fraction: fraction, label: "Checking your connection")
    }

    @Test func theBarNeverMovesBackOverTheWholeStart() {
        var start = StartTracker()
        start.progressed(StartStatus(phase: .content, fraction: 0.6, label: "Loading the game"))
        #expect(start.bar == 0.6, "the server's fraction")
        // A later poll with less does not take it back.
        start.progressed(StartStatus(phase: .core, fraction: 0.15, label: "Loading the emulator"))
        #expect(start.bar == 0.6)
        #expect(start.screen(title: "T", error: nil) == StartScreen(label: "Loading the emulator", fraction: 0.6))
        start.sessionReady()
        start.connecting(attempt: 0)
        #expect(start.bar == 0.85)
        start.loaded(checking(0.91))
        #expect(start.bar == 0.91)
        // The check begun again, or a reconnect: each starts low, and the bar stays.
        start.loaded(checking(0.85))
        #expect(start.bar == 0.91)
        start.connecting(attempt: 1)
        #expect(start.bar == 0.91)
        #expect(start.screen(title: "T", error: nil) == StartScreen(label: "Reconnecting", fraction: start.bar))
    }

    @Test func aLatePollAfterTheSessionIsReadyChangesNothing() {
        var start = StartTracker()
        start.sessionReady()
        start.connecting(attempt: 0)
        start.progressed(StartStatus(phase: .failed, error: "late"))
        #expect(start.progress == nil)
        #expect(start.screen(title: "T", error: nil)?.label == "Connecting")
    }

    @Test func theLinkNamesTheNetworkButNoLongerMovesTheBar() {
        var start = StartTracker()
        start.sessionReady()
        start.connecting(attempt: 0)
        let bar = start.bar
        start.linked(link(WireProtocol.Link.probing, elapsedMs: 1500))
        #expect(start.bar == bar && start.link?.path == "lan")
        #expect(start.screen(title: "T", error: nil)?.label == "Connecting", "the bar waits for the worker's `loading`")
    }

    @Test func eachConnectionCountsItsOwnWaitAndBar() {
        var start = StartTracker()
        start.sessionReady()
        start.connecting(attempt: 0)
        start.loaded(WireProtocol.Loading(stage: "booting", fraction: 0.98, label: "Starting the game", detail: "6 s"))
        start.waited(6200)
        let screen = start.screen(title: "T", error: nil)
        #expect(screen == StartScreen(label: "Starting the game", detail: "6 s", fraction: 0.98))
        start.connecting(attempt: 1)
        #expect(start.loading == nil && start.link == nil && start.waitedMs == 0)
    }

    @Test func thePictureEndsTheLoadingScreenAndItsCount() {
        var start = StartTracker()
        start.sessionReady()
        start.connecting(attempt: 0)
        start.shown()
        start.waited(9000)
        #expect(start.screen(title: "T", error: nil) == nil)
        #expect(start.waitedMs == 0, "a tick after the picture leaves the count alone")
        // A failure still shows over the game.
        #expect(start.screen(title: "T", error: "Lost the connection to the game")?.label == "Lost the connection to the game")
    }

    @Test func givingUpSaysTheGameCouldNotConnect() {
        var start = StartTracker()
        start.sessionReady()
        start.connecting(attempt: 3)
        start.gaveUp()
        #expect(start.screen(title: "T", error: nil)?.label == "Could not connect to the game")
    }

    // MARK: - SessionClock

    @Test func aStillPictureWhilePlayingIsAStallOnce() {
        var clock = SessionClock(nowMs: 10_000)
        #expect(!clock.tick(nowMs: 11_000, frames: 60, playing: true).stalled)
        #expect(!clock.tick(nowMs: 12_000, frames: 60, playing: true).stalled)
        #expect(!clock.tick(nowMs: 13_000, frames: 60, playing: true).stalled)
        let stall = clock.tick(nowMs: 14_000, frames: 60, playing: true)
        #expect(stall == SessionClock.Tick(elapsedMs: 4000, stalled: true))
        #expect(!clock.tick(nowMs: 15_000, frames: 60, playing: true).stalled, "reported once a stall, not every second")
        // Moving again, then still again: a new stall.
        _ = clock.tick(nowMs: 16_000, frames: 61, playing: true)
        _ = clock.tick(nowMs: 18_000, frames: 61, playing: true)
        #expect(clock.tick(nowMs: 19_000, frames: 61, playing: true).stalled)
    }

    @Test func aPauseOrTheStartIsNoStall() {
        var clock = SessionClock(nowMs: 0)
        // Before the first picture (not yet playing), and with the menu open, the picture is
        // still on purpose.
        for s in 1...10 { #expect(!clock.tick(nowMs: Int64(s) * 1000, frames: 0, playing: false).stalled) }
        // Play resumes: the stall is counted from then, not from the last frame before the pause.
        #expect(!clock.tick(nowMs: 11_000, frames: 0, playing: true).stalled)
        #expect(clock.tick(nowMs: 14_000, frames: 0, playing: true).stalled)
    }

    @Test func aLateTickCountsTheTimeNotTheTicks() {
        // A tick held up (the main thread busy) still measures the wait and the stall in time.
        var clock = SessionClock(nowMs: 500)
        _ = clock.tick(nowMs: 1500, frames: 1, playing: true)
        let late = clock.tick(nowMs: 4600, frames: 1, playing: true)
        #expect(late == SessionClock.Tick(elapsedMs: 4100, stalled: true))
    }
}

/// Beginning a start and polling it to `READY` or `FAILED` (`docs/GAMEPLAY.md` section 2), with
/// the server and the clock stubbed.
@MainActor
struct StartFollowerTests {
    private static let session = SessionInfo(
        id: "s1", gameId: 8, system: "nes", title: "T", core: "FCEUmm", width: 256, height: 240, fps: 60,
        connected: false, discs: 1, disc: 1)
    private static let ice = [IceServer(urls: ["stun:a"])]
    private static let ready = StartStatus(phase: .ready, session: session)

    /// A server that answers `begin`, then each poll in turn; the sleeps asked for move its clock.
    @MainActor private final class Server {
        var polls: [Result<StartStatus, Error>]
        var sleeps: [Int64] = []
        var askedForIce: [Bool] = []
        var seen: [StartPhase] = []
        var told: [[IceServer]] = []
        var nowMs: Int64 = 0

        init(_ polls: [Result<StartStatus, Error>]) { self.polls = polls }

        func follow(begin: Result<StartStatus, Error>) async throws -> ReadyStart {
            try await StartFollower.follow(
                begin: { try begin.get() },
                progress: {
                    self.askedForIce.append($0)
                    return try self.polls.removeFirst().get()
                },
                nowMs: { self.nowMs },
                sleep: {
                    self.sleeps.append($0)
                    self.nowMs += $0
                },
                onIceServers: { self.told.append($0) },
                onStatus: { self.seen.append($0.phase) })
        }
    }

    private static let lost = URLError(.networkConnectionLost)

    @Test func itPollsEveryQuarterSecondUntilReadyAndReturnsTheSessionAndTheStartsIceServers() async throws {
        let server = Server([.success(StartStatus(phase: .core)), .success(StartStatus(phase: .content, read: 1, total: 2)),
                             .success(Self.ready)])
        let ready = try await server.follow(begin: .success(StartStatus(phase: .launching, iceServers: Self.ice)))
        #expect(ready == ReadyStart(session: Self.session, iceServers: Self.ice))
        #expect(server.told == [Self.ice], "told once, at the first answer: the connection is made while the game loads")
        #expect(server.askedForIce == [false, false, false], "known from the start: never asked for again")
        #expect(server.seen == [.launching, .core, .content, .ready], "every status reaches the loading bar")
        #expect(server.sleeps == [250, 250, 250])
    }

    @Test func aStartReadyAtOnceIsNotPolled() async throws {
        let server = Server([])
        let begun = StartStatus(phase: .ready, session: Self.session, iceServers: Self.ice)
        #expect(try await server.follow(begin: .success(begun)).session == Self.session)
        #expect(server.sleeps.isEmpty)
    }

    @Test func aFailedStartSaysWhyAndStopsPolling() async {
        let server = Server([.success(StartStatus(phase: .failed, error: "The core could not load the game.")),
                             .success(Self.ready)])
        let error = await #expect(throws: StartFailure.self) {
            try await server.follow(begin: .success(StartStatus(phase: .core, iceServers: Self.ice)))
        }
        #expect(error?.localizedDescription == "The core could not load the game.")
        #expect(server.polls.count == 1, "nothing asked after FAILED")
        #expect(server.seen.last == .failed, "the loading screen shows the failure")
    }

    @Test func aLostBeginAnswerIsFollowedByPollingWhichAsksForTheIceServers() async throws {
        let server = Server([.failure(Self.lost), .success(StartStatus(phase: .content, iceServers: Self.ice)),
                             .success(Self.ready)])
        let ready = try await server.follow(begin: .failure(Self.lost))
        #expect(ready.iceServers == Self.ice)
        #expect(server.askedForIce == [true, true, false], "asked for until they come")
        #expect(server.seen == [.content, .ready])
    }

    @Test func aStartThatNeverBeganIsNotFoundAndThatEndsIt() async {
        let server = Server([.failure(APIError(status: 200, code: "NOT_FOUND", message: "No such start.")), .success(Self.ready)])
        let error = await #expect(throws: APIError.self) { try await server.follow(begin: .failure(Self.lost)) }
        #expect(error?.code == "NOT_FOUND")
        #expect(server.polls.count == 1, "an error the server answered ends the start")
    }

    @Test func pollsWithNoAnswerAreAskedAgainForAMinuteThenTheStartIsGivenUp() async throws {
        // 239 polls without an answer (59.75 s), then one: the start carries on.
        let recovering = Server(Array(repeating: .failure(Self.lost), count: 239) + [.success(Self.ready)])
        #expect(try await recovering.follow(begin: .success(StartStatus(phase: .core, iceServers: Self.ice))).session
            == Self.session)
        // 240 (60 s) without one: the server has forgotten the start by now.
        let gone = Server(Array(repeating: .failure(Self.lost), count: 240) + [.success(Self.ready)])
        await #expect(throws: URLError.self) {
            try await gone.follow(begin: .success(StartStatus(phase: .core, iceServers: Self.ice)))
        }
        #expect(gone.polls.count == 1)
    }

    @Test func readyWithoutASessionMeansAnotherStartReplacedTheGame() async {
        let server = Server([])
        let error = await #expect(throws: StartFailure.self) {
            try await server.follow(begin: .success(StartStatus(phase: .ready, iceServers: Self.ice)))
        }
        #expect(error?.message == "Another start replaced this game.")
    }
}

/// The game's connection as the contract counts it: the peer connection and both channels.
struct GameConnectionTests {
    @Test func connectedOnlyOnceBothChannelsAreOpen() {
        #expect(PeerState.game(.connected, channelsOpen: false) == .connecting)
        #expect(PeerState.game(.connected, channelsOpen: true) == .connected)
        #expect(PeerState.game(.disconnected, channelsOpen: true) == .disconnected)
    }

    @Test func aChannelThatClosesWhileThePeerConnectionStaysUpIsAFailedConnection() {
        // The worker no longer hears the input or the control channel: reconnect, not wait.
        #expect(PeerState.game(.connected, channelsOpen: false, channelsWereOpen: true) == .failed)
        #expect(PeerState.game(.closed, channelsOpen: false, channelsWereOpen: true) == .closed)
    }
}

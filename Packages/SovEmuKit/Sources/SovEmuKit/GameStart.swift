import Foundation

// The loading screen while a game starts, as the other clients' (SovEmu.Web's launch.ts,
// SovEmu.Android's GameStart.kt). The bar is the server's (`docs/GAMEPLAY.md` section 7): before
// the game is ready each `StartStatus` carries its `fraction`, `label` and `detail`, and once
// connected the worker's `loading` messages do, from the check of the connection to the first
// picture. Only the stretch between, while this app reaches the game, is its own: connecting.

/// One line of the loading screen: `label`, its `detail` (seconds, or why), `fraction` 0...1
/// along the whole start.
public struct LaunchView: Sendable, Equatable {
    public let label: String
    public let detail: String
    public let fraction: Double

    public init(label: String, detail: String, fraction: Double) {
        (self.label, self.detail, self.fraction) = (label, detail, fraction)
    }
}

/// How to leave a start that is slow, stuck or failed, under the loading bar: as terse as the
/// web's `Menu: Esc / Select+Start`, with the ☰ button; on an Apple TV the remote's Back (or
/// Play/Pause) opens it, as Android TV's `Menu: Back / Select+Start` says.
#if os(tvOS)
public let loadingHint = "Menu: Back / Select+Start"
#else
public let loadingHint = "Menu: ☰ / Select+Start"
#endif

/// What opens the menu, in the wait for a first picture: the ☰ button, or a TV remote's Back.
#if os(tvOS)
private let menuKey = "Back"
#else
private let menuKey = "☰"
#endif

/// After this long without a picture the wait says how to get out of it.
public let noPictureHintMs: Int64 = 20_000

/// The stretch of the bar that is this app's own, connecting (`docs/GAMEPLAY.md` section 7):
/// from the game being ready towards a little further, most of the way in a few `easeMs`, never
/// arriving, so it never looks stuck. The worker's check of the connection starts from `from`
/// again, and the bar keeps where it got to.
private let connecting = (from: 0.85, to: 0.88, easeMs: 3000.0)

/// Seconds are shown once a wait has lasted this long.
private let secondsFromMs: Int64 = 3000

/// The session is ready and this app is reaching it (ICE, then DTLS): nothing to show of the
/// game yet, and the worker's check of the connection comes once connected. `attempt`: the
/// reconnects so far (`ReconnectWatch`), 0 for the first connection.
public func describeConnecting(waitedMs: Int64, attempt: Int = 0) -> LaunchView {
    let eased = 1 - exp(-Double(max(0, waitedMs)) / connecting.easeMs)
    return LaunchView(label: attempt > 0 ? "Reconnecting" : "Connecting",
                      detail: waitedMs >= secondsFromMs ? "\(waitedMs / 1000) s" : "",
                      fraction: connecting.from + (connecting.to - connecting.from) * eased)
}

/// The loading screen once reconnecting has given up.
public func describeConnectionFailed() -> LaunchView {
    LaunchView(label: "Could not connect to the game",
               detail: "The server's game ports may be unreachable from here · \(menuKey) opens the menu", fraction: 0)
}

/// The worker's bar (`loading`), with this app's hint after a long wait for the first picture
/// (how to open its menu), which the spec allows: `waitedMs` is how long this connection has
/// waited. While the connection is being checked there is nothing to hint at yet.
public func describeLoading(_ loading: WireProtocol.Loading, waitedMs: Int64) -> LaunchView {
    var detail = loading.detail
    if loading.stage != WireProtocol.Loading.checking, waitedMs >= noPictureHintMs {
        detail += (detail.isEmpty ? "" : " · ") + "still no picture: \(menuKey) opens the menu"
    }
    return LaunchView(label: loading.label, detail: detail, fraction: loading.fraction)
}

/// The loading screen's background: a picture, and how it is drawn.
public struct LoadingBackground: Sendable, Equatable {
    public let url: String
    /// A save's screenshot, at the console's own resolution: drawn with sharp pixels.
    public let pixelated: Bool
    /// Box art, which is not a picture of the game being played: blurred into a backdrop.
    public let blurred: Bool

    public init(url: String, pixelated: Bool = false, blurred: Bool = false) {
        (self.url, self.pixelated, self.blurred) = (url, pixelated, blurred)
    }
}

/// What the loading screen shows behind the start (#243), first found of: the screenshot of the
/// save being continued, the game's own screenshot, its box art (blurred). Nil leaves the
/// system's colour.
public func loadingBackground(saveShot: String?, image: String?, boxArt: String?) -> LoadingBackground? {
    if let saveShot, !saveShot.isEmpty { return LoadingBackground(url: saveShot, pixelated: true) }
    if let image, !image.isEmpty { return LoadingBackground(url: image) }
    if let boxArt, !boxArt.isEmpty { return LoadingBackground(url: boxArt, blurred: true) }
    return nil
}

/// The loading screen's status line once the emulator is up: `FCEUmm · 256×224 @ 60.10 fps`.
public func loadingStatus(core: String, width: Int, height: Int, fps: Double) -> String {
    "\(core) · \(width)×\(height) @ \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), fps)) fps"
}

/// Keeps a bar from ever moving backwards (a phase can report less than the one before).
public struct ForwardOnly: Sendable {
    private var highest = 0.0

    public init() {}

    public mutating func next(_ fraction: Double) -> Double {
        highest = max(highest, min(1, max(0, fraction)))
        return highest
    }
}

/// An id for following one start (letters, digits and dashes, as the server requires).
public func newStartId() -> String { UUID().uuidString }

// MARK: - Following a start

/// A start the server reports `FAILED`: its `error`, as the server words it.
public struct StartFailure: Error, LocalizedError, Sendable, Equatable {
    public let message: String
    public var errorDescription: String? { message }
}

/// A start that is `READY`: the session to offer to, and the ICE servers every connection to it
/// uses.
public struct ReadyStart: Sendable, Equatable {
    public let session: SessionInfo
    public let iceServers: [IceServer]
}

/// Starting a game as `docs/GAMEPLAY.md` (section 2) has it, as SovEmu.Web's and SovEmu.Android's
/// start: `beginSession` answers at once with the ICE servers (the connection is made ready
/// while the game loads), then `startProgress` is polled every `pollMs` until the start is
/// `READY` (with the session to connect to) or `FAILED`.
public enum StartFollower {
    /// How often the start's progress is asked for.
    public static let pollMs: Int64 = 250
    /// How long the server may give no answer before the start is given up: it forgets a start
    /// a minute after it finishes.
    public static let giveUpMs: Int64 = 60_000

    /// Begins the start (`begin`) and follows it (`progress`, asked for the ICE servers while
    /// none are known) to the session. `onIceServers` is told them once, as soon as they come (to
    /// make the connection ready), and `onStatus` each status (the loading bar), on the caller's
    /// actor.
    ///
    /// A request with no answer (the network, a timeout, an answer that could not be read) is
    /// followed by polling, a lost `beginSession` answer included, and the start is given up
    /// after `giveUpMs` without one, with the last error. An error the server answered ends the
    /// start (after a lost `beginSession`, `NOT_FOUND` means it never began); so does `FAILED`
    /// (`StartFailure`, the server's words) and `READY` without a session (another start of this
    /// player's replaced the game). Not cancelled when the player leaves: a start left before
    /// `READY` is followed to it, so the session it gives can be stopped.
    public static func follow(
        isolation: isolated (any Actor)? = #isolation,
        begin: () async throws -> StartStatus,
        progress: (_ iceServers: Bool) async throws -> StartStatus,
        nowMs: () -> Int64 = { Int64(ProcessInfo.processInfo.systemUptime * 1000) },
        sleep: (Int64) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
        onIceServers: ([IceServer]) -> Void = { _ in },
        onStatus: (StartStatus) -> Void
    ) async throws -> ReadyStart {
        var lastAnswerMs = nowMs()
        var iceServers: [IceServer]?
        var status: StartStatus?
        do {
            status = try await begin()
        } catch where !answered(error) {
            // Lost on the way back, perhaps after the start began: polling will say.
        }
        while true {
            if let status {
                lastAnswerMs = nowMs()
                if iceServers == nil, let servers = status.iceServers {
                    iceServers = servers
                    onIceServers(servers)
                }
                onStatus(status)
                switch status.phase {
                case .ready:
                    guard let session = status.session else {
                        throw StartFailure(message: "Another start replaced this game.")
                    }
                    guard let iceServers else {
                        throw APIError(status: 200, message: "The server did not say how to connect to the game.")
                    }
                    return ReadyStart(session: session, iceServers: iceServers)
                case .failed:
                    throw StartFailure(message: status.error ?? "The game could not start.")
                default:
                    break
                }
            }
            try await sleep(pollMs)
            do {
                status = try await progress(iceServers == nil)
            } catch where !answered(error) {
                status = nil
                if nowMs() - lastAnswerMs >= giveUpMs { throw error }
            }
        }
    }

    /// The server answered with an error (`NOT_FOUND`, `UNAUTHENTICATED` after renewing), or the
    /// wait was cancelled: either ends the follow. Anything else had no answer.
    private static func answered(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        guard let error = error as? APIError else { return false }
        return error.code != nil || error.isUnauthenticated
    }
}

/// What the player's loading screen shows: `label` and `detail`, over a bar at `fraction` (nil:
/// no bar, an error).
public struct StartScreen: Sendable, Equatable {
    public let label: String
    public let detail: String
    public let fraction: Double?

    public init(label: String, detail: String = "", fraction: Double? = nil) {
        (self.label, self.detail, self.fraction) = (label, detail, fraction)
    }
}

/// The loading screen, one state for the whole start.
public enum GameStart {
    /// `error` (a failure to start, or a lost connection) wins; then the session starting
    /// (`ready` not yet), with the server's bar from its `progress` once it has said (a FAILED
    /// start shows why, without a bar); then, until `pictureShown`: connecting until the worker's
    /// first `loading`, then the worker's bar. The bar never falls below `bar`, the furthest it
    /// has been. `attempt` reconnects so far say "Reconnecting"; `connectionFailed`, reconnecting
    /// gave up before a picture. `waitedMs`: how long this connection has waited.
    public static func screen(
        title: String, error: String?, progress: StartStatus?, bar: Double, ready: Bool,
        loading: WireProtocol.Loading? = nil, pictureShown: Bool, waitedMs: Int64, attempt: Int = 0,
        connectionFailed: Bool = false
    ) -> StartScreen? {
        if let error { return StartScreen(label: error) }
        if connectionFailed, !pictureShown {
            let view = describeConnectionFailed()
            return StartScreen(label: view.label, detail: view.detail)
        }
        if !ready {
            guard let progress else { return StartScreen(label: "Starting \(title)…", fraction: bar) }
            return progress.phase == .failed
                ? StartScreen(label: progress.label, detail: progress.detail)
                : StartScreen(label: progress.label, detail: progress.detail, fraction: max(bar, progress.fraction))
        }
        if pictureShown { return nil }
        let view = loading.map { describeLoading($0, waitedMs: waitedMs) }
            ?? describeConnecting(waitedMs: waitedMs, attempt: attempt)
        return StartScreen(label: view.label, detail: view.detail, fraction: max(bar, view.fraction))
    }
}

// The connection test's peer (SovEmu#395, SovEmu's docs/GAMEPLAY.md section 9): a game's
// connection without the game. Counterparts: SovEmu.Web's runConnectionTest
// (src/lib/connectionTest.ts) and SovEmu.Android's ConnectionTestPeer.kt.
//
// The offer is a game's: a receive-only video track, which the worker pads to measure the link,
// and the `control` channel, which brings the check as `link` and the verdict as `test_result`;
// with a third channel the worker echoes, unordered with no retransmits as a game's input is, for
// the round trip and jitter. The measuring itself is SovEmuKit's (`PingMeter`, `reportRows`).

import Foundation
import SovEmuKit
import Synchronization
import WebRTC

/// Runs the test once with `iceServers` (the STUN servers and the relay, `config()`'s), and
/// closes its connection however it ends, a cancelled run included.
func runConnectionTest(api: SovEmuAPI, iceServers: [IceServer],
                       onProgress: @escaping @Sendable (TestProgress) -> Void) async -> ConnectionResult {
    let peer = ConnectionTestPeer(iceServers: iceServers, onProgress: onProgress)
    defer { peer.close() }
    return await peer.run(api: api)
}

/// `@unchecked Sendable`: WebRTC calls its delegate methods on its own threads, so what they
/// share with the run (the link, the verdict, the pings, whether it opened) is behind `state`'s
/// Mutex; the rest is set in `init` and only read after.
private final class ConnectionTestPeer: NSObject, @unchecked Sendable {
    private struct State {
        var link: WireProtocol.Link?
        var verdict: WireProtocol.TestResult?
        var meter = PingMeter()
    }

    private static let echoLabel = "connection-test"
    private static let gatherMs = 1500
    private static let connectMs = 15_000

    private let state = Mutex(State())
    private let onProgress: @Sendable (TestProgress) -> Void
    private var pc: RTCPeerConnection!
    private var control: RTCDataChannel!
    private var echo: RTCDataChannel!
    /// ICE gathering finished; the echo channel opened (true) or the connection failed (false).
    private let gathered = Latch<Void>()
    private let opened = Latch<Bool>()

    init(iceServers: [IceServer], onProgress: @escaping @Sendable (TestProgress) -> Void) {
        self.onProgress = onProgress
        super.init()
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        config.iceServers = iceServers.map { RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential) }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        pc = Stream.factory.peerConnection(with: config, constraints: constraints, delegate: self)
        let recvOnly = RTCRtpTransceiverInit()
        recvOnly.direction = .recvOnly
        _ = pc.addTransceiver(of: .video, init: recvOnly)
        control = pc.dataChannel(forLabel: WireProtocol.controlChannel, configuration: RTCDataChannelConfiguration())
        control.delegate = self
        let unreliable = RTCDataChannelConfiguration()
        unreliable.isOrdered = false
        unreliable.maxRetransmits = 0
        echo = pc.dataChannel(forLabel: Self.echoLabel, configuration: unreliable)
        echo.delegate = self
    }

    func run(api: SovEmuAPI) async -> ConnectionResult {
        onProgress(TestProgress(measuring: false, link: nil))
        let sdp: String
        do {
            sdp = try await offer()
        } catch {
            return .failed(error.localizedDescription)
        }
        let answer: String
        do {
            answer = try await api.testConnection(sdp: sdp)
            try await setRemote(answer)
        } catch let error as APIError {
            return .failed(error.message)
        } catch {
            return .failed(error.localizedDescription)
        }
        guard await opened.wait(timeoutMs: Self.connectMs) == true else { return .failed(ConnectionTestText.notReached) }
        onProgress(TestProgress(measuring: true, link: state.withLock { $0.link }))

        // Pings every 100 ms until the verdict is in (and at least ten are out), then the last
        // ones get their time to come back.
        let verdictBy = Self.nowMs() + PingMeter.verdictWaitMs
        while !Task.isCancelled {
            let (sent, verdict) = state.withLock { ($0.meter.sent, $0.verdict) }
            guard sent < PingMeter.minPings || (verdict == nil && Self.nowMs() < verdictBy) else { break }
            let seq = state.withLock { $0.meter.send(at: Self.nowMs()) }
            echo.sendData(RTCDataBuffer(data: Data(String(seq).utf8), isBinary: false))
            try? await Task.sleep(for: .milliseconds(PingMeter.pingEveryMs))
        }
        while !Task.isCancelled, !state.withLock({ $0.meter.settled(now: Self.nowMs()) }) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let report = state.withLock { $0.meter.report(link: $0.link, verdict: $0.verdict) }
        return report.sent == report.lost ? .failed(ConnectionTestText.noEcho) : .ok(report)
    }

    /// The offer, set locally, with every candidate gathered or what there is after 1.5 s.
    private func offer() async throws -> String {
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let offer: RTCSessionDescription = try await withCheckedThrowingContinuation { cont in
            pc.offer(for: constraints) { sdp, error in
                if let sdp { cont.resume(returning: sdp) } else { cont.resume(throwing: error ?? APIError(status: 0, message: "no offer")) }
            }
        }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(offer) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
        if pc.iceGatheringState == .complete { gathered.fire(()) }
        _ = await gathered.wait(timeoutMs: Self.gatherMs)
        return pc.localDescription?.sdp ?? offer.sdp
    }

    private func setRemote(_ sdp: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: sdp)) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
    }

    /// Once is enough, more is harmless.
    func close() {
        gathered.fire(())
        opened.fire(false)
        control?.close()
        echo?.close()
        pc?.close()
    }

    private static func nowMs() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
    }
}

extension ConnectionTestPeer: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        if newState == .complete { gathered.fire(()) }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        if newState == .failed { opened.fire(false) }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

extension ConnectionTestPeer: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        if dataChannel.label == Self.echoLabel, dataChannel.readyState == .open { opened.fire(true) }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        let text = String(decoding: buffer.data, as: UTF8.self)
        if dataChannel.label == Self.echoLabel {
            let now = Self.nowMs()
            state.withLock { $0.meter.received(text, at: now) }
            return
        }
        guard !buffer.isBinary else { return }
        switch WireProtocol.decodeControl(text) {
        case .link(let link):
            state.withLock { $0.link = link }
            onProgress(TestProgress(measuring: true, link: link))
        case .testResult(let verdict):
            state.withLock { $0.verdict = verdict }
        default:
            break
        }
    }
}

/// A value that comes once, and waits for it with a timeout: `fire` may come first, more than
/// once, or from any thread; only the first counts, and every waiter is resumed exactly once.
private final class Latch<Value: Sendable>: Sendable {
    private struct Inner {
        var value: Value?
        var waiters: [CheckedContinuation<Value?, Never>] = []
    }

    private let inner = Mutex(Inner())

    func fire(_ value: Value) {
        let waiters = inner.withLock { s -> [CheckedContinuation<Value?, Never>] in
            guard s.value == nil else { return [] }
            s.value = value
            defer { s.waiters = [] }
            return s.waiters
        }
        for w in waiters { w.resume(returning: value) }
    }

    /// The value once fired, or nil after `timeoutMs`.
    func wait(timeoutMs: Int) async -> Value? {
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(timeoutMs))
            self?.timedOut()
        }
        defer { timeout.cancel() }
        return await withCheckedContinuation { (c: CheckedContinuation<Value?, Never>) in
            let now = inner.withLock { s -> Value?? in
                if let v = s.value { return .some(v) }
                s.waiters.append(c)
                return .none
            }
            if let now { c.resume(returning: now) }
        }
    }

    /// The wait is over without a value: every waiter is resumed with nil, and the latch stays
    /// unfired, so a later `fire` still counts for a later wait.
    private func timedOut() {
        let waiters = inner.withLock { s -> [CheckedContinuation<Value?, Never>] in
            defer { s.waiters = [] }
            return s.waiters
        }
        for w in waiters { w.resume(returning: nil) }
    }
}

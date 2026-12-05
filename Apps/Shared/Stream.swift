import Foundation
import SovEmuKit
import Synchronization
import WebRTC

/// What the stream saw that is worth knowing on a device, as `inputTrace`: on the console of a
/// debug build only.
func streamTrace(_ line: @autoclosure () -> String) {
    #if DEBUG
    print(String(format: "[stream %.3f] ", ProcessInfo.processInfo.systemUptime) + line())
    #endif
}

/// A connection to one game session (`docs/GAMEPLAY.md`, revision 2): receive-only video and
/// audio, the unordered, no-retransmit `input` DataChannel, which `InputLoop` sends the
/// controller state on, and the ordered, reliable `control` one (the pause, this client's facts
/// and stats; the worker's check of the link and its pipeline). Signalling is one request with
/// the complete offer (non-trickle), exactly as the web and Android clients do.
///
/// Made off the main thread as soon as the start answers, its offer and candidates ready while
/// the game loads, then used on the main thread. `@unchecked Sendable` for that handover: after `init`, its own state is touched on
/// the main thread only (the callbacks, `link`, `pipeline`, `paused`, `connected`, the states,
/// `closed`), but for what WebRTC's threads reach, which is under a lock (`FrameTap`,
/// `FrameLatency`) or a Mutex (`gathered`, `inputRtts`, `unknown`).
final class Stream: NSObject, @unchecked Sendable {
    /// One factory for every peer connection: a game's, and the connection test's.
    static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        // The audio engine module records only once a local audio track starts, and SovEmu sends
        // none. The platform default's voice-processing unit opens the microphone just to play,
        // which needs a microphone permission (a TV kills the app without one) for audio that
        // only ever comes in.
        return RTCPeerConnectionFactory(
            audioDeviceModuleType: .audioEngine, bypassVoiceProcessing: true,
            encoderFactory: RTCDefaultVideoEncoderFactory(), decoderFactory: videoDecoderFactory(),
            audioProcessingModule: nil)
    }()

    /// Most audio packets the jitter buffer may hold, as SovEmu.Android's. The server sends each
    /// emulated frame's sound as one packet (about 17 ms at 60 fps), so 6 is about 100 ms, which
    /// holds the buffer's own target to about 75 ms (three quarters of it). An older server's
    /// 10 ms packets make it 60 ms.
    private static let audioBufferMaxPackets: Int32 = 6

    private let api: SovEmuAPI
    private let videoView: RTCVideoRenderer
    /// What this device decodes and shows, sent with the offer: the server picks the codec by it.
    private let capabilities: ClientCapabilities
    /// Read on the main thread (`UIDevice`), and handed in.
    private let clientName: String
    private var pc: RTCPeerConnection!
    /// The input channel, for `InputLoop`.
    private(set) var input: RTCDataChannel!
    /// The control channel: what must arrive, both ways.
    private var control: RTCDataChannel!
    /// ICE gathering finished, or the wait for it gave up.
    private let gathered = OneShot()
    /// The offer being made, from `init`: set once there, before the stream is handed over.
    private var offerReady: Task<String, Error>!
    private var sampler = StatsSampler()
    /// The receivers asked for their stats once there is video, and the audio's last reading.
    private var videoReceiver: RTCRtpReceiver?
    private var audioReceiver: RTCRtpReceiver?
    private var receiverStats = ReceiverStats()
    /// A reading has had video: the receivers' reports have all there is to read. Main thread.
    private var videoSeen = false
    /// Where a report's entries are copied and read, off WebRTC's thread.
    private static let statsQueue = DispatchQueue(label: "sovemu.stats", qos: .utility)
    /// Tells this connection's worker the facts once, and again when they change.
    private var facts = FactsSender()
    /// The answer is in: stats may be sampled. Main thread.
    private var connected = false
    private var closed = false
    /// The peer connection's state and the channels', which together say whether the game is
    /// connected (`PeerState.game`). Main thread.
    private var peerState = PeerState.new
    private var inputOpen = false
    private var controlOpen = false
    /// Both channels have been open: one closing now fails the connection.
    private var channelsWereOpen = false
    private var reported: PeerState?

    /// The game's connection changed (`PeerState.game`). Called on the main thread.
    var onState: ((PeerState) -> Void)?
    /// The in-game menu is open: the worker holds the game still. Sent on the control channel
    /// when it changes, and as the channel opens if it already is. Main thread.
    var paused = false {
        didSet { if paused != oldValue, controlOpen { sendControl(WireProtocol.encodePause(paused)) } }
    }
    /// How the worker makes this stream (`pipeline`), the latest the worker sent; nil until it
    /// sends one. Set on the main thread, for a stats overlay.
    private(set) var pipeline: WireProtocol.Pipeline?
    var onPipeline: ((WireProtocol.Pipeline) -> Void)?
    /// The worker's check of the connection before the stream starts (`link`, #243), the latest
    /// it sent; nil until it has. Set on the main thread.
    private(set) var link: WireProtocol.Link?
    /// The check moved on: the loading screen's network chip follows it. Called on the main thread.
    var onLink: ((WireProtocol.Link) -> Void)?
    /// The worker changed the stream's quality: the notice to show (`notice`). Called on the main
    /// thread.
    var onQuality: ((WireProtocol.Notice) -> Void)?
    /// The worker's loading bar moved on (`loading`). Called on the main thread.
    var onLoading: ((WireProtocol.Loading) -> Void)?
    /// The game's first picture reached the screen. Called once, on the main thread.
    var onFirstFrame: (() -> Void)?
    /// Each second's stats, as sent to the worker, and the reading they came from. Called on the
    /// main thread.
    var onStats: ((WireProtocol.Stats, StatsReading) -> Void)?

    /// Button to frame, measured from the worker's acks and the frames shown after them.
    let frameLatency = FrameLatency()
    /// Watches the frames reaching the screen, beside the video view.
    private let tap = FrameTap()
    /// The video track in the view (main thread only). Kept: an `RTCVideoTrack` removes its
    /// renderers when it is freed, and the stream's wrapper of it is not kept by anything else.
    private var videoTrack: RTCVideoTrack?
    /// The last input round trips (send, the worker applies it on a frame, its ack), over the
    /// other clients' window.
    let inputRtts = RecentRtts()
    /// Messages from a newer worker this app does not know.
    let unknown = UnknownMessages()

    /// Frames shown so far (read once a second, to notice a picture that stops).
    var frames: Int64 { tap.frames }

    /// Builds the peer connection, its transceivers and both channels: any thread. `iceServers`
    /// are the session's (`StartStatus.session`), for every connection to it.
    init(api: SovEmuAPI, iceServers: [IceServer], videoView: RTCVideoRenderer, capabilities: ClientCapabilities,
         clientName: String) {
        self.api = api
        self.videoView = videoView
        self.capabilities = capabilities
        self.clientName = clientName
        super.init()
        tap.latency = frameLatency
        tap.onFirst = { [weak self] in DispatchQueue.main.async { self?.onFirstFrame?() } }
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        // One transport for video, audio and the channels, RTCP on it too: fewer candidate pairs
        // to check, and the worker offers nothing else.
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        // Sound a little late beats sound that drifts further behind the picture: the buffer is
        // capped, and catches up quickly after a burst.
        config.audioJitterBufferMaxPackets = Self.audioBufferMaxPackets
        config.audioJitterBufferFastAccelerate = true
        config.iceServers = iceServers.map { RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential) }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: self)
        let recvOnly = RTCRtpTransceiverInit()
        recvOnly.direction = .recvOnly
        videoReceiver = pc.addTransceiver(of: .video, init: recvOnly)?.receiver
        audioReceiver = pc.addTransceiver(of: .audio, init: recvOnly)?.receiver
        // Both in-band, before the offer: `input` unordered without retransmits, `control`
        // ordered and reliable (the defaults).
        let unreliable = RTCDataChannelConfiguration()
        unreliable.isOrdered = false
        unreliable.maxRetransmits = 0
        input = pc.dataChannel(forLabel: WireProtocol.inputChannel, configuration: unreliable)
        input.delegate = self
        control = pc.dataChannel(forLabel: WireProtocol.controlChannel, configuration: RTCDataChannelConfiguration())
        control.delegate = self
        // The offer and its candidates at once, while the game loads: by the time it is ready
        // there is only the offer to send.
        offerReady = Task { try await self.prepareOffer() }
    }

    /// The offer, set locally, with every candidate gathered (non-trickle) or what there is
    /// after 1.5 s: its SDP.
    private func prepareOffer() async throws -> String {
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
        // Non-trickle: wait for every candidate (or 1.5 s) before sending the offer. Gathering
        // may have finished already, before the wait began.
        if pc.iceGatheringState == .complete { gathered.fire() }
        let timeout = Task { [gathered] in
            // Cancelled once gathering finishes: the wait is over either way.
            try? await Task.sleep(for: .milliseconds(1500))
            gathered.fire()
        }
        await gathered.wait()
        timeout.cancel()
        return pc.localDescription?.sdp ?? offer.sdp
    }

    /// Offers to the session `sessionId` (the offer made as the stream was built) and connects.
    /// Cancelled (the player left, or the connection is being replaced), it throws
    /// `CancellationError` and starts nothing; the caller closes the stream.
    func connect(sessionId: String) async throws {
        let local = try await offerReady.value
        try Task.checkCancellation()
        let answer = try await api.offer(sessionId: sessionId, sdp: local, client: clientName, capabilities: capabilities)
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer)) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
        }
        try await MainActor.run {
            // Closed meanwhile (`close` runs on the main thread): nothing may start after it.
            guard !self.closed else { throw CancellationError() }
            self.connected = true
        }
    }

    /// Sends this client's view of the stream to the worker: on the session clock's tick, once a
    /// second, from the moment the control channel opens. Before any video, while the worker
    /// checks the connection, the round trip and the path it judges the link by (#243); then,
    /// while it plays, how this device keeps up, for the worker lowers the video bitrate for one
    /// that does not, which its estimate of the connection cannot see. A second's stats are
    /// skipped while the channel still holds some unsent (the next will do); the decoder goes once
    /// known, in `facts`. On the main thread.
    ///
    /// Once there is video only the video receiver is asked (its report holds the inbound video,
    /// the transport, the selected pair and its candidates), and the audio receiver every
    /// `ReceiverStats.audioEvery`th second. Before it, the whole connection: a receiver has no
    /// inbound-rtp, so no transport or pair, until its first packet, and the worker judges the
    /// link by the round trip and the path meanwhile.
    func sampleStats() {
        guard connected, !closed, controlOpen else { return }
        guard videoSeen, let videoReceiver, let audioReceiver else {
            read(nil, parse: { StatsReading(report: $0, timestampUs: $1) }) { [weak self] reading in
                if reading.hasVideo { self?.videoSeen = true }
                self?.sampled(reading)
            }
            return
        }
        let withAudio = receiverStats.readsAudio()
        read(videoReceiver, parse: { StatsReading(report: $0, timestampUs: $1) }) { [weak self] video in
            guard let self else { return }
            guard withAudio else { return self.sampled(self.receiverStats.reading(video: video, audio: nil)) }
            self.read(audioReceiver, parse: { entries, _ in AudioStats(report: entries) }) { [weak self] audio in
                guard let self else { return }
                self.sampled(self.receiverStats.reading(video: video, audio: audio))
            }
        }
    }

    /// Asks for `receiver`'s report (nil: the whole connection's) and reads it with `parse` on
    /// `statsQueue`, copying only the entries read; `then` has the result on the main thread.
    private func read<T>(_ receiver: RTCRtpReceiver?, parse: @escaping ([String: StatsEntry], Double) -> T,
                         then: @escaping (T) -> Void) {
        let handler: (RTCStatisticsReport) -> Void = { report in
            // WebRTC's thread: only hand the report over.
            Self.statsQueue.async {
                var entries: [String: StatsEntry] = [:]
                for (id, entry) in report.statistics where StatsEntry.read.contains(entry.type) {
                    entries[id] = StatsEntry(type: entry.type, values: entry.values)
                }
                let result = parse(entries, report.timestamp_us)
                DispatchQueue.main.async { then(result) }
            }
        }
        if let receiver {
            pc.statistics(for: receiver, completionHandler: handler)
        } else {
            pc.statistics(completionHandler: handler)
        }
    }

    /// A second's reading, on the main thread: the stats for the worker and the overlay.
    private func sampled(_ reading: StatsReading) {
        guard !closed, controlOpen else { return }
        let stats = sampler.sample(reading, inputRtts: inputRtts.values(), inputToFrameMs: frameLatency.medianMs())
        if let facts = facts.next(WireProtocol.facts(stats)) { sendControl(facts) }
        if control.bufferedAmount == 0 { sendControl(WireProtocol.encodeStats(stats)) }
        onStats?(stats, reading)
    }

    /// One control message, as a text message. Main thread.
    private func sendControl(_ text: String) {
        control.sendData(RTCDataBuffer(data: Data(text.utf8), isBinary: false))
    }

    /// Tells `onState` the game's connection, when it changed. Main thread.
    private func reportState() {
        let open = inputOpen && controlOpen
        let state = PeerState.game(peerState, channelsOpen: open, channelsWereOpen: channelsWereOpen)
        if open { channelsWereOpen = true }
        guard state != reported else { return }
        reported = state
        onState?(state)
    }

    /// The app's 32-bit millisecond clock, the one `client_time_ms` carries.
    static func now32() -> UInt32 { UInt32(truncatingIfNeeded: Int64(ProcessInfo.processInfo.systemUptime * 1000)) }

    /// An ack for an input: its round trip, and the start of a button-to-frame measurement.
    private func acked(_ ack: WireProtocol.Ack) {
        let now = Int64(Self.now32())
        let rtt = (now - Int64(ack.clientTimeMs)) & 0xffff_ffff
        if rtt < FrameLatency.maxPlausibleMs { inputRtts.add(rtt) }
        frameLatency.ackArrived(clientTimeMs: Int64(ack.clientTimeMs), nowMs: now)
    }

    /// On the main thread; once is enough, more is harmless.
    func close() {
        guard !closed else { return }
        closed = true
        offerReady?.cancel()
        gathered.fire()
        input?.close()
        control?.close()
        pc?.close()
    }
}

extension Stream: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        if newState == .complete { gathered.fire() }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        DispatchQueue.main.async {
            self.peerState = PeerState(newState)
            self.reportState()
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didStartReceivingOn transceiver: RTCRtpTransceiver) {
        if let track = transceiver.receiver.track as? RTCVideoTrack { attach(track) }
    }

    /// The stream's video track, typed as one: LiveKit's build hands the receiver's track back as
    /// a plain `RTCMediaStreamTrack`, which `didStartReceivingOn` cannot cast.
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        if let track = stream.videoTracks.first { attach(track) }
    }

    /// Shows `track` in the video view and counts its frames, once whichever callback finds it.
    private func attach(_ track: RTCVideoTrack) {
        DispatchQueue.main.async {
            guard self.videoTrack == nil else { return }
            self.videoTrack = track
            track.add(self.videoView)
            track.add(self.tap)
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

extension Stream: RTCDataChannelDelegate {
    /// A channel opened or closed: the game is connected once both are open. As the control
    /// channel opens it is told the pause, if the menu is already open (a reconnect's).
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        let open = dataChannel.readyState == .open
        let isControl = dataChannel.label == WireProtocol.controlChannel
        DispatchQueue.main.async {
            guard !self.closed else { return }
            if isControl {
                if open, !self.controlOpen, self.paused { self.sendControl(WireProtocol.encodePause(true)) }
                self.controlOpen = open
            } else {
                self.inputOpen = open
            }
            self.reportState()
        }
    }

    /// The worker sends acks (`0x90`) on the input channel, and its check of the connection
    /// (`link`) and its pipeline (`pipeline`) on the control channel. A kind this app does not
    /// know (a newer worker's) is counted, and said once; one that does not decode is ignored.
    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        if dataChannel.label == WireProtocol.controlChannel {
            guard !buffer.isBinary else { return }
            switch WireProtocol.decodeControl(String(decoding: buffer.data, as: UTF8.self)) {
            case .link(let link):
                DispatchQueue.main.async { self.setLink(link) }
            case .loading(let loading):
                DispatchQueue.main.async { if !self.closed { self.onLoading?(loading) } }
            case .notice(let notice):
                DispatchQueue.main.async { if !self.closed { self.onQuality?(notice) } }
            case .pipeline(let pipeline):
                DispatchQueue.main.async { self.received(pipeline) }
            case .testResult:
                // The connection test's alone: never sent in a game.
                break
            case .unknown(let type):
                if unknown.add(type) { streamTrace("ignoring a control message this app does not know: \(type)") }
            case .malformed:
                break
            }
            return
        }
        guard buffer.isBinary else { return }
        switch WireProtocol.decodeInputMessage(buffer.data) {
        case .ack(let ack):
            acked(ack)
        case .unknown(let type):
            let kind = String(format: "0x%02x", type)
            if unknown.add(kind) { streamTrace("ignoring an input message this app does not know: type \(kind)") }
        case .malformed:
            break
        }
    }
}

extension Stream {
    /// A pipeline message, on the main thread.
    fileprivate func received(_ pipeline: WireProtocol.Pipeline) {
        guard pipeline != self.pipeline else { return }
        self.pipeline = pipeline
        onPipeline?(pipeline)
    }
}

extension Stream {
    /// On the main thread. The channel is ordered: each report is the latest.
    fileprivate func setLink(_ link: WireProtocol.Link) {
        self.link = link
        onLink?(link)
    }
}

extension PeerState {
    init(_ state: RTCPeerConnectionState) {
        switch state {
        case .new: self = .new
        case .connecting: self = .connecting
        case .connected: self = .connected
        case .disconnected: self = .disconnected
        case .failed: self = .failed
        case .closed: self = .closed
        @unknown default: self = .new
        }
    }
}

/// Something that happens once, and a wait for it: `fire` may come first, more than once, or from
/// any thread, and the waiter is resumed exactly once. (A continuation resumed twice, as the ICE
/// wait's could be when gathering finished as its timeout did, crashes the app.)
private final class OneShot: Sendable {
    private struct State {
        var fired = false
        var waiter: CheckedContinuation<Void, Never>?
    }

    private let state = Mutex(State())

    func fire() {
        let waiter = state.withLock { s -> CheckedContinuation<Void, Never>? in
            guard !s.fired else { return nil }
            s.fired = true
            defer { s.waiter = nil }
            return s.waiter
        }
        waiter?.resume()
    }

    /// Returns once `fire` has been called, at once if it was already.
    func wait() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let now = state.withLock { s in
                if s.fired { return true }
                s.waiter = c
                return false
            }
            if now { c.resume() }
        }
    }
}

/// A second renderer on the video track: it draws nothing, and counts the frames reaching the
/// screen, says when the first one does, and ends a button-to-frame measurement with each.
/// Frames arrive on WebRTC's render thread.
private final class FrameTap: NSObject, RTCVideoRenderer, @unchecked Sendable {
    private let lock = NSLock()
    private var count: Int64 = 0
    var latency: FrameLatency?
    var onFirst: (() -> Void)?

    var frames: Int64 { lock.withLock { count } }

    func setSize(_ size: CGSize) {}

    func renderFrame(_ frame: RTCVideoFrame?) {
        guard let frame else { return }
        let first = lock.withLock {
            count += 1
            return count == 1
        }
        latency?.frameDelivered(timestampNs: frame.timeStampNs, nowMs: Int64(Stream.now32()))
        if first { onFirst?() }
    }
}

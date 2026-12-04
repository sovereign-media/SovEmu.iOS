import Foundation
import Testing
@testable import SovEmuKit

/// The same cases as SovEmu.Web's link.test.ts, and the Network cases of its stats.test.ts.
struct LinkTests {
    private let host = IceCandidateStats(candidateType: "host", protocol: "udp")
    private func relay(_ relayProtocol: String?) -> IceCandidateStats {
        IceCandidateStats(candidateType: "relay", protocol: "udp", relayProtocol: relayProtocol)
    }

    private func done(stoppedBy: String = "ceiling", estimateKbps: Int = 18200, startKbps: Int = 12000,
                      state: String = "done", path: String = "relay-udp", clientEnd: String = "relay",
                      serverEnd: String = "relay") -> WireProtocol.Link {
        WireProtocol.Link(state: state, elapsedMs: 640, budgetMs: 2000, path: path, clientEnd: clientEnd,
                          serverEnd: serverEnd, estimateKbps: estimateKbps, startKbps: startKbps, rttMs: 24.5,
                          stoppedBy: stoppedBy)
    }

    private func labelled(_ rows: [(label: String, value: String)]) -> [String] { rows.map { "\($0.label): \($0.value)" } }

    @Test func theNetworkRowsNameThePairAsTheWorkerSeesItTheTransportAndTheNetwork() {
        // A phone on mobile data reaching the server's router read `STUN → host` from WebRTC's
        // candidate types (SovEmu.Android#194).
        #expect(LinkLabels.pathLabel(done(path: "direct", clientEnd: "nat", serverEnd: "public")) == "STUN → public address")
        #expect(LinkLabels.pathLabel(done(path: "lan", clientEnd: "host", serverEnd: "host")) == "host → host")
        #expect(LinkLabels.pathLabel(done()) == "relay")
        #expect(LinkLabels.pathLabel(done(clientEnd: "", serverEnd: "")) == nil, "an older worker names no ends")
        #expect(LinkLabels.pathLabel(nil) == nil)
        #expect(LinkLabels.transportLabel("relay-tcp") == "TCP to the relay")
        #expect(LinkLabels.transportLabel("relay-udp") == "UDP to the relay")
        #expect(LinkLabels.transportLabel("direct") == "UDP")
        #expect(LinkLabels.transportLabel("") == nil)
        // The loading screen says only where the player is; the details are in the overlay.
        #expect(LinkLabels.networkLabel("lan") == "Home network")
        #expect(LinkLabels.networkLabel("relay-tcp") == "Remote")
        #expect(LinkLabels.networkLabel("") == nil)
        #expect(LinkLabels.rateLabel(18200) == "18.2 Mbit/s")
        #expect(LinkLabels.rateLabel(850) == "850 kbit/s")
    }

    @Test func itSaysWhatWasMeasuredAtTheStartAndWhenNothingWas() {
        #expect(LinkLabels.measuredLabel(done()) == "18.2 Mbit/s in 0.6 s (reached the ceiling)")
        #expect(LinkLabels.measuredLabel(done(stoppedBy: "off", estimateKbps: 0)) == "not measured (turned off)")
        #expect(LinkLabels.measuredLabel(nil) == "not measured")
        #expect(LinkLabels.measuredLabel(done(state: "probing")) == "not measured")
    }

    @Test func theNetworkRowsAreTheWorkersAndWaitForIt() {
        #expect(labelled(WireProtocol.networkRows(link: nil, estimateKbps: 0)) == ["Measured at start: not measured"])
        let off = done(stoppedBy: "off", estimateKbps: 0, startKbps: 0, path: "relay-tcp")
        #expect(labelled(WireProtocol.networkRows(link: off, estimateKbps: 0)) == [
            "Network: Remote", "TURN server: Yes", "Transport: TCP to the relay", "Path: relay",
            "Measured at start: not measured (turned off)",
        ])
        let full = WireProtocol.networkRows(link: done(), estimateKbps: 15400)
        #expect(labelled(full).first == "Network: Remote")
        #expect(Array(labelled(full).suffix(2)) == ["Started at: 12.0 Mbit/s", "Estimate now: 15.4 Mbit/s"])
    }

    @Test func beforeTheFirstFrameTheWorkerIsSentTheRoundTripItChecksTheLinkWith() {
        // #243: the worker sends no video while it checks the connection, and needs to know
        // whether the round trip rises. How the player is connected it sees for itself (SovEmu#393).
        var sampler = StatsSampler()
        let reading = StatsReading(at: 1, networkRttMs: 24, hasVideo: false, local: relay("tcp"), remote: host)
        let stats = sampler.sample(reading, inputRtts: [10])
        #expect(stats == WireProtocol.Stats(netRttMs: 24))
        #expect(WireProtocol.encodeStats(stats) == #"{"type":"stats","net_rtt_ms":24}"#)
        let rows = WireProtocol.overlayRows(stats, reading: reading, pipeline: nil, link: nil)
        #expect(rows.map(\.label) == ["Measured at start"], "the Network rows wait for the worker's link")
    }

    @Test func thereIsNothingToSayBeforeICEHasChosenAPair() {
        var sampler = StatsSampler()
        let reading = StatsReading(at: 1, hasVideo: false)
        let stats = sampler.sample(reading)
        #expect(labelled(WireProtocol.overlayRows(stats, reading: reading, pipeline: nil, link: nil))
            == ["Measured at start: not measured"])
    }

    @Test func onceThereIsVideoTheNetworkRowsFollowTheStreams() {
        var sampler = StatsSampler()
        let reading = StatsReading(at: 1, framesPerSecond: 60, local: host, remote: host)
        let stats = sampler.sample(reading)
        let pipeline = WireProtocol.Pipeline(video: .init(codec: "h264", estimateKbps: 15400))
        let rows = WireProtocol.overlayRows(stats, reading: reading, pipeline: pipeline, link: done())
        #expect(rows.first?.label == "Estimated button→pixel")
        #expect(rows.contains { $0.label == "Stream" })
        #expect(rows.contains { $0.label == "Path" && $0.value == "relay" })
        #expect(rows.last.map { "\($0.label): \($0.value)" } == "Estimate now: 15.4 Mbit/s")
    }
}

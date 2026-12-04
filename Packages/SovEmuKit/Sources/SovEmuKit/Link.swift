import Foundation

// Where this client's link goes and how it was measured (#243), as SovEmu.Web's link.ts and
// SovEmu.Android's: the stats overlay's Network rows and the loading screen's "Home network" /
// "Remote", all from the worker's `link` (SovEmu#393). The three clients word these the same.

/// One end of the selected ICE candidate pair, as WebRTC's statistics report it: its
/// `candidateType` (`host`, `srflx`, `prflx`, `relay`), `protocol` (`udp`, `tcp`) and, for a
/// relay candidate, `relayProtocol` (how this client reaches the relay: `udp`, `tcp`, `tls`).
public struct IceCandidateStats: Equatable, Sendable {
    public var candidateType: String
    public var `protocol`: String?
    public var relayProtocol: String?

    public init(candidateType: String, protocol: String? = nil, relayProtocol: String? = nil) {
        (self.candidateType, self.protocol, self.relayProtocol) = (candidateType, `protocol`, relayProtocol)
    }
}

public enum LinkLabels {
    private static let clientEnds = ["host": "host", "nat": "STUN", "relay": "relay"]
    private static let serverEnds = ["host": "host", "public": "public address", "relay": "relay"]

    /// `STUN → public address`, `host → host`, `relay`: the selected pair's ends, as the worker
    /// sees them (`link`'s `client_end` and `server_end`). Not WebRTC's candidate types: its view
    /// of the server's end named a public address `host` (SovEmu.Android#194).
    public static func pathLabel(_ link: WireProtocol.Link?) -> String? {
        guard let link, let client = clientEnds[link.clientEnd], let server = serverEnds[link.serverEnd] else { return nil }
        return client == "relay" && server == "relay" ? "relay" : "\(client) → \(server)"
    }

    /// `UDP`, or `UDP to the relay` / `TCP to the relay`, from the worker's `link.path`.
    public static func transportLabel(_ path: String) -> String? {
        switch path {
        case "": nil
        case "relay-udp": "UDP to the relay"
        case "relay-tcp": "TCP to the relay"
        default: "UDP"
        }
    }

    /// The loading screen's word for where the player is: `Home network` on `lan`, else
    /// `Remote`; nil while the path is not known.
    public static func networkLabel(_ path: String) -> String? {
        guard !path.isEmpty else { return nil }
        return path == "lan" ? "Home network" : "Remote"
    }

    /// `18.2 Mbit/s`, or `850 kbit/s` under a megabit.
    public static func rateLabel(_ kbps: Int) -> String {
        kbps >= 1000 ? String(format: "%.1f Mbit/s", locale: posix, Double(kbps) / 1000) : "\(kbps) kbit/s"
    }

    private static let posix = Locale(identifier: "en_US_POSIX")

    private static let stopped = [
        "ceiling": "reached the ceiling",
        "steady": "settled",
        "trouble": "the link filled",
        "budget": "out of time",
        "unavailable": "could not measure",
        "off": "turned off",
    ]

    /// `18.2 Mbit/s in 0.6 s (reached the ceiling)`, `not measured`.
    public static func measuredLabel(_ link: WireProtocol.Link?) -> String {
        guard let link, link.state == WireProtocol.Link.done, link.stoppedBy != "off", link.stoppedBy != "unavailable",
              link.estimateKbps != 0
        else { return link?.stoppedBy == "off" ? "not measured (turned off)" : "not measured" }
        let why = stopped[link.stoppedBy] ?? link.stoppedBy
        let seconds = String(format: "%.1f", locale: posix, Double(link.elapsedMs) / 1000)
        return "\(rateLabel(link.estimateKbps)) in \(seconds) s (\(why))"
    }
}

extension WireProtocol {
    /// The stats overlay's Network rows: where the link goes and through what, as the worker sees
    /// it (`link`), then what it measured before the stream started and estimates now
    /// (`estimateKbps`).
    public static func networkRows(link: Link?, estimateKbps: Int) -> [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = []
        let path = link?.path ?? ""
        if let network = LinkLabels.networkLabel(path) { rows.append(("Network", network)) }
        if !path.isEmpty { rows.append(("TURN server", path.hasPrefix("relay") ? "Yes" : "No")) }
        if let transport = LinkLabels.transportLabel(path) { rows.append(("Transport", transport)) }
        if let pair = LinkLabels.pathLabel(link) { rows.append(("Path", pair)) }
        rows.append(("Measured at start", LinkLabels.measuredLabel(link)))
        if let link, link.state == Link.done, link.startKbps != 0 {
            rows.append(("Started at", LinkLabels.rateLabel(link.startKbps)))
        }
        if estimateKbps != 0 { rows.append(("Estimate now", LinkLabels.rateLabel(estimateKbps))) }
        return rows
    }
}

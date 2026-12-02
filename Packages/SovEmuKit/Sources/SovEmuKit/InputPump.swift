import Foundation
import Synchronization

// What the input channel carries, and when, as SovEmu.Android's InputPump.kt and InputSequence.kt
// (same names, timings and test cases): plain logic, driven by the app's input loop.

/// The input pump's timings (`InputPump`).
public enum InputPumpDefaults {
    /// Held input is sent again this often, so the worker knows it is still held.
    public static let heartbeatMs: Int64 = 100
    /// A change is sent again this long after, and again after twice this (about a frame each):
    /// the channel neither orders nor retransmits, and a lost change would otherwise wait for
    /// the next heartbeat. The worker drops the copies, which carry the same number.
    public static let resendMs: Int64 = 16
    /// Copies of each change after the first.
    public static let resends = 2
}

/// The numbers of a game's controller states, carried across reconnects. A new connection may
/// start again from any number, but carrying on costs nothing and keeps one count for the game.
public final class InputSequence: Sendable {
    private let number = Mutex(UInt32(0))

    public init() {}

    /// The next state's number (wrapping as the worker's comparison expects).
    public func nextInput() -> UInt32 {
        number.withLock {
            $0 &+= 1
            return $0
        }
    }
}

/// One reading of every controller (SovEmu.Android's `InputMixer.Snapshot`): each port's
/// RetroPad buttons and sticks, from port 0 to the highest in use, and the hotkeys held.
public struct InputReading: Equatable, Sendable {
    public var ports: [UInt16]
    /// As long as `ports`, or shorter: a missing stick is centred.
    public var analog: [WireProtocol.Analog]
    public var fastForward: Bool
    public var rewind: Bool

    public init(ports: [UInt16] = [0], analog: [WireProtocol.Analog] = [.centred], fastForward: Bool = false,
                rewind: Bool = false) {
        (self.ports, self.analog, self.fastForward, self.rewind) = (ports, analog, fastForward, rewind)
    }

    /// Nothing held: what the game is sent while the app is not in the foreground.
    public static func released(ports: Int) -> InputReading {
        InputReading(ports: Array(repeating: 0, count: max(1, ports)), analog: [])
    }
}

/// Decides when the input channel carries the controller state (`0x10`, `docs/GAMEPLAY.md`
/// section 4) from each reading of the controllers, and when to look again.
///
/// Every packet is the whole state: every port's buttons, the hotkeys and, while a stick or
/// trigger is off centre, every port's sticks (without them the worker centres them). It goes on
/// any change and every `heartbeatMs`, each with a new number; a change is sent again `resends`
/// times, a frame apart, with the same number (a stick coming back to centre included), so one
/// lost packet costs a frame rather than a heartbeat. A change is stamped with the time of the
/// input event that made it, when under a heartbeat old, so the round trip measured from its ack
/// includes the hop from the event to the pump. Ports in use only grow during a session, so a
/// player who disconnects is sent released rather than left holding what they last pressed.
///
/// Not thread-safe: one thread (the app's input queue) ticks it.
public final class InputPump {
    private let sequence: InputSequence
    private let send: (Data) -> Void
    private var count = 1
    /// What was last sent, its seq and time aside; nil before the first.
    private var sent: WireProtocol.ControllerState?
    private var lastSend = Int64.min / 2

    /// The last change's packet and when to send it again.
    private var resend: Data?
    private var resendsLeft = 0
    private var resendAt: Int64 = 0

    public init(sequence: InputSequence, send: @escaping (Data) -> Void) {
        (self.sequence, self.send) = (sequence, send)
    }

    /// Sends what `reading` calls for at `nowMs` (a monotonic clock), and returns how long until
    /// the pump should look again, unless an input changes first. `paused`: the in-game menu is
    /// open, so the game is sent nothing held (the pause itself goes on the control channel).
    /// `stampMs` is now on the clock acks are measured on (the 32-bit `client_time_ms`), and
    /// `eventMs` the time on that clock of the input event that last changed something, when
    /// known.
    @discardableResult
    public func tick(_ reading: InputReading, paused: Bool, nowMs: Int64, stampMs: Int64, eventMs: Int64? = nil) -> Int64 {
        count = max(count, paused ? 1 : min(WireProtocol.maxPorts, reading.ports.count))
        let buttons = (0..<count).map { i in paused || i >= reading.ports.count ? 0 : reading.ports[i] }
        let sticks = (0..<count).map { i in paused || i >= reading.analog.count ? WireProtocol.Analog.centred : reading.analog[i] }
        let state = WireProtocol.ControllerState(
            seq: 0, clientTimeMs: 0, fastForward: !paused && reading.fastForward, rewind: !paused && reading.rewind,
            buttons: buttons, analog: sticks.allSatisfy { $0 == .centred } ? nil : sticks)
        let changed = state != sent
        if changed || nowMs - lastSend >= InputPumpDefaults.heartbeatMs {
            // A change carries its event's time; a heartbeat, now. An event older than a
            // heartbeat is not this change's.
            let stamp = eventMs.flatMap { changed && $0 <= stampMs && stampMs - $0 < InputPumpDefaults.heartbeatMs ? $0 : nil }
                ?? stampMs
            var packet = state
            packet.seq = sequence.nextInput()
            packet.clientTimeMs = UInt32(truncatingIfNeeded: stamp)
            let data = packet.encode()
            send(data)
            sent = state
            lastSend = nowMs
            if changed {
                resend = data
                resendsLeft = InputPumpDefaults.resends
                resendAt = nowMs + InputPumpDefaults.resendMs
            }
        } else if resendsLeft > 0 && nowMs >= resendAt {
            resend.map(send)
            resendsLeft -= 1
            resendAt = nowMs + InputPumpDefaults.resendMs
        }

        var next = lastSend + InputPumpDefaults.heartbeatMs
        if resendsLeft > 0 { next = min(next, resendAt) }
        return max(1, next - nowMs)
    }
}

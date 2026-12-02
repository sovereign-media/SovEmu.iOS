import Foundation
import Testing
@testable import SovEmuKit

/// What the input channel carries, and when, from the controllers' readings: the same cases as
/// SovEmu.Android's InputPumpTest.
struct InputPumpTests {
    private final class Sent: @unchecked Sendable {
        // One test's thread only.
        var packets: [[UInt8]] = []
    }

    private let sent = Sent()
    private let pump: InputPump
    private let a: UInt16 = 1 << 8

    init() {
        let sent = self.sent
        pump = InputPump(sequence: InputSequence()) { sent.packets.append([UInt8]($0)) }
    }

    private func le32(_ b: [UInt8], _ at: Int) -> UInt32 {
        UInt32(b[at]) | UInt32(b[at + 1]) << 8 | UInt32(b[at + 2]) << 16 | UInt32(b[at + 3]) << 24
    }

    private func seq(_ b: [UInt8]) -> UInt32 { le32(b, 1) }
    private func stamp(_ b: [UInt8]) -> UInt32 { le32(b, 5) }
    private func state(_ b: [UInt8]) -> WireProtocol.ControllerState? { WireProtocol.ControllerState.decode(Data(b)) }
    private var inputs: [[UInt8]] { sent.packets.filter { $0[0] == 0x10 } }
    private var sticks: [[UInt8]] { inputs.filter { state($0)?.analog != nil } }

    @discardableResult
    private func tick(_ reading: InputReading, _ now: Int64, eventMs: Int64? = nil, paused: Bool = false) -> Int64 {
        pump.tick(reading, paused: paused, nowMs: now, stampMs: now, eventMs: eventMs)
    }

    @Test func aPressIsSentAtOnceStampedWithItsEventThenTwiceMoreWithItsNumber() {
        tick(InputReading(), 1_000)
        sent.packets.removeAll()
        let pressed = InputReading(ports: [a])
        let wait = tick(pressed, 1_010, eventMs: 1_004)
        #expect(inputs.count == 1)
        #expect(stamp(inputs[0]) == 1_004, "the event's time, not the send's")
        #expect(wait == InputPumpDefaults.resendMs, "looks again for the copy")
        tick(pressed, 1_010 + InputPumpDefaults.resendMs)
        tick(pressed, 1_010 + 2 * InputPumpDefaults.resendMs)
        tick(pressed, 1_010 + 3 * InputPumpDefaults.resendMs)
        #expect(inputs.count == 3)
        #expect(Set(inputs.map(seq)).count == 1, "copies carry the same number")
    }

    @Test func heldInputIsSentAgainEveryHeartbeatStampedNow() {
        let held = InputReading(ports: [a])
        tick(held, 0)
        sent.packets.removeAll()
        // Nothing changed: no copies once they are done, then the heartbeat.
        let wait = tick(held, 2 * InputPumpDefaults.resendMs + 1)
        sent.packets.removeAll()
        tick(held, InputPumpDefaults.heartbeatMs, eventMs: 1)
        #expect(inputs.count == 1)
        #expect(stamp(inputs[0]) == UInt32(InputPumpDefaults.heartbeatMs))
        #expect(wait <= InputPumpDefaults.heartbeatMs)
    }

    @Test func withNothingToDoItSleepsUntilTheHeartbeat() {
        // The first reading is sent, and its copies; then nothing until the heartbeat.
        tick(InputReading(), 0)
        tick(InputReading(), InputPumpDefaults.resendMs)
        tick(InputReading(), 2 * InputPumpDefaults.resendMs)
        #expect(tick(InputReading(), 50) == InputPumpDefaults.heartbeatMs - 50)
    }

    @Test func aStickComingBackToCentreIsSentThreeTimes() {
        tick(InputReading(analog: [WireProtocol.Analog(lx: 20_000)]), 0)
        #expect(state(sticks[0])?.analog == [WireProtocol.Analog(lx: 20_000)], "off centre: the sticks go along")
        sent.packets.removeAll()
        tick(InputReading(), 10)
        tick(InputReading(), 10 + InputPumpDefaults.resendMs)
        tick(InputReading(), 10 + 2 * InputPumpDefaults.resendMs)
        #expect(inputs.count == 3)
        #expect(sticks.isEmpty, "centred: a state without sticks, which the worker centres")
        #expect(Set(inputs.map(seq)).count == 1)
    }

    @Test func everyPacketIsTheWholeStateWithANewNumberForEachHeartbeat() {
        // Buttons, hotkeys and sticks in one packet: nothing else goes on the input channel.
        let held = InputReading(ports: [a], analog: [WireProtocol.Analog(ly: -9000)], fastForward: true)
        tick(held, 0)
        tick(held, InputPumpDefaults.resendMs)
        tick(held, 2 * InputPumpDefaults.resendMs)
        tick(held, InputPumpDefaults.heartbeatMs)
        #expect(sent.packets.allSatisfy { $0[0] == 0x10 })
        #expect(inputs.count == 4)
        #expect(inputs.map(seq) == [1, 1, 1, 2], "copies keep the number; a heartbeat takes the next")
        #expect(state(inputs[3]) == WireProtocol.ControllerState(
            seq: 2, clientTimeMs: UInt32(InputPumpDefaults.heartbeatMs), fastForward: true, buttons: [a],
            analog: [WireProtocol.Analog(ly: -9000)]))
    }

    @Test func aSecondPlayerJoiningIsAChange() {
        tick(InputReading(), 0)
        sent.packets.removeAll()
        tick(InputReading(ports: [0, 0], analog: []), 5)
        #expect(inputs.count == 1)
        #expect(state(inputs[0])?.buttons == [0, 0])
    }

    @Test func pausedTheGameIsSentNothingHeld() {
        // The pause itself goes on the control channel; the input channel lets everything go.
        let held = InputReading(ports: [a], analog: [WireProtocol.Analog(lx: 20_000)], fastForward: true)
        tick(held, 0)
        sent.packets.removeAll()
        tick(held, 5, paused: true)
        #expect(state(inputs[0]) == WireProtocol.ControllerState(seq: 2, clientTimeMs: 5, buttons: [0]))
    }

    @Test func aNewConnectionCarriesOnTheGamesPacketNumbers() {
        // A new connection may start from any number, but one count for the game costs nothing
        // and keeps a reconnect from ever looking older to the worker.
        let sequence = InputSequence()
        let first = (0..<3).map { _ in sequence.nextInput() }
        let afterReconnect = sequence.nextInput()
        #expect(first == [1, 2, 3])
        #expect(afterReconnect > first[2])
    }

    @Test func aPlayerWhoseControllerWentAwayIsSentReleased() {
        // Ports only grow: player 2 is sent as nothing held, not left holding the last press.
        tick(InputReading(ports: [0, a], analog: []), 0)
        sent.packets.removeAll()
        tick(InputReading(ports: [0], analog: []), 5)
        #expect(inputs.count == 1)
        #expect(state(inputs[0])?.buttons == [0, 0])
    }
}

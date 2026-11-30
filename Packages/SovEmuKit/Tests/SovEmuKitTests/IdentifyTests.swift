import Testing
@testable import SovEmuKit

/// A controller pulses as many times as the player it is on: the same cases as SovEmu.Android's
/// IdentifyTest.
struct IdentifyTests {
    @Test func playerFourPulsesFourTimes() {
        #expect(Identify.pulses(3) == 4)
        #expect(Identify.rumble(4) == [0, 180, 140, 180, 140, 180, 140, 180])
        #expect(Identify.rumble(4).filter { $0 == Identify.rumbleMs }.count == 4)
    }

    @Test func playerOnePulsesOnceAndAPadOnNoPlayerOnce() {
        #expect(Identify.pulses(0) == 1)
        #expect(Identify.pulses(nil) == 1)
        #expect(Identify.rumble(1) == [0, 180])
    }

    @Test func aControllerThatCannotRumbleHereIsNamed() {
        #expect(Identify.unsupported("Xbox Wireless Controller")
            == "This streaming device doesn't support rumble features on Xbox Wireless Controller")
    }

    @Test func everyPlayerFromOneToFour() {
        #expect((0...3).map(Identify.pulses) == [1, 2, 3, 4])
        #expect((0...3).map { Identify.rumble(Identify.pulses($0)).filter { $0 == Identify.rumbleMs }.count } == [1, 2, 3, 4])
    }

    /// Core Haptics places each pulse by its start: they must fall where the waveform's on-times
    /// do, or player four's pulses run together.
    @Test func eachPulseStartsWhereTheWaveformTurnsOn() {
        #expect(Identify.pulseStarts(3) == [0, 320, 640])
        let waveform = Identify.rumble(3)
        var t: Int64 = 0
        var ons: [Int64] = []
        for (i, ms) in waveform.enumerated() {
            t += ms
            if i % 2 == 0 { ons.append(t) }
        }
        #expect(ons == Identify.pulseStarts(3))
    }
}

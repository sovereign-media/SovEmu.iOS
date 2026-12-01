import Foundation

// *Identify* on the controllers screen, after SovEmu.Android's Identify.kt (the web client has
// none: a browser can neither rumble a pad on demand everywhere nor light it).

/// How *Identify* shows which controller is which: it rumbles, and blinks its lights where the
/// controller has them, once for each player number, so player four's pad pulses four times and
/// a player can tell theirs without looking at the screen.
public enum Identify {
    /// One rumble pulse, and the pause between two, in milliseconds.
    public static let rumbleMs: Int64 = 180
    public static let rumbleGapMs: Int64 = 140

    /// One blink of the lights, lit then dark, in milliseconds.
    public static let blinkMs: Int64 = 250

    /// What *Identify* says when `controller` can neither rumble nor light up on `client`.
    public static func unsupported(_ controller: String, on client: ClientNoun) -> String {
        "This \(client) doesn't support rumble features on \(controller)"
    }

    /// The pulses for `port` (0-3): its player number. A pad on no player pulses once.
    public static func pulses(_ port: Int?) -> Int {
        min(max(port ?? 0, 0), WireProtocol.maxPorts - 1) + 1
    }

    /// The rumble as a waveform: a wait of 0, then on and off in turn, `pulses` times on, the
    /// last without a pause after it (Android's `VibrationEffect.createWaveform` timings; Core
    /// Haptics plays the same pulses from `pulseStarts`).
    public static func rumble(_ pulses: Int) -> [Int64] {
        (0..<(pulses * 2)).map { i in
            if i == 0 { return 0 }
            return i % 2 == 1 ? rumbleMs : rumbleGapMs
        }
    }

    /// When each of `pulses` rumbles starts, in milliseconds from the first: the waveform's
    /// on-times, for a haptic pattern that places events rather than alternating on and off.
    public static func pulseStarts(_ pulses: Int) -> [Int64] {
        (0..<pulses).map { Int64($0) * (rumbleMs + rumbleGapMs) }
    }
}

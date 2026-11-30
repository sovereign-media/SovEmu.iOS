// *Identify* for one controller, as SovEmu.Android's `Controller.identify`
// (common/stream/Controller.kt); the logic is SovEmuKit's `Identify`. The web client has none.
import CoreHaptics
import GameController
import SovEmuKit

/// Rumbles and blinks a controller, through GameController.
@MainActor
final class ControllerProbe {
    /// The haptic engines playing an *Identify*, kept until they finish (an engine let go stops).
    private var engines: [ObjectIdentifier: CHHapticEngine] = [:]
    private var blinking: [ObjectIdentifier: Task<Void, Never>] = [:]

    // MARK: Identify

    /// *Identify*: rumbles the controller and blinks its light, once for each player number it is
    /// on (`Identify`): player four's pad pulses four times. Rumble is GameController's haptics
    /// (`GCDeviceHaptics`, through Core Haptics); the light is a DualShock 4's or DualSense's light
    /// bar (`GCDeviceLight`), lit white and dark in turn, and the player LEDs (`playerIndex`) show
    /// the player's number while it is lit. Returns whether it could do either.
    func identify(_ key: Controller.DeviceKey, port: Int) -> Bool {
        guard case .pad(let id) = key, let pad = Self.controller(id) else { return false }
        let pulses = Identify.pulses(port)
        let rumbled = rumble(pad, id: id, pulses: pulses)
        let blinked = blink(pad, id: id, pulses: pulses, port: port)
        return rumbled || blinked
    }

    private func rumble(_ pad: GCController, id: ObjectIdentifier, pulses: Int) -> Bool {
        guard let engine = pad.haptics?.createEngine(withLocality: .default) else { return false }
        do {
            let events = Identify.pulseStarts(pulses).map { start in
                CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: 1)],
                    relativeTime: Double(start) / 1000, duration: Double(Identify.rumbleMs) / 1000)
            }
            try engine.start()
            try engine.makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: CHHapticTimeImmediate)
        } catch {
            inputTrace("identify: no rumble (\(error.localizedDescription))")
            return false
        }
        engines[id]?.stop()
        engines[id] = engine
        engine.notifyWhenPlayersFinished { [weak self, weak engine] _ in
            Task { @MainActor in if let engine, self?.engines[id] === engine { self?.engines[id] = nil } }
            return .stopEngine
        }
        return true
    }

    private func blink(_ pad: GCController, id: ObjectIdentifier, pulses: Int, port: Int) -> Bool {
        // GameController says whether a controller has a light bar, not whether it has player
        // LEDs: without the bar, nothing here is known to light up.
        guard let light = pad.light else { return false }
        let colour = light.color
        let index = pad.playerIndex
        blinking[id]?.cancel()
        blinking[id] = Task { @MainActor in
            for _ in 0..<pulses where !Task.isCancelled {
                light.color = GCColor(red: 1, green: 1, blue: 1)
                pad.playerIndex = GCControllerPlayerIndex(rawValue: port) ?? .indexUnset
                try? await Task.sleep(for: .milliseconds(Identify.blinkMs)) // Cancelled: restored below.
                light.color = GCColor(red: 0, green: 0, blue: 0)
                pad.playerIndex = .indexUnset
                try? await Task.sleep(for: .milliseconds(Identify.blinkMs))
            }
            // Back to what the light and the LEDs showed before.
            light.color = colour
            pad.playerIndex = index
        }
        return true
    }

    /// Stops everything this started (the page closing): any light still blinking.
    func stop() {
        blinking.values.forEach { $0.cancel() }
        blinking = [:]
    }

    // MARK: Helpers

    private static func controller(_ id: ObjectIdentifier) -> GCController? {
        GCController.controllers().first { ObjectIdentifier($0) == id }
    }

}

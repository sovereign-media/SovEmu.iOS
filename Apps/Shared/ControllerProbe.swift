// *Identify* and *Check latency* for one controller, as SovEmu.Android's `Controller.identify`,
// `hasAnalog` and `startLatencyCheck` (common/stream/Controller.kt); the logic is SovEmuKit's
// `Identify` and `LatencyCheck`. The web client has neither.
import CoreHaptics
import GameController
import SovEmuKit

/// Rumbles and blinks a controller, and times how often it reports, through GameController.
@MainActor
final class ControllerProbe {
    /// The haptic engines playing an *Identify*, kept until they finish (an engine let go stops).
    private var engines: [ObjectIdentifier: CHHapticEngine] = [:]
    private var blinking: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var latency: LatencyRun?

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

    // MARK: Check latency

    /// Whether the controller has an analog stick or trigger: only those report continuously while
    /// moved, which `startLatencyCheck` times.
    func hasAnalog(_ key: Controller.DeviceKey) -> Bool {
        guard case .pad(let id) = key, let pad = Self.controller(id) else { return false }
        let profile = pad.physicalInputProfile
        return profile.dpads[GCInputLeftThumbstick] != nil || profile.dpads[GCInputRightThumbstick] != nil
            || profile.buttons[GCInputLeftTrigger]?.isAnalog == true || profile.buttons[GCInputRightTrigger]?.isAnalog == true
    }

    /// Whether a check is running.
    var checking: Controller.DeviceKey? { latency?.key }

    /// Times how often the controller reports while its stick or a trigger is moved
    /// (`LatencyCheck`), from each report's GameController timestamp: until 3 s after the first,
    /// or 10 s without one. `onDone` runs on the main actor, with nil when there was too little
    /// movement to tell. One check at a time: another start replaces it.
    func startLatencyCheck(_ key: Controller.DeviceKey, onDone: @escaping @MainActor (LatencyCheck.Result?) -> Void) {
        cancelLatencyCheck()
        guard case .pad(let id) = key, let pad = Self.controller(id)?.extendedGamepad else { return }
        let feed = LatencyFeed()
        // The handler in place (the input pump's, during a game) keeps running alongside.
        let previous = pad.valueChangedHandler
        pad.valueChangedHandler = { profile, element in
            previous?(profile, element)
            guard Self.isAnalog(element, of: profile) else { return }
            let at = profile.lastEventTimestamp
            let now = ProcessInfo.processInfo.systemUptime
            feed.add(Int64(at * 1000), ageMs: Int64(((now - at) * 1000).rounded()))
        }
        let begun = Self.nowMs()
        let ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100)) // Cancelled: the loop ends.
                guard !Task.isCancelled else { return }
                let check = feed.check
                if check.over(nowMs: Self.nowMs(), begunMs: begun) {
                    self?.cancelLatencyCheck()
                    onDone(check.result())
                    return
                }
            }
        }
        latency = LatencyRun(key: key, pad: pad, previous: previous, ticker: ticker)
    }

    /// Stops a check (Back while it runs, or the page closing), giving the controller its handler
    /// back.
    func cancelLatencyCheck() {
        guard let run = latency else { return }
        latency = nil
        run.ticker.cancel()
        run.pad.valueChangedHandler = run.previous
    }

    /// Stops everything this started (the page closing): a check, and any light still blinking.
    func stop() {
        cancelLatencyCheck()
        blinking.values.forEach { $0.cancel() }
        blinking = [:]
    }

    // MARK: Helpers

    private struct LatencyRun {
        let key: Controller.DeviceKey
        let pad: GCExtendedGamepad
        let previous: GCExtendedGamepadValueChangedHandler?
        let ticker: Task<Void, Never>
    }

    /// The reports, fed on GameController's handler queue and read on the main actor.
    private final class LatencyFeed: @unchecked Sendable {
        // Safe: `value` is only touched under `lock` (the handler queue writes, the main actor reads).
        private let lock = NSLock()
        private var value = LatencyCheck()

        func add(_ ms: Int64, ageMs: Int64) { lock.withLock { value.add(ms, ageMs: ageMs) } }
        var check: LatencyCheck { lock.withLock { value } }
    }

    /// A stick or an analog trigger (or one of a stick's axes): what moves on every report.
    private nonisolated static func isAnalog(_ element: GCControllerElement, of pad: GCExtendedGamepad) -> Bool {
        let analog: [GCControllerElement] = [pad.leftThumbstick, pad.rightThumbstick, pad.leftTrigger, pad.rightTrigger]
        return analog.contains { $0 === element || $0 === element.collection }
    }

    private static func controller(_ id: ObjectIdentifier) -> GCController? {
        GCController.controllers().first { ObjectIdentifier($0) == id }
    }

    private nonisolated static func nowMs() -> Int64 { Int64(ProcessInfo.processInfo.systemUptime * 1000) }
}

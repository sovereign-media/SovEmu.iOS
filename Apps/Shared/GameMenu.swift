import Foundation
import SovEmuKit
import SwiftUI

/// One row of the in-game menu.
struct MenuItem: Identifiable {
    let id: String
    let title: String
    var detail: String?
    /// Confirm (south, Enter, Space, or a tap).
    var action: () -> Void
    /// Left (−1) and right (+1), for rows that hold a value.
    var adjust: ((Int) -> Void)?
    /// A picture before the title: a save's screenshot (a `/media/…` path).
    var image: String?
    /// The shape to show `image` at, width over height (`SaveSlot.screenshotAspect`); 4:3 when nil.
    var imageAspect: Double?
    /// Whether it can be picked (a load picker's empty slot cannot); dimmed when not.
    var enabled = true
    /// A delete button beside the row (a cheat's).
    var onDelete: (() -> Void)?
    /// The SF Symbol before the title, where the TV draws one (Android's Lucide icons).
    var icon: String?
    /// What a remapping row's button is bound to, one key cap each (the TV draws them as caps).
    var keys: [String]?
    /// A switch's state, on a row that turns something on and off (a cheat), where the TV draws one.
    var isOn: Bool?
    /// The one in force of a set of choices (a display filter), marked with a check.
    var checked = false
    /// On a page laid out in lines of controls side by side (the TV's controller cards, after
    /// Android's), the line it is on: up and down go to the nearest control on the line above or
    /// below, and left and right along its own line, as Compose's focus moves there.
    var line: Int?
    /// Where it sits across its line, 0 (left) to 1 (right), for finding the nearest above or below.
    var x = 0.0
    /// What VoiceOver calls it, where its title alone doesn't say which it is: a controller card's
    /// "Buttons" is "Buttons for Xbox Wireless Controller".
    var spokenTitle: String?
}

/// The in-game menu's pages and the controller-driven navigation through them: the D-pad (or
/// left stick, or arrow keys) moves, south (or Enter, Space) confirms, east (or Escape) goes
/// back. The Controllers page lists the connected devices with their players; a device's page
/// chooses the system whose mappings it edits (or all systems) and rebinds each of the system's
/// buttons, by its own label, by pressing an input on that device, with the system's pad and the
/// player's controller drawn side by side. Its mappings are a `ControllerSettingsModel`'s, as
/// SovEmu.Android's `ControllerSettings` (both ways in: a game's menu, on the game's system, and
/// the Account screen's): saved to the server per model and system, read back after each save or
/// reset; players are for this session only.
@MainActor
@Observable
final class GameMenu {
    enum Page: Equatable {
        case main, controllers
        case device(Controller.DeviceKey)
    }

    /// Waiting for an input on `device` to bind to `button`.
    struct Capture {
        let device: Controller.DeviceKey
        let identity: ControllerIdentity
        let button: RetroButton
        /// The button as the row names it ("C").
        let label: String

    }


    /// What the device page draws above its rows.
    struct Diagrams {
        let system: PadLayout?
        /// Nil for a keyboard, which shows key names instead.
        let controller: PadLayout?
        let highlight: DiagramHighlight
    }

    private(set) var page: Page = .main
    var focus = 0
    private(set) var capture: Capture?
    private(set) var devices: [Controller.Device] = []
    /// Bumped when a mapping changes, so its page redraws.
    private var revision = 0
    private(set) var closedAt = Date.distantPast
    /// The last word of the device page (saved, not saved, a stick's note), which the TV shows in
    /// its banner as SovEmu.Android's does; the phone shows it as a toast.
    private(set) var note: String?

    /// Which mappings the device page edits: the shown system's (the default) or every system's.
    private(set) var scope: MappingScope = .everySystem

    @ObservationIgnored let controller: Controller
    /// The system whose mappings the device page shows: its id and short name.
    @ObservationIgnored private(set) var system: (id: String, short: String) = ("", "") {
        didSet { scope = .system(system.id) }
    }
    /// Its buttons and pad, and the controllers' diagrams (nil until they load, or if not).
    @ObservationIgnored private(set) var info: ControlsInfo?
    @ObservationIgnored var flash: (String) -> Void = { _ in }
    @ObservationIgnored private var watchers: [Controller.DeviceKey: PressWatcher] = [:]
    /// The wait for an input to bind, with its timing (SovEmuKit's `RebindCapture`, as Android's).
    @ObservationIgnored private var rebind: RebindCapture?
    /// Milliseconds on a monotonic clock, for `rebind`.
    @ObservationIgnored var nowMs: () -> Int64 = { Int64(ProcessInfo.processInfo.systemUptime * 1000) }

    // MARK: The controller settings

    /// The Account screen's *Controllers* (SovEmu.Android's `Route.Controllers`): the Controllers
    /// page is the first, so Back and Done there close it.
    @ObservationIgnored var controllersOnly = false
    /// The systems whose mappings the device page can edit, chosen in its *System* field (Android's
    /// `ChoiceField("System")`: "All systems", then each): `controllerSystems`.
    @ObservationIgnored private(set) var systems: [SystemSummary] = []
    /// Another of `systems` was chosen (the Account screen remembers it).
    @ObservationIgnored private var onSystem: (String) -> Void = { _ in }
    /// The mappings and controls of the system shown (SovEmu.Android's `ControllerSettingsModel`):
    /// saves and resets go through it, and it reads back what is in force. In a game it is the
    /// game's own, whose `onChanged` has the game read its mappings again.
    @ObservationIgnored private(set) var settings: ControllerSettingsModel?
    /// The game's system, whose mappings `controller` plays with; nil outside a game. A rebinding
    /// on this system's page is in force at once, as Android's `mixer.setMapping`; on another
    /// system's it waits for nothing, for the game reads its own mappings after the save.
    @ObservationIgnored var liveSystem: String?
    /// A rebinding shown before its save has been read back (Android's page keeps its `mapping`).
    @ObservationIgnored private var edited: Mappings?
    /// *Identify* and *Check latency* on the Controllers page.
    @ObservationIgnored let probe = ControllerProbe()
    /// Controllers *Identify* could neither rumble nor light up on this device: each says why.
    private(set) var cannotIdentify: Set<Controller.DeviceKey> = []
    /// Each controller's *Check latency*, while it runs and once it has said (Android's `checks`).
    private(set) var checks: [Controller.DeviceKey: LatencyState] = [:]

    /// Where one controller's *Check latency* is, as Android's `LatencyUi`.
    enum LatencyState: Equatable {
        case measuring
        case noAnalog
        /// Finished: nil when there was too little movement to time.
        case done(LatencyCheck.Result?)
    }

    /// The controller whose check is running.
    var checking: Controller.DeviceKey? { checks.first { $0.value == .measuring }?.key }
    /// The chosen system's mappings and controls are loading: Buttons waits, and the device page
    /// says so.
    var loading = false
    /// Why the chosen system's controls could not be loaded.
    var loadError: String?

    init(controller: Controller) {
        self.controller = controller
    }

    /// Drives the device page from `settings`, offering `systems`, on whichever system it shows
    /// (or starts to load); `onSystem` hears another being chosen.
    func attach(_ settings: ControllerSettingsModel, systems: [SystemSummary], onSystem: @escaping (String) -> Void = { _ in }) {
        self.settings = settings
        self.systems = systems
        self.onSystem = onSystem
        settings.onState = { [weak self] state in self?.apply(state) }
        apply(settings.state)
    }

    /// Shows the settings' state: its system (with the scope back on it when it changes), its
    /// controls, and whether it is loading.
    private func apply(_ state: ControllerSettingsModel.State) {
        if let id = state.system, id != system.id {
            system = (id, systems.first { $0.id == id }?.short ?? id)
        }
        info = state.controls
        loading = state.loading
        loadError = state.error
        edited = nil
        revision += 1
    }

    /// Shows `id`'s mappings, loading them in place (Android's `settings.select`).
    func select(_ id: String) {
        guard let settings else { return }
        Task { await settings.select(id) }
    }

    /// The mappings the device page shows and edits: the system shown's, once loaded.
    private var shown: Mappings {
        edited ?? settings?.state.mappings ?? Mappings(system: system.id)
    }

    /// The menu opened: start on the main page, ignoring whatever is held.
    func open() {
        page = .main
        focus = 0
        capture = nil
        choicesFocus = nil
        watchers = [:]
        devices = controller.devices()
    }

    func markClosed() {
        closedAt = Date()
        cancelLatencyCheck()
        probe.stop()
    }

    func showControllers() {
        devices = controller.devices()
        show(.controllers)
    }

    private func show(_ next: Page) {
        // Leaving the Controllers page stops a check and forgets what its cards said, as
        // Android's `DeviceList` going away.
        if next != page {
            cancelLatencyCheck()
            checks = [:]
            cannotIdentify = []
        }
        page = next
        note = nil
        choicesFocus = nil
        // On a TV the device page starts on its first button, as SovEmu.Android's (the scope is
        // above it, in the header).
        #if os(tvOS)
        if case .device = next {
            focus = 1
            return
        }
        // The Controllers page starts on the first device's player, as Android's (Done with none).
        if next == .controllers {
            let first = devices.first.map { "port:\($0.key):\($0.port)" } ?? "back"
            focus = controllerCards(close: {}).firstIndex { $0.id == first } ?? 0
            return
        }
        #endif
        focus = 0
    }

    #if os(tvOS)
    /// The TV's Controllers page, as Android's `DeviceList`: each device's card in two lines, its
    /// Identify (not the keyboard's) and Buttons, then its players and Check latency (not the
    /// keyboard's), and Done under them all.
    private func controllerCards(close: @escaping () -> Void) -> [MenuItem] {
        var rows: [MenuItem] = []
        for (i, device) in devices.enumerated() {
            let key = device.key
            let name = device.identity.name
            let pad = !device.identity.isKeyboard
            let top = i * 2, bottom = i * 2 + 1
            if pad {
                rows.append(MenuItem(id: "identify:\(key)", title: "Identify", action: { [weak self] in self?.identify(device) },
                                     line: top, x: 0.8, spokenTitle: "Identify \(name)"))
            }
            let buttons = loading ? "Loading…" : "Buttons"
            rows.append(MenuItem(id: "buttons:\(key)", title: buttons, action: { [weak self] in
                if self?.loading == false { self?.show(.device(key)) }
            }, line: top, x: 1, spokenTitle: "\(buttons) for \(name)"))
            for port in 0..<WireProtocol.maxPorts {
                rows.append(MenuItem(id: "port:\(key):\(port)", title: "\(port + 1)", action: { [weak self] in
                    self?.move(device, by: port - device.port)
                }, checked: device.port == port, line: bottom, x: 0.2 + Double(port) * 0.08,
                spokenTitle: "Player \(port + 1) for \(name)"))
            }
            if pad {
                rows.append(MenuItem(id: "latency:\(key)", title: "Check latency", action: { [weak self] in
                    self?.checkLatency(device)
                }, line: bottom, x: 1, spokenTitle: "Check latency for \(name)"))
            }
        }
        rows.append(MenuItem(id: "back", title: "Done", action: { [weak self] in
            if self?.controllersOnly == true { close() } else { self?.show(.main) }
        }, line: devices.count * 2, x: 0.5))
        return rows
    }
    #endif

    /// Says something on the device page (and as a toast).
    private func say(_ text: String) {
        note = text
        flash(text)
    }

    /// The device whose page is open.
    var openDevice: Controller.Device? {
        guard case .device(let key) = page else { return nil }
        return devices.first { $0.key == key }
    }

    /// Where the device's mapping on this system comes from ("Your own", "Default"), as
    /// SovEmu.Android's "In force here".
    func inForce(_ device: Controller.Device) -> String {
        shown.origin(for: device.identity.id, in: .system(system.id)).text
    }

    // MARK: Pages

    /// The rows of the current page; `main` is the main page's.
    func items(main: [MenuItem], close: @escaping () -> Void) -> [MenuItem] {
        _ = revision
        switch page {
        case .main:
            return main
        case .controllers:
            #if os(tvOS)
            return controllerCards(close: close)
            #else
            var rows = devices.map { device in
                MenuItem(
                    id: "\(device.key)", title: device.identity.name,
                    detail: device.identity.isKeyboard
                        ? "Player \(device.port + 1)"
                        : "\(device.identity.family.displayName) · Player \(device.port + 1)",
                    action: { [weak self] in if self?.loading == false { self?.show(.device(device.key)) } },
                    adjust: { [weak self] delta in self?.move(device, by: delta) })
            }
            rows.append(MenuItem(id: "back", title: "Back", action: { [weak self] in
                if self?.controllersOnly == true { close() } else { self?.show(.main) }
            }))
            return rows
            #endif
        case .device(let key):
            guard let device = devices.first(where: { $0.key == key }) else { return [] }
            let identity = device.identity
            let mappings = shown
            let mapping = mappings.mapping(for: identity.id, in: scope)
            let family: ControllerFamily? = identity.isKeyboard ? nil : identity.family
            #if os(tvOS)
            // The TV's is Android's `ChoiceField`: a click opens its dropdown.
            var rows = [
                MenuItem(id: "scope", title: "System", detail: systemChoice, action: { [weak self] in self?.openChoices() }),
            ]
            #else
            var rows = [
                MenuItem(
                    id: "scope", title: "System", detail: systemChoice,
                    action: { [weak self] in self?.stepSystem(1) },
                    adjust: { [weak self] delta in self?.stepSystem(delta) }),
            ]
            #endif
            // Another system's mappings are loading: nothing to bind until they are in.
            if loading || loadError != nil {
                rows.append(MenuItem(id: "back", title: "Back", action: { [weak self] in self?.show(.controllers) }))
                return rows
            }
            // The TV's device page is SovEmu.Android's: the player is chosen on the Controllers
            // page, not here.
            #if !os(tvOS)
            rows.append(MenuItem(
                id: "player", title: "Player \(device.port + 1)", detail: "◀ ▶ to change",
                action: { [weak self] in self?.move(device, by: device.port == WireProtocol.maxPorts - 1 ? -device.port : 1) },
                adjust: { [weak self] delta in self?.move(device, by: delta) }))
            #endif
            // The system's buttons by its labels ("C" on a Mega Drive is RetroPad A); for every
            // system, all sixteen by RetroPad name.
            for entry in remapButtons(info?.controls, scope: scope) {
                guard let button = entry.retroButton else { continue }
                let inputs = mapping.inputs(for: button).map { inputLabel($0, family: family) }
                rows.append(MenuItem(
                    id: button.name, title: entry.label,
                    detail: "←  " + (inputs.isEmpty ? "—" : inputs.joined(separator: ", ")),
                    action: { [weak self] in self?.startCapture(device, button, label: entry.label) },
                    keys: inputs))
            }
            // The system's analog controls: always their own stick, so shown but never rebound.
            if !identity.isKeyboard {
                for stick in remapSticks(info?.controls, scope: scope) {
                    rows.append(MenuItem(
                        id: "stick:" + stick.key, title: stick.label, detail: "←  " + stick.stickName,
                        action: { [weak self] in
                            self?.say("\(stick.label) is always the \(stick.stickName.lowercased()): sticks are not remapped")
                        },
                        keys: [stick.stickName]))
                }
            }
            // Only the user's own mapping in this scope can be reset; a default is in force.
            if mappings.canReset(identity.id, in: scope) {
                rows.append(MenuItem(id: "reset", title: "Reset to defaults", action: { [weak self] in self?.reset(identity) }))
            }
            rows.append(MenuItem(id: "back", title: "Back", action: { [weak self] in self?.show(.controllers) }))
            #if os(tvOS)
            // The TV draws Reset and Back side by side at the foot: left and right move between them.
            if rows.count >= 2, rows[rows.count - 2].id == "reset" {
                let last = rows.count - 1
                rows[last - 1].adjust = { [weak self] delta in if delta > 0 { self?.focus = last } }
                rows[last].adjust = { [weak self] delta in if delta < 0 { self?.focus = last - 1 } }
            }
            #endif
            return rows
        }
    }

    var heading: String? {
        switch page {
        case .main: nil
        case .controllers: devices.isEmpty ? "No controller or keyboard connected. The touch controls are player 1." : "Controllers"
        case .device(let key):
            devices.first { $0.key == key }.map { device in
                let origin = shown.origin(for: device.identity.id, in: scope)
                return "\(device.identity.name) · \(origin.text)"
            }
        }
    }

    /// What the capture overlay says (docs/CONTROLLERS.md, Remapping).
    var capturePrompt: String? {
        guard let capture else { return nil }
        let what = capture.identity.isKeyboard ? "Press a key" : "Press a button on \(capture.identity.name)"
        let back = capture.identity.isKeyboard ? "Esc" : capture.identity.family.label(.east)
        return "\(what) for \(capture.label)\n· tap \(back) to cancel, hold it to bind it"
    }

    /// The diagrams for the device page, lighting the focused button's keys.
    func diagrams(_ rows: [MenuItem]) -> Diagrams? {
        guard case .device(let key) = page, let device = devices.first(where: { $0.key == key }) else { return nil }
        let focused = rows.indices.contains(focus) ? RetroButton(name: rows[focus].id) : nil
        let button = capture?.button ?? focused
        let mapping = shown.mapping(for: device.identity.id, in: scope)
        let systemLayout = scope == .everySystem ? nil : info?.controls?.layout
        let controllerLayout = device.identity.isKeyboard ? nil : info?.layout(for: device.identity.family)
        guard systemLayout != nil || controllerLayout != nil else { return nil }
        let stick = capture == nil && rows.indices.contains(focus)
            ? remapSticks(info?.controls, scope: scope).first { "stick:" + $0.key == rows[focus].id } : nil
        let highlight = stick.map { DiagramHighlight(stick: $0) } ?? DiagramHighlight(button: button, mapping: mapping)
        return Diagrams(system: systemLayout, controller: controllerLayout, highlight: highlight)
    }

    // MARK: Actions

    /// *Identify*: pulses the controller once for each player number; one that can neither rumble
    /// nor light up says so, rather than do nothing.
    private func identify(_ device: Controller.Device) {
        if probe.identify(device.key, port: device.port) {
            cannotIdentify.remove(device.key)
        } else {
            cannotIdentify.insert(device.key)
        }
    }

    /// *Check latency*, as Android's: a controller with no analog stick or trigger says it can't
    /// be checked; otherwise its reports are timed (one controller at a time), and the result
    /// shown on its card.
    private func checkLatency(_ device: Controller.Device) {
        let key = device.key
        if !probe.hasAnalog(key) {
            checks[key] = .noAnalog
        } else if checking == nil {
            checks[key] = .measuring
            probe.startLatencyCheck(key) { [weak self] result in self?.checks[key] = .done(result) }
        }
    }

    /// Stops a running check and forgets it (Back while it runs, or leaving the page).
    private func cancelLatencyCheck() {
        probe.cancelLatencyCheck()
        if let checking { checks[checking] = nil }
    }

    private func move(_ device: Controller.Device, by delta: Int) {
        let port = (device.port + delta + WireProtocol.maxPorts) % WireProtocol.maxPorts
        controller.setPort(device.key, port)
        devices = controller.devices()
    }

    /// What the *System* field shows: "All systems", or the system's full name.
    var systemChoice: String {
        if scope == .everySystem { return "All systems" }
        return systems.first { $0.id == system.id }?.name ?? system.short
    }

    /// What the *System* field offers, as Android's `ChoiceField`: "All systems" (nil), then each
    /// system by its full name.
    var systemChoices: [(id: String?, label: String)] {
        [(nil, "All systems")] + systems.map { ($0.id, $0.name) }
    }

    /// The choice in force: nil for every system.
    var chosenSystem: String? { scope == .everySystem ? nil : system.id }

    /// The *System* dropdown is open (the TV's), on this choice of `systemChoices`.
    private(set) var choicesFocus: Int?

    /// Opens the *System* dropdown on the choice in force.
    private func openChoices() {
        choicesFocus = systemChoices.firstIndex { $0.id == chosenSystem } ?? 0
    }

    /// An action while the dropdown is open: up and down move through it, a click chooses and
    /// closes it, Back closes it, as Android's `DropdownMenu`.
    private func performChoices(_ action: MenuAction, at index: Int) {
        let choices = systemChoices
        switch action {
        case .up: choicesFocus = max(0, index - 1)
        case .down: choicesFocus = min(choices.count - 1, index + 1)
        case .left, .right: break
        case .confirm:
            choicesFocus = nil
            if choices.indices.contains(index) { choose(choices[index].id) }
        case .back: choicesFocus = nil
        }
    }

    /// Steps the *System* row through `systemChoices` (the phone's row; the TV opens a dropdown).
    private func stepSystem(_ delta: Int) {
        let choices = systemChoices.map(\.id)
        let at = choices.firstIndex(of: chosenSystem) ?? 0
        choose(choices[(at + delta % choices.count + choices.count) % choices.count])
    }

    /// A *System* chosen, as Android's `onSelect`: every system's or the shown system's mappings
    /// at once, another system's once they load in place.
    func choose(_ id: String?) {
        cancelCapture()
        note = nil
        if id == nil {
            scope = .everySystem
        } else if id == system.id {
            scope = .system(system.id)
        } else if let id {
            select(id)
            onSystem(id)
        }
    }

    func startCapture(_ device: Controller.Device, _ button: RetroButton, label: String) {
        let held = controller.held()[device.key] ?? []
        let isKeyboard = device.identity.isKeyboard
        rebind = RebindCapture(
            back: RebindCapture.backInput(isKeyboard: isKeyboard), alreadyHeld: held, startMs: nowMs(),
            bindable: { isKeyboard ? KeyNames.bindable($0) : PadInput(rawValue: $0) != nil })
        capture = Capture(device: device.key, identity: device.identity, button: button, label: label)
        note = nil
    }

    func cancelCapture() {
        capture = nil
        watchers = [:]
    }

    private func bind(_ input: String, _ capture: Capture) {
        let id = capture.identity.id
        let scope = scope
        let mappings = shown
        let mapping = mappings.mapping(for: id, in: scope).rebinding(input, to: capture.button)
        edited = mappings.applying(mapping, for: id, in: scope)
        // For the game's own system it is in force at once; an every-system mapping may sit under
        // this system's, and another system's is not the game's: both wait for the read-back.
        if case .system(let shownSystem) = scope, shownSystem == liveSystem {
            controller.mappings = controller.mappings.applying(mapping, for: id, in: scope)
        }
        cancelCapture()
        revision += 1
        guard let settings else { return }
        let name = capture.identity.name
        Task { @MainActor in
            do {
                // Saved in the scope, then both lists read back: what is in force may change.
                try await settings.save(mapping, for: id, name: name, in: scope)
                self.note = "Saved"
            } catch {
                self.say("Not saved: \(error.localizedDescription)")
            }
        }
    }

    /// Removes the user's own mapping in the scope, then shows what the server says is in force:
    /// their own for every system, a default for the model, else the built-in defaults.
    private func reset(_ identity: ControllerIdentity) {
        guard let settings else { return }
        let scope = scope
        cancelCapture()
        Task { @MainActor in
            do {
                try await settings.reset(identity.id, in: scope)
                // Android's page goes back to its first button.
                #if os(tvOS)
                self.focus = 1
                #endif
                self.say("Back to the defaults")
            } catch {
                self.say("Not reset: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Polling

    /// Reads the devices once (about every frame while the menu is open).
    func poll(main: [MenuItem], close: @escaping () -> Void) {
        let now = controller.devices()
        if now.map(\.key) != devices.map(\.key) || now.map(\.port) != devices.map(\.port) {
            // The focus stays on its control as devices come and go, not on its place in the rows
            // (on the Apple TV simulator a keyboard comes and goes with the remote's presses).
            let before = items(main: main, close: close).map(\.id)
            devices = now
            focus = MenuFocus.rebuilt(focus: focus, from: before, to: items(main: main, close: close).map(\.id))
        }
        if case .device(let key) = page, !devices.contains(where: { $0.key == key }) {
            capture = nil
            show(.controllers)
        }
        if capture != nil {
            pollCapture()
            return
        }
        let rows = items(main: main, close: close)
        let clamped = min(focus, max(0, rows.count - 1))
        if clamped != focus { focus = clamped }
        for (key, held) in controller.held(stick: true) {
            var watcher = watchers[key] ?? PressWatcher(holding: held)
            let pressed = watcher.pressed(held)
            watchers[key] = watcher
            let before = page
            for input in pressed.sorted() {
                guard let action = MenuAction.of(input) else { continue }
                // The controller being checked is moving its stick for the check: only its Back
                // reaches the page (Android gives the check its motion events alone).
                if key == checking, action != .back { continue }
                let echo = isEcho(action, polled: true)
                inputTrace("poll: \(input) -> \(action)\(echo ? " (echo, dropped)" : "")")
                if echo { continue }
                perform(action, rows, close: close)
                // A row may have changed the page or started a capture: read the rest next time.
                if capture != nil || page != before { return }
            }
        }
    }

    /// One action from somewhere other than a polled controller: the Apple TV remote, through
    /// tvOS's own move, select and Back commands. Ignored while a remapping waits for an input.
    func act(_ action: MenuAction, main: [MenuItem], close: @escaping () -> Void) {
        guard capture == nil else { return }
        let echo = isEcho(action, polled: false)
        inputTrace("menu command: \(action)\(echo ? " (echo, dropped)" : "")")
        if echo { return }
        perform(action, items(main: main, close: close), close: close)
    }

    /// The last action taken, whether it was polled, and when (system uptime, seconds).
    private var lastAction: (action: MenuAction, polled: Bool, at: TimeInterval)?

    /// Whether this action is the second copy of one press. On an Apple TV a controller raises
    /// tvOS's move, select and Back commands as well as being polled, and the remote can be
    /// polled as well as raising them: one press reaches the menu once from each, in either
    /// order. The copy from the other source within 0.3 s is dropped (once: a third press is
    /// real); repeated presses from one source are never dropped.
    func isEcho(_ action: MenuAction, polled: Bool) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastAction, last.action == action, last.polled != polled, now - last.at < 0.3 {
            lastAction = nil
            return true
        }
        lastAction = (action, polled, now)
        return false
    }

    private func perform(_ action: MenuAction, _ rows: [MenuItem], close: () -> Void) {
        if let choicesFocus {
            performChoices(action, at: choicesFocus)
            return
        }
        // Back while a check runs cancels it, as Android's `BackHandler`.
        if action == .back, checking != nil {
            cancelLatencyCheck()
            return
        }
        guard !rows.isEmpty else {
            if action == .back || action == .confirm { back(close) }
            return
        }
        if rows.indices.contains(focus), let line = rows[focus].line, rows[focus].adjust == nil, action != .confirm, action != .back {
            moveAcross(action, from: line, rows)
            return
        }
        switch action {
        case .up: focus = max(0, focus - 1)
        case .down: focus = min(rows.count - 1, focus + 1)
        case .left: rows[focus].adjust?(-1)
        case .right: rows[focus].adjust?(1)
        case .confirm: if rows[focus].enabled { rows[focus].action() }
        case .back: back(close)
        }
    }

    /// A move on a page of lines (`MenuItem.line`): along the line, or to the nearest control on
    /// the next line up or down. Nothing there, the focus stays.
    private func moveAcross(_ action: MenuAction, from line: Int, _ rows: [MenuItem]) {
        let here = rows[focus]
        switch action {
        case .left, .right:
            let along = rows.indices.filter { rows[$0].line == line }.sorted { rows[$0].x < rows[$1].x }
            guard let at = along.firstIndex(of: focus) else { return }
            let next = at + (action == .left ? -1 : 1)
            if along.indices.contains(next) { focus = along[next] }
        case .up, .down:
            let lines = Set(rows.compactMap(\.line))
            let target = action == .up ? lines.filter { $0 < line }.max() : lines.filter { $0 > line }.min()
            guard let target else { return }
            let nearest = rows.indices.filter { rows[$0].line == target }.min { abs(rows[$0].x - here.x) < abs(rows[$1].x - here.x) }
            if let nearest { focus = nearest }
        case .confirm, .back: break
        }
    }

    private func back(_ close: () -> Void) {
        switch page {
        case .main: close()
        case .controllers: if controllersOnly { close() } else { show(.main) }
        case .device: show(.controllers)
        }
    }

    private func pollCapture() {
        guard let capture else { return }
        let all = controller.held()
        guard let held = all[capture.device] else {
            cancelCapture()
            return
        }
        // Escape on a keyboard, or Home on the pad, always cancels.
        var guide = false
        if !capture.identity.isKeyboard {
            let keys = all[.keyboard] ?? []
            var keyboard = watchers[.keyboard] ?? PressWatcher(holding: keys)
            guide = keyboard.pressed(keys).contains(KeyNames.menu) || held.contains("home")
            watchers[.keyboard] = keyboard
        }
        guard var rebind else { return }
        let outcome = rebind.update(held: held, nowMs: nowMs(), guide: guide)
        self.rebind = rebind
        switch outcome {
        case .waiting: break
        case .bind(let input): bind(input, capture)
        case .cancel: cancelCapture()
        }
    }
}

/// The menu's panel: a list of rows, the focused one highlighted and kept in view.
struct GameMenuView: View {
    let title: String
    let heading: String?
    let items: [MenuItem]
    @Binding var focus: Int
    var diagrams: GameMenu.Diagrams?
    let prompt: String?
    let onCancelCapture: () -> Void
    /// Drawn beside the rows: the display filter page's preview.
    var preview: AnyView?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            rows
            if let preview { preview.padding(.top, 44) }
        }
        .padding(12)
        .frame(maxWidth: preview != nil ? 720 : diagrams == nil ? 380 : 460)
        .frame(maxHeight: diagrams == nil ? 520 : 640)
        .fixedSize(horizontal: false, vertical: true)
        .background(Sov.panel, in: RoundedRectangle(cornerRadius: 16, style: .circular))
        .overlay {
            if let prompt {
                VStack(spacing: 16) {
                    Text(prompt).multilineTextAlignment(.center).foregroundStyle(.white)
                    Button("Cancel", action: onCancelCapture).buttonStyle(.bordered)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 16, style: .circular))
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.sov(.subheadline)).foregroundStyle(.secondary).padding(8)
            if let heading {
                Text(heading).font(.sov(.headline)).foregroundStyle(.white).padding(.horizontal, 12).padding(.bottom, 4)
            }
            if let diagrams {
                DiagramPair(diagrams: diagrams).frame(maxWidth: .infinity).padding(.bottom, 6)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            row(item, focused: index == focus)
                                .id(item.id)
                                .onTapGesture {
                                    focus = index
                                    if item.enabled { item.action() }
                                }
                        }
                    }
                }
                .onChange(of: focus) { _, new in
                    if items.indices.contains(new) { withAnimation { proxy.scrollTo(items[new].id, anchor: .center) } }
                }
            }
        }
        .frame(maxWidth: preview != nil ? 280 : .infinity)
    }

    private func row(_ item: MenuItem, focused: Bool) -> some View {
        HStack(spacing: 12) {
            if item.adjust != nil && focused { Image(systemName: "chevron.left").font(.sov(.caption)) }
            if let image = item.image {
                ZStack {
                    Color.black
                    if !image.isEmpty { RemoteImage(path: image, contentMode: .fit, pixelated: true) }
                }
                .frame(width: 64, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .circular))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .circular).stroke(Sov.hairline, lineWidth: 1))
            }
            if item.image != nil, let detail = item.detail {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.sov(.title3))
                    Text(detail).font(.sov(.callout)).foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                Text(item.title).font(.sov(.title3))
                Spacer()
                if let detail = item.detail { Text(detail).font(.sov(.body)).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
            }
            if item.adjust != nil && focused { Image(systemName: "chevron.right").font(.sov(.caption)) }
            if item.checked { Image(systemName: "checkmark").font(.sov(.body, .semibold)).foregroundStyle(Sov.accent) }
            if let onDelete = item.onDelete {
                Button(action: onDelete) {
                    Image(systemName: "trash").font(.sov(.callout)).foregroundStyle(Sov.slate400).frame(width: 36, height: 36)
                        .background(.white.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .opacity(item.enabled ? 1 : 0.4)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(focused ? Color.white.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .circular))
    }
}

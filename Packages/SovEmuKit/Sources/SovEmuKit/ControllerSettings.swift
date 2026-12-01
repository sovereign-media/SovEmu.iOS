import Foundation

// The controller settings for one system at a time, after SovEmu.Android's ControllerSettings.kt
// (`ControllerSettingsModel`), for both ways in on the Apple TV: the in-game menu's *Controllers*
// opens them on the game's system, the Account screen's on the system last chosen, and choosing
// another loads its mappings and controls in place. In a game, `onChanged` has it read its own
// mappings again after a save or reset, so the system shown never swaps the ones it plays with.

/// What the controller settings ask the server; `SovEmuAPI` implements it.
public protocol ControllerSettingsService: ControllerMappingService {
    func controls(system: String) async throws -> ControlsInfo
}

extension SovEmuAPI: ControllerSettingsService {}

/// The controller settings for one system at a time. `select` another system and its mappings
/// (this system's, and every system's) and its controls (labels, the console's pad) load in its
/// place; a choice made while one was loading wins over it. `onChanged` hears every save and
/// reset.
@MainActor
public final class ControllerSettingsModel {
    /// One system's settings, once loaded; `mappings` and `controls` are nil while they load.
    public struct State: Sendable, Equatable {
        public var system: String?
        public var mappings: Mappings?
        public var controls: ControlsInfo?
        public var error: String?

        public init(system: String? = nil, mappings: Mappings? = nil, controls: ControlsInfo? = nil, error: String? = nil) {
            (self.system, self.mappings, self.controls, self.error) = (system, mappings, controls, error)
        }

        public var loading: Bool { system != nil && mappings == nil && error == nil }
    }

    /// What is shown; `onState` hears each change.
    public private(set) var state = State() {
        didSet { onState(state) }
    }

    public var onState: @MainActor (State) -> Void = { _ in }

    private let service: any ControllerSettingsService
    private let onChanged: @MainActor () -> Void
    /// Counts `select`s, so only the last one's answer is shown.
    private var generation = 0

    public init(service: any ControllerSettingsService, onChanged: @escaping @MainActor () -> Void = {}) {
        self.service = service
        self.onChanged = onChanged
    }

    /// Shows `system`'s settings, loading them (again, if it is the one shown). Returns once they
    /// have loaded or failed; a later `select` makes this one's answer go unused.
    public func select(_ system: String) async {
        generation += 1
        let mine = generation
        state = State(system: system)
        do {
            async let mappings = Mappings.fetch(system: system, with: service)
            async let controls = service.controls(system: system)
            let (m, c) = try await (mappings, controls)
            guard generation == mine else { return }
            state = State(system: system, mappings: m, controls: c)
        } catch {
            guard generation == mine else { return }
            state = State(system: system, error: "Could not load the controls: \(error.localizedDescription)")
        }
    }

    /// Saves a model's mapping for `scope` (this system or every system), then reads back what is
    /// in force for both scopes, into the state shown. Nothing happens before a system has loaded.
    public func save(_ map: ControllerMap, for controller: String, name: String, in scope: MappingScope) async throws {
        guard let mappings = state.mappings else { return }
        let next = try await mappings.saving(map, for: controller, name: name, in: scope, with: service)
        if state.system == mappings.system { state.mappings = next }
        onChanged()
    }

    /// Removes the user's own mapping for a model in `scope`, then reads back what is in force.
    public func reset(_ controller: String, in scope: MappingScope) async throws {
        guard let mappings = state.mappings else { return }
        let next = try await mappings.resetting(controller, in: scope, with: service)
        if state.system == mappings.system { state.mappings = next }
        onChanged()
    }
}

/// The systems the controller settings offer, as SovEmu.Android's `controllerSystems`: those with
/// games, and `current` whatever it holds.
public func controllerSystems(_ systems: [SystemSummary], current: String?) -> [SystemSummary] {
    systems.filter { $0.gameCount > 0 || $0.id == current }
}

/// The system the Account screen's *Controllers* opens on, as SovEmu.Android's
/// `ControllerSettingsViewModel.open`: the one last chosen if it is still offered, else the first;
/// nil while nothing is offered.
public func controllerSystemToOpen(offered: [String], lastChosen: String?) -> String? {
    if let lastChosen, offered.contains(lastChosen) { return lastChosen }
    return offered.first
}

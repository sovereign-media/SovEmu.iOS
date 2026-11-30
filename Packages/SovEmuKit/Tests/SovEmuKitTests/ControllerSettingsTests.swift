import Foundation
import Testing
@testable import SovEmuKit

/// The controller settings, one system at a time, from the account menu: the same cases as
/// SovEmu.Android's ControllerSettingsTest.
@MainActor
struct ControllerSettingsTests {
    /// Mappings kept per scope (a system's id, or nil for every system).
    private actor FakeMappings: ControllerSettingsService {
        var stored: [String?: [ControllerMapping]] = [:]
        var asked: [String?] = []
        var controlsAsked: [String] = []
        /// While set, `controls` for this system waits until `release`.
        var gated: String?
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func store(_ mapping: ControllerMapping, for system: String?) { stored[system, default: []].append(mapping) }
        func gate(_ system: String) { gated = system }

        func release() {
            gated = nil
            waiting.forEach { $0.resume() }
            waiting = []
        }

        func controllerMappings(system: String?) async throws -> [ControllerMapping] {
            asked.append(system)
            return stored[system] ?? []
        }

        func saveControllerMapping(controller: String, system: String?, name: String, bindings: [ControllerBinding]) async throws
            -> ControllerMapping
        {
            let m = ControllerMapping(controller: controller, system: system, name: name, bindings: bindings, source: .user)
            stored[system, default: []].removeAll { $0.controller == controller }
            stored[system, default: []].append(m)
            return m
        }

        func resetControllerMapping(controller: String, system: String?) async throws -> Bool {
            let before = stored[system]?.count ?? 0
            stored[system]?.removeAll { $0.controller == controller }
            return (stored[system]?.count ?? 0) != before
        }

        func controls(system: String) async throws -> ControlsInfo {
            controlsAsked.append(system)
            if gated == system { await withCheckedContinuation { waiting.append($0) } }
            return ControlsInfo(controls: nil, controllerLayouts: [])
        }
    }

    private let swap = ControllerMap.pad.rebinding("south", to: .a).rebinding("east", to: .b)

    @Test func aSystemsMappingsLoadForItAndForEverySystem() async {
        let api = FakeMappings()
        await api.store(ControllerMapping(controller: "xbox", system: "snes", name: "Pad", bindings: swap.bindingInputs, source: .user),
                        for: "snes")
        let model = ControllerSettingsModel(service: api)
        var seen: [ControllerSettingsModel.State] = []
        model.onState = { seen.append($0) }
        await model.select("snes")
        // It said it was loading before the answer came.
        #expect(seen.first?.loading == true)
        let state = model.state
        #expect(state.error == nil)
        #expect(state.system == "snes")
        // Both lists, fetched together in either order.
        #expect(Set(await api.asked) == ["snes", nil])
        #expect(state.mappings?.canReset("xbox", in: .system("snes")) == true)
    }

    /// A slow answer for a system no longer chosen must not replace the one chosen after it.
    @Test func choosingAnotherSystemWhileOneLoadsShowsTheOneChosenLast() async {
        let api = FakeMappings()
        await api.gate("nes")
        let model = ControllerSettingsModel(service: api)
        let first = Task { await model.select("nes") }
        // Wait until the first load is held at the gate.
        while await !api.controlsAsked.contains("nes") { await Task.yield() }
        await model.select("gba")
        await api.release()
        await first.value
        #expect(model.state.system == "gba")
        #expect(model.state.mappings?.system == "gba")
    }

    @Test func savingAndResettingGoToTheSystemShownAndTellTheGame() async throws {
        let api = FakeMappings()
        var changed = 0
        let model = ControllerSettingsModel(service: api) { changed += 1 }
        await model.select("md")
        try await model.save(swap, for: "xbox", name: "Pad", in: .system("md"))
        #expect(await api.stored["md"]?.map(\.system) == ["md"])
        #expect(model.state.mappings?.canReset("xbox", in: .system("md")) == true)
        try await model.save(swap, for: "xbox", name: "Pad", in: .everySystem)
        #expect(await api.stored[nil]?.count == 1)
        try await model.reset("xbox", in: .system("md"))
        #expect(model.state.mappings?.canReset("xbox", in: .system("md")) == false)
        #expect(changed == 3)
    }

    /// In a game, choosing another system on the Controllers page only shows its mappings: the
    /// game is told (and reads its own mappings again) on a save or reset, never on a choice.
    @Test func choosingAnotherSystemDoesNotTellTheGame() async {
        let api = FakeMappings()
        var changed = 0
        let model = ControllerSettingsModel(service: api) { changed += 1 }
        await model.select("md")
        await model.select("snes")
        #expect(model.state.system == "snes")
        #expect(changed == 0)
    }

    @Test func nothingIsSavedBeforeASystemHasLoaded() async throws {
        let api = FakeMappings()
        let model = ControllerSettingsModel(service: api)
        try await model.save(swap, for: "xbox", name: "Pad", in: .system("md"))
        #expect(await api.stored.isEmpty)
        #expect(model.state.system == nil)
    }

    /// As SovEmu.Android's `ControllerSettingsViewModel.open` and `controllerSystems`: the system
    /// last chosen while it is still offered, and only systems with games (or the one shown).
    @Test func itOpensOnTheSystemLastChosenWhileItIsOffered() {
        #expect(controllerSystemToOpen(offered: ["nes", "snes"], lastChosen: "snes") == "snes")
        #expect(controllerSystemToOpen(offered: ["nes", "snes"], lastChosen: "gba") == "nes")
        #expect(controllerSystemToOpen(offered: [], lastChosen: "nes") == nil)
        let systems = [
            SystemSummary(id: "nes", name: "NES", short: "NES", gameCount: 3),
            SystemSummary(id: "gba", name: "Game Boy Advance", short: "GBA", gameCount: 0),
            SystemSummary(id: "md", name: "Mega Drive", short: "MD", gameCount: 0),
        ]
        #expect(controllerSystems(systems, current: "md").map(\.id) == ["nes", "md"])
    }
}

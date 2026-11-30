// The account menu's *Controllers*: the controller settings outside a game, as SovEmu.Android's
// `Route.Controllers` (SharedRoutes.kt, over `ControllerSettings` in Controllers.kt and
// `ControllerSettingsViewModel`): the same pages as the in-game menu's Controllers
// (`TVControllerList`, `TVDevicePage`), on the surface, opened on the system last chosen, with a
// *System* row on a device's page to choose another (or all systems). Players chosen here hold in
// the next game: the controllers are the app's (`RootView`'s), as Android's are the activity's.
import SovEmuKit
import SwiftUI

struct TVControllerSettings: View {
    let controller: Controller
    let api: SovEmuAPI
    /// The library's systems; those with games are offered.
    let systems: [SystemSummary]
    let settings: AppSettings
    let onClose: () -> Void

    @State private var menu: GameMenu?
    @State private var model: ControllerSettingsModel?

    var body: some View {
        // As in a game, the controllers and the remote are read through GameController only, so
        // a controller's presses can be bound rather than move tvOS's focus.
        GameControllers(owned: true, content: page.environment(\.colorScheme, .dark).tint(Sov.accent))
            .ignoresSafeArea()
    }

    private var page: some View {
        ZStack {
            Sov.surface.ignoresSafeArea()
            if let menu {
                let items = menu.items(main: [], close: onClose)
                switch menu.page {
                case .device:
                    TVDevicePage(menu: menu, items: items)
                default:
                    TVControllerList(devices: menu.devices, items: items, focus: menu.focus, loading: menu.loading)
                }
            }
            // The menus' scan lines, over this page too.
            Scanlines()
        }
        .focusable()
        // The remote, through tvOS's commands: the click pad moves, a click chooses, Back goes
        // back (and closes from the device list). A controller's copies are dropped: it drives the
        // pages by polling, as in a game.
        .onExitCommand { remote(.back) }
        .onPlayPauseCommand { remote(.confirm) }
        .onMoveCommand { direction in
            switch direction {
            case .up: remote(.up)
            case .down: remote(.down)
            case .left: remote(.left)
            case .right: remote(.right)
            @unknown default: break
            }
        }
        .onTapGesture { remote(.confirm) }
        .task { await run() }
    }

    /// Opens on the device list and the system last chosen, then polls the controllers about
    /// every frame until the page closes.
    private func run() async {
        let offered = controllerSystems(systems, current: nil)
        let menu = GameMenu(controller: controller)
        let model = ControllerSettingsModel(service: api)
        menu.api = api
        menu.controllersOnly = true
        menu.systems = offered
        menu.settings = model
        model.onState = { [weak menu, controller] state in
            guard let menu else { return }
            menu.loading = state.loading
            menu.loadError = state.error
            menu.info = state.controls
            if let mappings = state.mappings { controller.mappings = mappings }
        }
        menu.onSystem = { [weak menu, weak model] chosen in
            settings.controllersSystem = chosen.id
            guard let menu, let model else { return }
            select(chosen, menu: menu, model: model)
        }
        menu.open()
        menu.showControllers()
        self.menu = menu
        self.model = model
        if let id = controllerSystemToOpen(offered: offered.map(\.id), lastChosen: settings.controllersSystem),
           let first = offered.first(where: { $0.id == id }) {
            select(first, menu: menu, model: model)
        }
        while !Task.isCancelled {
            menu.poll(main: [], close: onClose)
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    /// Shows `system`'s mappings, loading them in place.
    private func select(_ system: SystemSummary, menu: GameMenu, model: ControllerSettingsModel) {
        menu.system = (system.id, system.short)
        menu.info = nil
        menu.loading = true
        menu.loadError = nil
        Task { await model.select(system.id) }
    }

    /// An action from the remote, a moment later: a controller raises the same commands, and
    /// its press has been read by then if it was a controller's.
    private func remote(_ action: MenuAction) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60)) // Cancelled only with the view: nothing to do.
            guard !controller.padActive() else { return }
            menu?.act(action, main: [], close: onClose)
        }
    }
}

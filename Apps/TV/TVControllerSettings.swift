// The Account screen's *Controllers*: the controller settings outside a game, as SovEmu.Android's
// `Route.Controllers` (SharedRoutes.kt, over `ControllerSettings` in Controllers.kt and
// `ControllerSettingsViewModel`): the same pages and the same `ControllerSettingsModel` as the
// in-game menu's Controllers (`TVControllerList`, `TVDevicePage`), on the surface, opened on the
// system last chosen, with a *System* field on a device's page to choose another (or all
// systems). Players chosen here hold in the next game: the controllers are the app's
// (`RootView`'s), as Android's are the activity's.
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
        // a controller's presses can be bound rather than move tvOS's focus. Hosted apart, so it is
        // given the app's font too.
        GameControllers(owned: true, content: page.environment(\.colorScheme, .dark).tint(Sov.accent)
            .font(.sov(.body)))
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
                    TVControllerList(menu: menu, items: items)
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
        // A light still blinking goes back to what it showed.
        .onDisappear { menu?.markClosed() }
    }

    /// Opens on the device list and the system last chosen, then polls the controllers about
    /// every frame until the page closes.
    private func run() async {
        let offered = controllerSystems(systems, current: nil)
        let menu = GameMenu(controller: controller)
        // No game is playing: nothing to tell of a save or reset (the next game reads its own).
        let model = ControllerSettingsModel(service: api)
        menu.controllersOnly = true
        menu.attach(model, systems: offered) { [settings] chosen in settings.controllersSystem = chosen }
        menu.open()
        menu.showControllers()
        self.menu = menu
        self.model = model
        if let id = controllerSystemToOpen(offered: offered.map(\.id), lastChosen: settings.controllersSystem) {
            menu.select(id)
        }
        while !Task.isCancelled {
            menu.poll(main: [], close: onClose)
            try? await Task.sleep(for: .milliseconds(16))
        }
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

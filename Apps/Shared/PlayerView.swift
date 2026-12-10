// The player, as SovEmu.Android's (`Player.kt`, `GameSplash.kt`, `StatsOverlay.kt`, with
// `:common:designsystem`'s `QualityChip.kt`) and SovEmu.Web's: the game, its loading screen, the
// notices over it and the in-game menu's scrim.
import GameController
import SwiftUI
import SovEmuKit
import WebRTC

/// The stream's video view.
struct VideoView: UIViewRepresentable {
    let view: MetalVideoView

    func makeUIView(context: Context) -> MetalVideoView { view }
    func updateUIView(_ uiView: MetalVideoView, context: Context) {}
}

/// Systems whose picture keeps its own shape rather than a TV's 4:3.
private let handhelds: Set<String> = ["gb", "gbc", "gba", "gamegear"]

/// Where stats are turned on, and on the overlay: they cost a little every second.
private let statsWarning = "Showing stats can affect game performance."

/// A size on the phone, or SovEmu.Android TV's for the same thing on a TV: Android lays a TV out
/// 1280 dp wide, so one of its dp is 1.5 of the TV's 1920 points.
private func sized(_ phone: CGFloat, tv androidDp: CGFloat) -> CGFloat { onTV(phone, tv: androidDp * 1.5) }

/// The same size on both: Android's phone and TV values are one, in dp.
private func sized(_ value: CGFloat) -> CGFloat { sized(value, tv: value) }

/// Anything that is one thing on the phone and another on a TV.
private func platform<T>(_ phone: T, tv: T) -> T {
    #if os(tvOS)
    tv
    #else
    phone
    #endif
}

/// Waits for Continue or Start over, when there is an auto save and the player was not asked yet.
@MainActor
@Observable
private final class Chooser {
    var asking = false
    @ObservationIgnored private var continuation: CheckedContinuation<Start, Never>?

    /// Start over, without asking, when the player leaves meanwhile: the start that waits on it
    /// must end rather than stay suspended.
    func ask() async -> Start {
        await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if Task.isCancelled {
                    c.resume(returning: .new)
                    return
                }
                continuation = c
                asking = true
            }
        } onCancel: {
            Task { @MainActor in self.choose(.new) }
        }
    }

    func choose(_ start: Start) {
        asking = false
        continuation?.resume(returning: start)
        continuation = nil
    }
}

/// What the loading screen follows that changes while the game starts (the server's progress
/// four times a second, the check of the connection, the wait for a picture, the reconnects):
/// its own model, so only the loading screen redraws for it.
@MainActor
@Observable
private final class LoadingState {
    var start = StartTracker()
}

/// The stats overlay's rows (nil while it is off or has no sample yet) and its graph, new every
/// second: its own model, so only the overlay redraws for them.
@MainActor
@Observable
private final class StatsState {
    var rows: [(label: String, value: String)]?
    var history = LatencyHistory()
}

/// The system's uptime in ms: the session's clock (reconnecting, the wait for a picture, stalls),
/// which only moves forward.
private func uptimeMs() -> Int64 { Int64(ProcessInfo.processInfo.systemUptime * 1000) }

/// The connection made ready while the game loads (`Stream` makes its offer and gathers its
/// candidates at once), until `keepConnected` takes it; closed if it never does.
@MainActor
private final class FirstStream {
    private var task: Task<Stream, Never>?
    private var over = false

    func made(_ stream: Task<Stream, Never>) {
        guard !over else {
            Task { await stream.value.close() }
            return
        }
        task = stream
    }

    func take() -> Task<Stream, Never>? {
        defer { task = nil }
        return task
    }

    /// The start is over, used or not: a stream not taken is not wanted, nor one made later.
    func close() {
        over = true
        if let stream = take() { Task { await stream.value.close() } }
    }
}

/// The in-game menu's pages beyond the main one.
private enum MenuPage { case main, save, load, disc, cheats, filter }

/// The player, as the Android app's: starts the session at once (following its progress on a
/// loading screen, and asking Continue or Start over when there is an auto save), streams it,
/// frames the picture with its decoration, and overlays a touch controller when there is nothing
/// else to play with. The in-game menu (the ☰ button, Select+Start, Home on a controller or
/// Escape) saves and loads by slot, changes disc, turns cheats on and off, remaps controllers,
/// shows the stats, and quits. However the player is left, the session is stopped (the worker
/// writes its saves first), even one still starting.
struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var phase
    let system: SystemSummary
    let game: Game
    let start: Start
    /// The app's controllers (`RootView`'s): players chosen outside a game hold in it.
    let controller: Controller
    /// Every system, for the Controllers page's choice (`controllerSystems`).
    let systems: [SystemSummary]
    let onExit: () -> Void

    @State private var session: SessionInfo?
    @State private var stream: Stream?
    /// A failure to start, or a lost connection, shown in place of the game.
    @State private var error: String?
    /// What the loading screen follows, which changes several times a second: read only by
    /// `LoadingLayer`, so a change redraws the loading screen and not the whole player.
    @State private var loading = LoadingState()
    @State private var pictureShown = false
    /// The screenshot of the save being continued: the loading screen's background.
    @State private var saveShot: String?
    @State private var chooser = Chooser()
    @State private var startId = newStartId()
    /// Reads the controllers and sends their input, from the player's first moment to its last.
    @State private var input: InputLoop?
    @State private var starting: Task<ReadyStart, Error>?
    /// The stream has connected once: a failure after that is a lost connection.
    @State private var everConnected = false
    @State private var menuOpen = false
    @State private var menuPage = MenuPage.main
    @State private var slots: [SaveSlot]?
    @State private var cheats: [Cheat]?
    @State private var addingCheat = false
    @State private var cheatCode = ""
    @State private var cheatName = ""
    /// On a TV, the focused cheat's delete button has the focus rather than its row.
    @State private var cheatSide = false
    @State private var showTouch = !Self.hasInputDevice
    /// The disc in the tray after a change (a multi-disc game); the session says until then.
    @State private var disc: Int?
    @State private var toast: String?
    /// The stream's quality changed: the notice at the top of the screen, for a moment.
    @State private var quality: WireProtocol.Notice?
    /// The stats overlay's rows (nil while it is off or has no sample yet) and its graph.
    @State private var stats = StatsState()
    @State private var decoration: GameDecoration?
    @State private var gameMenu: GameMenu?
    /// The menu's Controllers: the mappings and controls of the system it shows (the game's, until
    /// another is chosen there), made as the game starts.
    @State private var controllerSettings: ControllerSettingsModel?
    /// The whole frame, stretched to the console's shape (the box it is in): never cropped.
    @State private var video = MetalVideoView(frame: .zero)
    /// How this system's picture is drawn: the user's choice, `SHARP` until it is known.
    @State private var displayFilter = DisplayFilter.fallback

    private static var hasInputDevice: Bool { !GCController.controllers().isEmpty || GCKeyboard.coalesced != nil }

    var body: some View {
        #if os(tvOS)
        // The controllers and the remote belong to the game, read through GameController only:
        // left to tvOS, a controller's B is also Back, which now and then closed the game (and
        // then the app) before the player saw it. The cheat code's text field gives them back.
        // The player is hosted apart, so it is given the environment it reads.
        GameControllers(owned: !addingCheat, content: player
            .environment(model).environment(settings).environment(\.api, model.api)
            .environment(\.colorScheme, .dark).tint(Sov.accent).font(.sov(.body)))
            .ignoresSafeArea()
            .onAppear { inputTrace("player: controllers \(Controller.describeControllers())") }
            .onDisappear(perform: leave)
        #else
        player.onDisappear(perform: leave)
        #endif
    }

    private var player: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Decorated(decoration: decoration, aspect: aspect) {
                // The game's picture is one element, named for the game.
                VideoView(view: video).accessibilityElement().accessibilityLabel(game.title).accessibilityAddTraits(.isImage)
            }
                .ignoresSafeArea()
            LoadingLayer(loading: loading, game: game, system: system, chooser: chooser, error: error,
                         session: session, saveShot: saveShot)
            #if os(iOS)
            if showTouch && !menuOpen && session != nil && error == nil { TouchControls(controller: controller) }
            #endif
            StatsLayer(stats: stats)
            VStack {
                // A TV opens the menu from the remote (Back or Play/Pause) or a controller's Home.
                #if os(iOS)
                HStack {
                    Spacer()
                    Button { menuOpen = true } label: {
                        Image(systemName: "line.3.horizontal").font(.sov(.title2)).padding(12)
                            .background(.black.opacity(0.4), in: Circle())
                    }
                    .foregroundStyle(.white)
                }
                #endif
                Spacer()
                if let toast {
                    // Android's toast: a black chip over the game, as every notice.
                    Text(toast).font(.sov(sized(17, tv: 16))).foregroundStyle(.white)
                        .padding(.horizontal, sized(16)).padding(.vertical, sized(8))
                        .background(Sov.overlay, in: RoundedRectangle(cornerRadius: sized(16), style: .circular)).padding(.bottom, sized(24))
                }
            }
            .padding(onTV(16, tv: 0))
            // Sovereign's player message chip (a glyph before the line, gray-950 at 75% under a
            // 2 pt white/40 edge, two lines at most), but at the very top edge of the screen
            // rather than 12% down, so it stays out of the game.
            if let quality {
                VStack {
                    HStack(spacing: sized(8)) {
                        if let symbol = Self.qualitySymbols[quality.icon] { Image(systemName: symbol).accessibilityHidden(true) }
                        Text(quality.line).lineLimit(2)
                    }
                    .font(platform(.sov(.body), tv: .sov(24))).foregroundStyle(.white)
                    .padding(.horizontal, sized(16)).padding(.vertical, sized(8))
                    .frame(minHeight: sized(40))
                    .background(Color(red: 3 / 255, green: 7 / 255, blue: 18 / 255).opacity(0.75), in: RoundedRectangle(cornerRadius: sized(20), style: .circular))
                    .overlay(RoundedRectangle(cornerRadius: sized(20), style: .circular).strokeBorder(.white.opacity(0.4), lineWidth: sized(2)))
                    .frame(maxWidth: sized(560))
                    Spacer()
                }
                .padding(.top, sized(8)).padding(.horizontal, sized(16))
                .allowsHitTesting(false)
            }
            if menuOpen { menu }
        }
        // The stream's notices are said as they appear, as they are shown: for a moment.
        .announces(quality?.line)
        // A start that failed says why, as its screen does.
        .announces(error)
        .playerChrome()
        #if os(tvOS)
        .onChange(of: menuOpen) { _, open in inputTrace("menu \(open ? "opened" : "closed")") }
        // The remote, through tvOS's commands (GameController does not see it on an Apple TV):
        // Back or Play/Pause opens the menu; in the menu the click pad moves, a click chooses and
        // Back goes back. A controller raises the same commands, but it plays the game and
        // drives the menu by polling, so its commands are dropped here.
        .onExitCommand { remote(.back) }
        .onPlayPauseCommand { remote(menuOpen ? .confirm : .back) }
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
        #endif
        .persistentSystemOverlays(.hidden)
        .task { await begin() }
        .onChange(of: phase) { _, phase in input?.inactive = phase != .active }
        .onChange(of: menuOpen) { _, open in
            input?.suspended = open
            stream?.paused = open
            keepAwake(!open)
            if !open { menuPage = .main }
        }
        .onChange(of: menuPage) { _, page in
            gameMenu?.focus = 0
            cheatSide = false
            Task { await loadPage(page) }
        }
        .onChange(of: gameMenu?.focus) { _, _ in cheatSide = false }
        .onChange(of: settings.stats) { _, on in
            stats.history.clear()
            if !on { stats.rows = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            showTouch = false
            Controller.claimHome(true)
        }
        .onAppear {
            Controller.claimHome(true)
            keepAwake(!menuOpen)
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)) { _ in showTouch = false }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            // The touch controls come back once nothing else is left to play with.
            DispatchQueue.main.async { if !Self.hasInputDevice { showTouch = true } }
        }
        .alert("Add a cheat", isPresented: $addingCheat) {
            TextField("Code (Game Genie, Action Replay, raw)", text: $cheatCode)
                .textInputAutocapitalization(.characters).autocorrectionDisabled().fontDesign(.monospaced)
            TextField("Name (optional)", text: $cheatName)
            Button("Add") { addCheat() }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// The console's shape: 4:3 for a TV console, the screen's own for a handheld.
    private var aspect: CGFloat {
        if handhelds.contains(system.id), let s = session, s.height > 0 { return CGFloat(s.width) / CGFloat(s.height) }
        return 4 / 3
    }

    // MARK: The menu

    private var menu: some View {
        ZStack {
            Sov.dialogScrim.ignoresSafeArea().onTapGesture { if gameMenu?.capture == nil { close() } }
            if let gameMenu {
                let items = gameMenu.items(main: pageItems, close: close)
                #if os(tvOS)
                tvMenu(gameMenu, items)
                #else
                GameMenuView(
                    title: pageTitle, heading: gameMenu.heading, items: items,
                    focus: Binding(get: { gameMenu.focus }, set: { gameMenu.focus = $0 }),
                    diagrams: gameMenu.diagrams(items),
                    prompt: gameMenu.capturePrompt, onCancelCapture: gameMenu.cancelCapture,
                    preview: filterPreview(focus: gameMenu.focus, width: 400))
                    .padding()
                #endif
            }
        }
        .task {
            // Controller navigation: poll about every frame while the menu is open.
            let menu = gameMenu ?? GameMenu(controller: controller)
            menu.flash = { flash($0) }
            menu.liveSystem = system.id
            // Every system with games is offered, as on Android; the one chosen last stays shown
            // when the menu opens again.
            if let controllerSettings, menu.settings !== controllerSettings {
                menu.attach(controllerSettings, systems: controllerSystems(systems, current: system.id))
            }
            menu.open()
            gameMenu = menu
            while !Task.isCancelled {
                menu.poll(main: pageItems, close: close)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    #if os(tvOS)
    /// The menu as SovEmu.Android's TV app draws it: its own panel for each kind of page.
    @ViewBuilder private func tvMenu(_ gameMenu: GameMenu, _ items: [MenuItem]) -> some View {
        switch gameMenu.page {
        case .controllers:
            TVControllerList(menu: gameMenu, items: items)
        case .device:
            TVDevicePage(menu: gameMenu, items: items)
        case .main:
            let style: TVMenuStyle = switch menuPage {
            case .main: .main
            case .save, .load: .slots
            case .disc: .disc
            case .cheats: .cheats
            case .filter: .choice
            }
            TVGameMenu(title: pageTitle, system: system, style: style, items: items, focus: gameMenu.focus,
                       note: tvNote, deleteFocused: cheatSide,
                       preview: filterPreview(focus: gameMenu.focus, width: 424 * dp))
        }
    }

    /// What a page says where its rows would be: loading, or nothing there yet.
    private var tvNote: String? {
        switch menuPage {
        case .save, .load: slots == nil ? "Loading saves…" : nil
        case .cheats: cheats == nil ? "Loading cheats…" : cheats?.isEmpty == true ? "No cheats for this game yet. Add one below." : nil
        default: nil
        }
    }
    #endif

    /// On the display filter page, the paused game drawn with the focused filter (or the one in
    /// use, with the focus on Back), beside the list.
    private func filterPreview(focus: Int, width: CGFloat) -> AnyView? {
        guard menuPage == .filter else { return nil }
        let filters = DisplayFilter.allCases
        let filter = filters.indices.contains(focus) ? filters[focus] : displayFilter
        return AnyView(FilterPreview(source: video, filter: filter, width: width))
    }

    private var pageTitle: String {
        switch menuPage {
        case .main: game.title
        case .save: "Save to a slot"
        case .load: "Load a save"
        case .disc: "Change disc"
        case .cheats: "Cheats"
        case .filter: "Display filter"
        }
    }

    /// Back from a page returns to the main one; from the main one it resumes.
    private func close() {
        if menuPage != .main {
            menuPage = .main
            return
        }
        gameMenu?.markClosed()
        menuOpen = false
    }

    private var discs: Int { session?.discs ?? 1 }
    private var currentDisc: Int { disc ?? session?.disc ?? 1 }

    /// The rows of the page shown: the main page's, or a picker's.
    #if os(tvOS)
    /// An action from the remote: in play, Back opens the menu; in the menu, every action is the
    /// menu's.
    private func remote(_ action: MenuAction) {
        inputTrace("tvOS command: \(action), menu \(menuOpen ? "open" : "closed")")
        // A controller raises these commands too, sometimes before GameController has its press:
        // decide a moment later, when the press (if it was a controller's) has been read.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60)) // Cancelled only with the view: nothing to do.
            remoteNow(action)
        }
    }

    private func remoteNow(_ action: MenuAction) {
        guard !controller.padActive() else {
            inputTrace("tvOS command \(action): a controller's, dropped")
            return
        }
        if !menuOpen {
            inputTrace("tvOS command \(action): the remote's\(action == .back ? ", opens the menu" : "")")
            // A controller's B that closed the menu also raises Back: that copy must not reopen it.
            if action == .back, gameMenu?.isEcho(.back, polled: false) != true { menuOpen = true }
            return
        }
        gameMenu?.act(action, main: pageItems, close: close)
    }
    #endif

    private var pageItems: [MenuItem] {
        switch menuPage {
        case .main: return mainItems
        case .save, .load:
            // A TV says it is loading above the rows, as SovEmu.Android's (and has no Back row:
            // the remote's Back, or B, goes back).
            #if os(tvOS)
            let back: [MenuItem] = []
            guard let slots else { return [] }
            #else
            let back = [MenuItem(id: "back", title: "Back", action: { menuPage = .main })]
            guard let slots else { return [MenuItem(id: "loading", title: "Loading saves…", action: {}, enabled: false)] }
            #endif
            let saving = menuPage == .save
            let now = Int64(Date().timeIntervalSince1970)
            let rows = slotRows(slots, saving ? saveSlots : [autoSlot] + saveSlots, emptyEnabled: saving)
            return rows.map { row in
                MenuItem(
                    id: "slot\(row.slot)", title: row.label,
                    detail: row.save.map { "Saved " + formatAgo(Int64($0.savedAt), now: now) } ?? "Empty",
                    action: { saving ? save(to: row.slot) : load(from: row.slot) },
                    image: row.save?.screenshotUrl ?? "", imageAspect: row.save?.screenshotAspect, enabled: row.enabled)
            } + back
        case .disc:
            #if os(tvOS)
            let back: [MenuItem] = []
            #else
            let back = [MenuItem(id: "back", title: "Back", action: { menuPage = .main })]
            #endif
            return (1...max(1, discs)).map { n in
                MenuItem(id: "disc\(n)", title: n == currentDisc ? "Disc \(n) · in the console" : "Disc \(n)",
                         action: { change(disc: n) }, icon: "opticaldisc")
            } + back
        case .filter:
            #if os(tvOS)
            let back: [MenuItem] = []
            #else
            let back = [MenuItem(id: "back", title: "Back", action: { menuPage = .main })]
            #endif
            return DisplayFilter.allCases.map { filter in
                MenuItem(id: "filter\(filter.rawValue)", title: filter.label, action: { choose(filter) },
                         checked: filter == displayFilter)
            } + back
        case .cheats:
            #if os(tvOS)
            return tvCheatItems
            #else
            guard let cheats else { return [MenuItem(id: "loading", title: "Loading cheats…", action: {}, enabled: false)] }
            var rows = cheats.map { cheat in
                MenuItem(
                    id: "cheat\(cheat.id)", title: cheat.description.isEmpty ? cheat.code : cheat.description,
                    detail: (cheat.description.isEmpty ? "" : cheat.code + "  ") + (cheat.enabled ? "On" : "Off"),
                    action: { toggle(cheat) },
                    adjust: { _ in toggle(cheat) },
                    onDelete: { delete(cheat) })
            }
            if cheats.isEmpty { rows.append(MenuItem(id: "none", title: "No cheats for this game yet.", action: {}, enabled: false)) }
            rows.append(MenuItem(id: "add", title: "Add a cheat…") {
                cheatCode = ""
                cheatName = ""
                addingCheat = true
            })
            rows.append(MenuItem(id: "back", title: "Back", action: { menuPage = .main }))
            return rows
            #endif
        }
    }

    #if os(tvOS)
    /// The cheats on a TV, as SovEmu.Android's page: each turns on or off with a click, and right
    /// moves to its delete button (left back); then adding one. Loading and an empty list are
    /// said above the rows (`tvNote`).
    private var tvCheatItems: [MenuItem] {
        guard let cheats else { return [] }
        let rows = cheats.map { cheat in
            MenuItem(
                id: "cheat\(cheat.id)", title: cheat.description.isEmpty ? cheat.code : cheat.description,
                detail: cheat.description.isEmpty ? nil : cheat.code,
                action: { cheatSide ? delete(cheat) : toggle(cheat) },
                adjust: { cheatSide = $0 > 0 },
                isOn: cheat.enabled)
        }
        return rows + [MenuItem(id: "add", title: "Add cheat") {
            cheatCode = ""
            cheatName = ""
            addingCheat = true
        }]
    }
    #endif

    private var mainItems: [MenuItem] {
        // The icons are SovEmu.Android's (Lucide's Play, Check, History, Disc3, Sparkles, Gamepad2,
        // Activity, LogOut), which the TV draws.
        var rows = [
            MenuItem(id: "resume", title: "Resume", action: { close() }, icon: "play"),
            MenuItem(id: "save", title: "Save state", action: { menuPage = .save }, icon: "checkmark"),
            MenuItem(id: "load", title: "Load state", action: { menuPage = .load }, icon: "clock.arrow.circlepath"),
        ]
        if discs > 1 {
            #if os(tvOS)
            rows.append(MenuItem(id: "disc", title: "Change disc · disc \(currentDisc) of \(discs)",
                                 action: { menuPage = .disc }, icon: "opticaldisc"))
            #else
            rows.append(MenuItem(id: "disc", title: "Change disc", detail: "Disc \(currentDisc) of \(discs)",
                                 action: { menuPage = .disc }, icon: "opticaldisc"))
            #endif
        }
        rows += [
            MenuItem(id: "cheats", title: "Cheats", action: { menuPage = .cheats }, icon: "sparkles"),
            displayFilterItem,
            MenuItem(id: "controllers", title: "Controllers", detail: platform("Players and buttons", tv: nil),
                     action: { gameMenu?.showControllers() }, icon: "gamecontroller"),
            MenuItem(id: "stats", title: settings.stats ? "Hide stats" : "Show stats", detail: statsWarning,
                     action: { settings.stats.toggle() }, icon: "waveform.path.ecg"),
        ]
        // A TV has no touch controls to show.
        #if os(iOS)
        rows.append(MenuItem(id: "touch", title: showTouch ? "Hide touch controls" : "Show touch controls") {
            showTouch.toggle()
            close()
        })
        #endif
        rows.append(MenuItem(id: "quit", title: "Quit game", action: { onExit() }, icon: "rectangle.portrait.and.arrow.right"))
        return rows
    }

    /// The main page's row for the display filter, saying which is in force (on a TV in its
    /// title, as the disc's).
    private var displayFilterItem: MenuItem {
        #if os(tvOS)
        MenuItem(id: "filter", title: "Display filter · \(displayFilter.label)", action: { menuPage = .filter }, icon: "tv")
        #else
        MenuItem(id: "filter", title: "Display filter", detail: displayFilter.label, action: { menuPage = .filter }, icon: "tv")
        #endif
    }

    /// Draws the system's picture with `filter` from the next frame (and the one on screen, at
    /// once), goes back to the menu (never straight into the game), and keeps the choice for the
    /// system on the server, for every client.
    private func choose(_ filter: DisplayFilter) {
        apply(filter)
        menuPage = .main
        guard let api = model.api else { return }
        let systemId = system.id
        Task {
            do {
                try await api.setDisplayFilter(system: systemId, filter: filter)
            } catch {
                flash("Could not keep the display filter: \(error.localizedDescription)")
            }
        }
    }

    private func apply(_ filter: DisplayFilter) {
        displayFilter = filter
        video.filter = filter
    }

    private func loadPage(_ page: MenuPage) async {
        guard let api = model.api else { return }
        switch page {
        case .save, .load:
            slots = nil
            slots = (try? await api.saves(gameId: game.id)) ?? []
        case .cheats:
            cheats = nil
            do {
                cheats = try await api.cheats(gameId: game.id)
            } catch {
                cheats = []
                flash("Could not load cheats: \(error.localizedDescription)")
            }
        default: break
        }
    }

    private func save(to slot: Int) {
        run("Saved to slot \(slot)", failed: "Save failed") { try await $0.saveState(sessionId: $1, slot: slot) }
    }

    private func load(from slot: Int) {
        let name = slot == autoSlot ? "the auto save" : "slot \(slot)"
        run("Loaded \(name)", failed: "Load failed") { try await $0.loadState(sessionId: $1, slot: slot) }
    }

    private func change(disc n: Int) {
        run("Disc \(n) is in", failed: "Could not change disc") { api, id in
            try await api.setDisc(sessionId: id, disc: n)
            await MainActor.run { disc = n }
        }
    }

    /// Runs a session action, says how it went, and resumes the game.
    private func run(_ done: String, failed: String, _ action: @escaping (SovEmuAPI, String) async throws -> Void) {
        guard let api = model.api, let session else { return }
        Task {
            do {
                try await action(api, session.id)
                flash(done)
            } catch {
                flash("\(failed): \(error.localizedDescription)")
            }
            menuPage = .main
            close()
        }
    }

    private func toggle(_ cheat: Cheat) {
        changeCheats { try await $0.setCheatEnabled(gameId: game.id, cheatId: cheat.id, enabled: !cheat.enabled) }
    }

    private func delete(_ cheat: Cheat) {
        changeCheats { api in
            try await api.deleteCheat(gameId: game.id, cheatId: cheat.id)
            return try await api.cheats(gameId: game.id)
        }
    }

    private func addCheat() {
        // Codes are upper case; the keyboard capitalises as it types, and this catches the rest.
        let code = cheatCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let name = cheatName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        changeCheats { try await $0.addCheat(gameId: game.id, code: code, description: name) }
    }

    /// A change to the game's cheats (a running session applies it at once), then the list as it is.
    private func changeCheats(_ change: @escaping (SovEmuAPI) async throws -> [Cheat]) {
        guard let api = model.api else { return }
        Task {
            do {
                cheats = try await change(api)
            } catch {
                flash(error.localizedDescription)
            }
        }
    }

    // MARK: Starting and leaving

    /// After a save or reset on the menu's Controllers page (whichever system it shows): reads
    /// this game's mappings again, which the controllers then play with, as SovEmu.Android's
    /// `readMappings`. Without an answer the mappings in use stay.
    @MainActor private static func readMappings(controller: Controller, system: String, api: SovEmuAPI) {
        Task { @MainActor in
            if let now = try? await Mappings.fetch(system: system, with: api) { controller.mappings = now }
        }
    }

    /// Starts the session and keeps it connected. Leaving at any point (the view's task
    /// cancelled) ends it: nothing is made after that, and a stream already made is closed.
    private func begin() async {
        guard let api = model.api else { return }
        // The controllers are read from now: Select+Start or Home opens the menu while the game
        // loads, as the ☰ button and the remote's Back do.
        let loop = InputLoop(controller: controller)
        loop.onMenu = {
            inputTrace("input: menu asked, menu \(menuOpen ? "open" : "closed")")
            // The press that just closed the menu (Escape, Home) must not reopen it.
            if !menuOpen && Date().timeIntervalSince(gameMenu?.closedAt ?? .distantPast) > 0.3 { menuOpen = true }
        }
        loop.suspended = menuOpen
        loop.inactive = phase != .active
        controller.analogSticks = system.needsGpu
        loop.start()
        input = loop
        // Started at once: the question, the mappings and the decoration come meanwhile. A save
        // chosen before the player opened is loaded by the start itself (`slot`), as the web's;
        // one chosen on the loading screen, once the start is under way, by `loadState`. The
        // start is followed four times a second to the session, in a task of its own rather than
        // the view's: a start left before it is ready is followed to it, so `leave` can stop it.
        // Its first answer's ICE servers build the connection while the game loads.
        let id = startId
        let gameId = game.id
        let chosenSlot: Int? = if case .fromSlot(let slot) = start { slot } else { nil }
        let tracker = loading
        let first = FirstStream()
        let build = streamBuilder(api: api)
        let task = Task {
            try await StartFollower.follow(
                begin: { try await api.beginSession(gameId: gameId, startId: id, slot: chosenSlot) },
                progress: { try await api.startProgress(startId: id, iceServers: $0) },
                onIceServers: { first.made(build($0)) },
                onStatus: { tracker.start.progressed($0) })
        }
        starting = task
        Task { decoration = try? await api.decoration(gameId: gameId) }
        // The system's display filter, before the first frame as a rule; without an answer the
        // picture stays sharp, the default, which is all a failure here costs.
        let systemId = system.id
        Task { if let filters = try? await api.displayFilters() { apply(filters.filter(for: systemId)) } }
        async let mappings = try? Mappings.fetch(system: system.id, with: api)
        // The menu's Controllers, on this game's system from the start, so the page opens with
        // its controls loaded (SovEmu.Android's `PlayerViewModel.controllerSettings`).
        let settingsModel = ControllerSettingsModel(service: api) { [controller, system] in
            Self.readMappings(controller: controller, system: system.id, api: api)
        }
        controllerSettings = settingsModel
        Task { await settingsModel.select(system.id) }
        do {
            var how = start
            // Nil when not asked for: a missing list only leaves the loading screen without the
            // save's screenshot, and asking treats it as no auto save.
            var saves: [SaveSlot]?
            if how == .ask {
                saves = try? await api.saves(gameId: game.id)
                how = (saves ?? []).contains { $0.slot == autoSlot } ? await chooser.ask() : .new
            }
            if case .fromSlot(let slot) = how { showSaveShot(slot: slot, saves: saves, api: api) }
            // The mappings in force on this system (and on every system, for remapping); a
            // model without one, or no answer, uses the built-in defaults.
            controller.mappings = await mappings ?? Mappings(system: system.id)
            let ready = try await task.value
            let started = ready.session
            try Task.checkCancellation()
            if case .fromSlot(let slot) = how, slot != chosenSlot {
                do {
                    try await api.loadState(sessionId: started.id, slot: slot)
                } catch {
                    flash("Could not load: \(error.localizedDescription)")
                }
            }
            session = started
            loading.start.sessionReady()
            // Every connection to the game, reconnects included, with the start's ICE servers.
            await keepConnected(sessionId: started.id, first: first.take()) { build(ready.iceServers) }
        } catch is CancellationError {
        } catch {
            self.error = "Could not start: \(error.localizedDescription)"
        }
        first.close()
    }

    /// Makes a stream with the start's ICE servers, on another thread (its peer connection takes
    /// a moment): what it needs from the main thread is read here.
    private func streamBuilder(api: SovEmuAPI) -> ([IceServer]) -> Task<Stream, Never> {
        let capabilities = DeviceCapabilities.document()
        let clientName = ClientEvents.clientName
        let view = video
        return { iceServers in
            Task.detached {
                Stream(api: api, iceServers: iceServers, videoView: view, capabilities: capabilities, clientName: clientName)
            }
        }
    }

    /// What happens to a connection, for `ReconnectWatch`.
    private enum LinkEvent {
        case state(PeerState)
        case offerFailed
        case tick
    }

    /// Connects to the session and keeps it connected: a connection that fails, stays
    /// disconnected for 5 s or never connects within 15 s is replaced, up to 3 times
    /// (`ReconnectWatch`, as the web's and SovEmu.Android's), then the game says it could not
    /// connect. Returns once it has given up, or when cancelled (the player left), with every
    /// stream it used closed.
    private func keepConnected(sessionId: String, first: Task<Stream, Never>?, build: () -> Task<Stream, Never>) async {
        var watch = ReconnectWatch(nowMs: uptimeMs())
        var pending = first ?? build()
        var attempt = 0
        while true {
            let s = await pending.value
            guard !Task.isCancelled else {
                s.close()
                return
            }
            let (events, sink) = AsyncStream.makeStream(of: LinkEvent.self)
            wire(s, sessionId: sessionId, events: sink)
            // Its check, its wait for a picture and its stalls are counted afresh, as the web's.
            loading.start.connecting(attempt: attempt)
            var clock = SessionClock(nowMs: uptimeMs())
            stream = s
            s.paused = menuOpen
            input?.attach(s.input)
            let connecting = Task {
                do {
                    try await s.connect(sessionId: sessionId)
                } catch is CancellationError {
                } catch {
                    ClientEvents.report(everConnected ? .connectionLost : .connectionFailed,
                                        "offer: \(error.localizedDescription)", sessionId: sessionId)
                    sink.yield(.offerFailed)
                }
            }
            // The session clock: one tick a second for this connection.
            let ticker = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1)) // Cancelled with the connection: it ends.
                    sink.yield(.tick)
                }
            }
            var verdict = ReconnectWatch.Verdict.keep
            // Ends when the player leaves (the task cancelled), or once the watch says.
            for await event in events {
                switch event {
                case .state(let state): verdict = watch.state(state, nowMs: uptimeMs())
                case .offerFailed: verdict = watch.offerFailed(nowMs: uptimeMs())
                case .tick:
                    let now = uptimeMs()
                    verdict = watch.tick(nowMs: now)
                    tick(&clock, s, nowMs: now, sessionId: sessionId)
                }
                if verdict != .keep { break }
            }
            ticker.cancel()
            connecting.cancel()
            sink.finish()
            input?.attach(nil)
            s.close()
            guard !Task.isCancelled else { return }
            if case .reconnect(let n) = verdict {
                attempt = n
                if pictureShown { flash("Reconnecting…") }
                pending = build()
                continue
            }
            if pictureShown {
                error = "Lost the connection to the game"
            } else {
                loading.start.gaveUp()
            }
            return
        }
    }

    /// The stream's callbacks, on the main thread; its states go to `events`.
    private func wire(_ s: Stream, sessionId: String, events: AsyncStream<LinkEvent>.Continuation) {
        s.onQuality = { showQuality($0) }
        s.onFirstFrame = {
            pictureShown = true
            loading.start.shown()
        }
        s.onLink = { loading.start.linked($0) }
        s.onLoading = { loading.start.loaded($0) }
        // Weak: the stream keeps this closure, and a strong `s` in it kept every stream alive.
        s.onStats = { [weak s] stats, reading in
            guard let s, settings.stats else { return }
            self.stats.rows = WireProtocol.overlayRows(stats, reading: reading, pipeline: s.pipeline, link: s.link)
            guard reading.hasVideo else { return }
            self.stats.history.add(measured: stats.inputToFrameMs.map(Double.init), estimated: stats.estimateMs)
        }
        // Connected once the peer connection is and both channels are open (`PeerState.game`).
        s.onState = { state in
            if state == .connected { everConnected = true }
            if state == .failed || state == .disconnected {
                let kind: ClientEventKind = everConnected ? .connectionLost : .connectionFailed
                ClientEvents.report(kind, "WebRTC \(state == .failed ? "failed" : "disconnected")", sessionId: sessionId)
            }
            events.yield(.state(state))
        }
    }

    /// The screenshot of the save the game continues from, behind the loading screen: the auto
    /// save's comes with the game; another slot's from the list, fetched if it was not already.
    private func showSaveShot(slot: Int, saves: [SaveSlot]?, api: SovEmuAPI) {
        if slot == autoSlot, let shot = game.autoSave?.screenshotUrl {
            saveShot = shot
            return
        }
        if let saves {
            saveShot = saves.first { $0.slot == slot }?.screenshotUrl
            return
        }
        let gameId = game.id
        // Without the list the screen falls back to the game's own picture: nothing to report.
        Task { saveShot = (try? await api.saves(gameId: gameId))?.first { $0.slot == slot }?.screenshotUrl }
    }

    /// The session clock's tick for the connection `s`: the stats sampled for the worker (and
    /// the overlay), the loading screen's count of the wait for a picture, and a picture that
    /// stops while playing (not paused in the menu) reported once it has been still for
    /// `SessionClock.stallMs`. Before the first picture, the game is still starting.
    private func tick(_ clock: inout SessionClock, _ s: Stream, nowMs: Int64, sessionId: String) {
        s.sampleStats()
        let t = clock.tick(nowMs: nowMs, frames: s.frames, playing: everConnected && pictureShown && !menuOpen)
        loading.start.waited(t.elapsedMs)
        if t.stalled {
            ClientEvents.report(.streamStalled, "no new picture for \(SessionClock.stallMs / 1000) s", sessionId: sessionId)
        }
    }

    /// Leaving, however it happens: the stream closes and the session stops once it has started
    /// (if it does), so its worker writes the saves and exits.
    private func leave() {
        Controller.claimHome(false)
        keepAwake(false)
        input?.stop()
        stream?.close()
        controller.clear()
        guard let api = model.api, let starting else { return }
        Task.detached {
            if let ready = try? await starting.value { try? await api.stopSession(ready.session.id) }
        }
    }

    /// The screen stays awake only while a game plays: not in its menu (the game paused), and
    /// never in the app's menus, so the system's own screensaver and sleep take over there.
    private func keepAwake(_ on: Bool) {
        UIApplication.shared.isIdleTimerDisabled = on
    }

    // MARK: Notices

    /// The system's nearest symbols to the notice's glyphs (Sovereign.Design's own `wifi-alert`
    /// and `wifi-up` are not system symbols); a name not here draws none.
    private static let qualitySymbols = ["wifi-alert": "wifi.exclamationmark", "wifi-up": "wifi", "gauge": "speedometer"]

    /// Shown for Sovereign's 5 s.
    private func showQuality(_ notice: WireProtocol.Notice) {
        quality = notice
        Task {
            try? await Task.sleep(for: .seconds(5))
            if quality == notice { quality = nil }
        }
    }

    private func flash(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(2))
            if toast == text { toast = nil }
        }
    }
}

/// The game's picture, `aspect` wide for its height, centred, and framed by its `decoration`
/// when it has one and the screen is wider than the picture: the artwork fitted to the screen,
/// the picture (its shape kept) in the artwork's window, the artwork drawn over its edges.
struct Decorated<Picture: View>: View {
    let decoration: GameDecoration?
    let aspect: CGFloat
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        GeometryReader { geo in
            let screen = geo.size.height > 0 ? geo.size.width / geo.size.height : aspect
            Group {
                if let d = decoration, shouldFrame(screenAspect: screen, pictureAspect: aspect) {
                    GeometryReader { box in
                        // The window, in this box's points: the image is scaled to exactly this box.
                        let sx = box.size.width / CGFloat(max(1, d.width))
                        let sy = box.size.height / CGFloat(max(1, d.height))
                        ZStack {
                            picture()
                                .aspectRatio(aspect, contentMode: .fit)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.leading, sx * CGFloat(d.left)).padding(.trailing, sx * CGFloat(d.right))
                                .padding(.top, sy * CGFloat(d.top)).padding(.bottom, sy * CGFloat(d.bottom))
                            RemoteImage(path: d.url, contentMode: .fill).allowsHitTesting(false)
                        }
                    }
                    .aspectRatio(d.aspect, contentMode: .fit)
                } else {
                    picture().aspectRatio(aspect, contentMode: .fit)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// The loading screen, when there is one to show: it alone reads `LoadingState`.
private struct LoadingLayer: View {
    let loading: LoadingState
    let game: Game
    let system: SystemSummary
    let chooser: Chooser
    let error: String?
    let session: SessionInfo?
    let saveShot: String?

    var body: some View {
        if let screen = loading.start.screen(title: game.title, error: error)
            ?? (chooser.asking ? StartScreen(label: "") : nil) {
            Splash(game: game, system: system, screen: screen, chooser: chooser,
                   background: loadingBackground(saveShot: saveShot, image: game.image, boxArt: game.cover ?? game.thumb),
                   status: session.map { loadingStatus(core: $0.core, width: $0.width, height: $0.height, fps: $0.fps) } ?? "",
                   network: LinkLabels.networkLabel(loading.start.link?.path ?? ""))
        }
    }
}

/// The stats overlay, while there are rows: it alone reads `StatsState`.
private struct StatsLayer: View {
    let stats: StatsState

    var body: some View {
        if let rows = stats.rows {
            StatsOverlay(rows: rows, history: stats.history)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(sized(16, tv: 12))
                .allowsHitTesting(false)
        }
    }
}

/// While the game loads, as the other clients' loading screen (#243, SovEmu.Web's
/// `LoadingScreen.tsx`, SovEmu.Android's `Splash`): a darkened picture behind, full bleed (the save
/// being continued, the game, its box blurred, or the system's colour), the bar dead centre with
/// what the start is doing, where the player is in a chip top right, the game bottom left, and a
/// spinner bottom right, which a failure replaces with the alert. Continue / Start over, when
/// asked, takes the bar's place.
private struct Splash: View {
    let game: Game
    let system: SystemSummary
    let screen: StartScreen
    let chooser: Chooser
    let background: LoadingBackground?
    /// `FCEUmm · 256×224 @ 60.10 fps`, once the emulator is up.
    let status: String
    /// `Home network` or `Remote`, once the worker has checked the connection.
    let network: String?

    /// A start that failed (or a lost connection): it has a line to say and no bar.
    private var failed: Bool { screen.fraction == nil && !screen.label.isEmpty }

    var body: some View {
        ZStack {
            backdrop.ignoresSafeArea()
            if chooser.asking {
                HStack(spacing: sized(8)) {
                    #if os(tvOS)
                    Button("Continue") { chooser.choose(.continue) }.buttonStyle(TVMenuButtonStyle(symbol: "play.fill"))
                    Button("Start over") { chooser.choose(.new) }
                        .buttonStyle(TVMenuButtonStyle(variant: .outline, symbol: "arrow.counterclockwise"))
                    #else
                    Button { chooser.choose(.continue) } label: { Label("Continue", systemImage: "play.fill") }.buttonStyle(.sov())
                    Button { chooser.choose(.new) } label: { Label("Start over", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(.sov(.outline))
                    #endif
                }
                .padding(24)
            } else {
                progress.padding(.horizontal, 24)
            }
            // A TV keeps to its safe area, about 5% in from each edge, as Android TV's; a phone a
            // margin.
            Group {
                if let network {
                    Text(network).font(.sov(sized(14), .semibold)).foregroundStyle(Sov.slate100)
                        .padding(.horizontal, sized(16)).padding(.vertical, sized(6))
                        .background(Sov.badge, in: Capsule())
                        .overlay(Capsule().strokeBorder(Sov.hairline, lineWidth: sized(1)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                HStack(alignment: .bottom, spacing: sized(24)) {
                    VStack(alignment: .leading, spacing: sized(8)) {
                        #if os(tvOS)
                        TVMenuBadge(short: system.short, colour: system.accent, large: true)
                        #else
                        SystemBadge(short: system.short, colour: system.accent)
                        #endif
                        Text(game.title).font(.sov(sized(32), .black)).foregroundStyle(.white).lineLimit(1)
                        if !status.isEmpty {
                            // Android's stream line: quiet, under what the start is saying.
                            Text(status).font(.sov(sized(13))).monospacedDigit().foregroundStyle(Sov.slate500)
                        }
                    }
                    Spacer(minLength: 0)
                    if failed {
                        Image(systemName: "exclamationmark.circle").accessibilityHidden(true).font(.sov(sized(36, tv: 40))).foregroundStyle(Sov.red300)
                    } else {
                        ProgressView().controlSize(.large).tint(.white.opacity(0.8))
                            .frame(width: sized(36, tv: 40), height: sized(36, tv: 40))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(.horizontal, platform(24, tv: 96)).padding(.vertical, platform(24, tv: 54))
        }
        .ignoresSafeArea()
    }

    /// The picture, then Android's scrim (`SCRIM_SHADE`): black at 55%, deepening over the top and
    /// bottom 40% to about 80% at the edges, where the text and the spinner sit.
    private var backdrop: some View {
        ZStack {
            Sov.surface
            if let background {
                RemoteImage(path: background.url, pixelated: background.pixelated)
                    .blur(radius: background.blurred ? 24 : 0)
                    .scaleEffect(background.blurred ? 1.1 : 1)
            } else {
                tile(system.accent, mix: 0.25)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.7975), location: 0),
                                   .init(color: .black.opacity(0.55), location: 0.4),
                                   .init(color: .black.opacity(0.55), location: 0.6),
                                   .init(color: .black.opacity(0.7975), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipped()
    }

    /// The bar, what the start is doing, its detail and how to reach the menu, dead centre.
    private var progress: some View {
        VStack(spacing: sized(12)) {
            if let fraction = screen.fraction {
                #if os(tvOS)
                // Android's bar: 6 dp on a faint track (tvOS's linear style is a thin line).
                GeometryReader { bar in
                    Capsule().fill(.white.opacity(0.15))
                        .overlay(alignment: .leading) {
                            Capsule().fill(Sov.accent).frame(width: bar.size.width * min(1, max(0, fraction)))
                        }
                }
                .frame(width: sized(400), height: sized(6))
                .animation(.easeOut(duration: 0.25), value: fraction)
                #else
                ProgressView(value: fraction).progressViewStyle(.linear).tint(Sov.accent).frame(maxWidth: 400)
                    .animation(.easeOut(duration: 0.25), value: fraction)
                #endif
            }
            Text(screen.label).font(.sov(sized(20), .semibold))
                .foregroundStyle(failed ? Sov.red300 : Sov.slate100).multilineTextAlignment(.center)
            if !screen.detail.isEmpty {
                Text(screen.detail).font(.sov(sized(16))).monospacedDigit().foregroundStyle(Sov.slate300)
                    .multilineTextAlignment(.center)
            }
            Text(loadingHint).font(.sov(sized(13))).foregroundStyle(Sov.slate400)
        }
        .frame(maxWidth: sized(560, tv: 560))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Latency and stream health over the game, as the other clients': its rows in two columns
/// above a graph of the last minute's latency. It never takes a touch.
private struct StatsOverlay: View {
    let rows: [(label: String, value: String)]
    let history: LatencyHistory

    var body: some View {
        let half = (rows.count + 1) / 2
        VStack(alignment: .leading, spacing: sized(8, tv: 6)) {
            HStack(alignment: .top, spacing: sized(20, tv: 14)) {
                column(Array(rows.prefix(half)))
                column(Array(rows.dropFirst(half)))
            }
            LatencyGraph(history: history).frame(height: sized(64, tv: 48))
            Text(statsWarning).font(.sov(sized(10, tv: 9))).foregroundStyle(Sov.slate400)
        }
        .padding(.horizontal, sized(12, tv: 8)).padding(.vertical, sized(8, tv: 6))
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: sized(8), style: .circular))
        .fixedSize(horizontal: true, vertical: false)
    }

    /// The colour of each graphed value's line, by its row's label.
    private static let graphKey = ["Measured button→frame": Sov.accent, "Estimated button→pixel": Sov.slate400]

    private func column(_ rows: [(label: String, value: String)]) -> some View {
        HStack(alignment: .top, spacing: sized(12, tv: 8)) {
            VStack(alignment: .leading, spacing: sized(1, tv: 2)) { ForEach(rows, id: \.label) { Text($0.label).foregroundStyle(Sov.slate400) } }
            VStack(alignment: .trailing, spacing: sized(1, tv: 2)) {
                ForEach(rows, id: \.label) { row in
                    // The graph's key: a jewel in its line's colour beside each value it draws.
                    HStack(spacing: sized(4)) {
                        if let colour = Self.graphKey[row.label] {
                            Circle().fill(colour).frame(width: sized(6), height: sized(6))
                        }
                        Text(row.value).foregroundStyle(.white)
                    }
                }
            }
        }
        .font(.system(size: sized(12, tv: 10), design: .monospaced))
    }
}

/// The last minute of "Measured button→frame" (solid, accent) and "Estimated button→pixel"
/// (thin, muted), from 0 to the history's scale, with its gridlines and the latest measurement
/// at the right.
private struct LatencyGraph: View {
    let history: LatencyHistory

    var body: some View {
        Canvas { context, size in
            let top = history.scaleMaxMs()
            let latest = history.latestMeasured.map { Text("\(Int($0.rounded())) ms").font(.system(size: sized(10), weight: .semibold, design: .monospaced))
                .foregroundStyle(Sov.accent) }
            let latestWidth: CGFloat = latest == nil ? 0 : sized(44)
            let right = size.width - latestWidth - 4
            func y(_ ms: Double) -> CGFloat { size.height * (1 - ms / top) }
            for ms in [top, top / 2] {
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(ms))); $0.addLine(to: CGPoint(x: right, y: y(ms))) },
                               with: .color(Sov.edge), lineWidth: sized(1))
                context.draw(Text("\(Int(ms.rounded()))").font(.system(size: sized(9), design: .monospaced)).foregroundStyle(Sov.slate500),
                             at: CGPoint(x: 0, y: y(ms)), anchor: .topLeading)
            }
            let step = right / CGFloat(history.capacity - 1)
            // Newest at the right edge; a minute's worth fills the width.
            let first = history.capacity - history.size
            func trace(_ value: (Int) -> Double) -> Path {
                var path = Path()
                var pen = false
                for i in 0..<history.size {
                    let v = value(i)
                    guard !v.isNaN else {
                        pen = false
                        continue
                    }
                    let point = CGPoint(x: CGFloat(first + i) * step, y: y(v))
                    if pen { path.addLine(to: point) } else { path.move(to: point) }
                    pen = true
                }
                return path
            }
            context.stroke(trace(history.estimated), with: .color(Sov.slate400), lineWidth: sized(1))
            context.stroke(trace(history.measured), with: .color(Sov.accent), lineWidth: sized(2))
            if let latest, let v = history.latestMeasured {
                context.draw(latest, at: CGPoint(x: size.width, y: min(max(y(v), 6), size.height - 6)), anchor: .trailing)
            }
        }
    }
}

#if os(iOS)
/// The on-screen pad, drawn and touched by `TouchControlsView`.
struct TouchControls: UIViewRepresentable {
    let controller: Controller

    func makeUIView(context: Context) -> TouchControlsView { TouchControlsView(controller: controller) }
    func updateUIView(_ view: TouchControlsView, context: Context) {}
    static func dismantleUIView(_ view: TouchControlsView, coordinator: ()) { view.releaseAll() }
}
#endif

// The TV's Account screen, which the dock's account entry opens: a header with the title and two
// tabs, Profile (who is signed in, with Change user or server and Sign out, beside a panel of
// facts about the account and this device) and Settings (music, the controllers and each
// system's display filter). As SovEmu.Android's TV `AccountScreen` and SovEmu.Web's
// `routes/account.tsx`; the words are SovEmuKit's `AccountFacts`. Sizes are Android's dp at 1.5
// points each (`dp`), or points on the 1920-point screen where already worked out.
import SovEmuKit
import SwiftUI

/// The Account screen's tabs.
enum AccountTab: Hashable, CaseIterable {
    case profile, settings

    var label: String {
        switch self {
        case .profile: "Profile"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .profile: "person.crop.circle"
        case .settings: "slider.horizontal.3"
        }
    }
}

/// What can hold the focus on the Account screen.
private enum AccountFocus: Hashable {
    case tab(AccountTab)
    case changeUser, signOut
    case music, musicVolume, controllers, displayFilters, connectionTest
    /// Either side of Music volume, focusable only while it has the focus: see `volumeEdge`.
    case volumeLeft, volumeRight
}

struct TVAccountView: View {
    @Environment(AppModel.self) private var model
    @Environment(TVSession.self) private var session
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.api) private var api
    @Environment(\.controller) private var controller
    @Environment(\.brandLine) private var brandLine
    @State private var tab = AccountTab.profile
    @State private var load = AccountLoad.loading
    @State private var controllersOpen = false
    @State private var displayFiltersOpen = false
    @State private var connectionTestOpen = false
    @FocusState private var focus: AccountFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // The pane in the middle of what is left below the header, on both tabs.
            pane
                .padding(.vertical, 24 * dp)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 32 * dp)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        // Selecting a tab is moving onto it, as tvOS's own tab bars do.
        .onChange(of: focus) { _, now in
            if case .tab(let chosen) = now { tab = chosen }
            // Left or right from Music volume landed on one of its edges: a step, and back.
            if now == .volumeLeft || now == .volumeRight {
                settings.musicVolume = MusicVolume.step(settings.musicVolume, now == .volumeLeft ? -1 : 1)
                focus = .musicVolume
            }
        }
        // Read again on each visit: games played and saves change with every game.
        .task(id: api?.baseURL) { await read() }
        .task {
            // Arriving from the dock, the focus is still on its entry: put it on the selected tab,
            // as the other sections move it into their pages.
            try? await Task.sleep(for: .milliseconds(150))
            if focus == nil { focus = .tab(tab) }
        }
    }

    private func read() async {
        guard let api else {
            load = .failed
            return
        }
        load = .loading
        do {
            load = .loaded(try await api.account())
        } catch is CancellationError {
            // The screen went away: nothing to show.
        } catch {
            load = .failed
        }
    }

    // MARK: - The header

    /// The title on the wordmark's line with the tabs beside it, as SovEmu.Android's. The header is
    /// a focus section the page's width that hands the focus to the selected tab, so Up from
    /// anywhere in a pane (the Settings panel sits right of the tabs) lands on it, never on
    /// whichever tab is nearer.
    private var header: some View {
        HStack(spacing: 24 * dp) {
            Text("Account").font(TVType.screenTitle).foregroundStyle(.white)
            // The tabs are chips, the shown one in the accent, as on Android (SovEmu.Android#186).
            TVChipStrip {
                ForEach(AccountTab.allCases, id: \.self) { item in
                    TVChip(title: item.label, symbol: item.symbol, on: tab == item) { tab = item }
                        // Its own width: the header's row would otherwise squeeze the labels to an
                        // ellipsis.
                        .fixedSize()
                        .focused($focus, equals: .tab(item))
                }
            }
        }
        .onBrandLine(brandLine, leading: 32 * dp, fallback: 40 * dp)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
        .defaultFocus($focus, .tab(tab))
    }

    // MARK: - The panes

    @ViewBuilder private var pane: some View {
        switch tab {
        case .profile:
            profile
                .focusSection()
                .defaultFocus($focus, .changeUser)
        case .settings:
            settingsPane
                .focusSection()
                .defaultFocus($focus, .music)
        }
    }

    // MARK: Profile

    private var profile: some View {
        HStack(alignment: .center, spacing: 48) {
            identity
            TimelineView(.periodic(from: .now, by: 60)) { context in
                facts(AccountFacts(load, now: context.date))
            }
        }
    }

    /// The avatar, the name and the role, then the account's two buttons. No panel: the facts
    /// beside it are the screen's one.
    private var identity: some View {
        let user = library.user
        let loaded: AccountInfo? = if case .loaded(let info) = load { info } else { nil }
        let name = user?.username ?? loaded?.username
        let role = user?.role ?? loaded?.role
        return VStack(spacing: 0) {
            // The picker's initials (the name's first two letters), so the disc reads the same on
            // *Who's playing?* and here.
            Text(session.current?.initials ?? name.map { String($0.prefix(2)).uppercased() } ?? "")
                .font(.sov(44 * dp, .bold)).foregroundStyle(.white)
                .frame(width: 180, height: 180)
                .background(Sov.accent, in: Circle())
                .padding(12)
                .overlay(Circle().strokeBorder(Sov.accent, lineWidth: 6))
            Text(name ?? AccountFormat.loading)
                .font(.sov(26 * dp, .bold)).foregroundStyle(.white)
                .lineLimit(1).truncationMode(.tail)
                .padding(.top, 30)
            if let role {
                RolePill(role: role).padding(.top, 18)
            }
            VStack(spacing: 15) {
                AccountButton(label: "Change user or server", symbol: "arrow.left.arrow.right") {
                    session.changeUserOrServer()
                }
                .focused($focus, equals: .changeUser)
                AccountButton(label: "Sign out", symbol: "rectangle.portrait.and.arrow.right", danger: true) {
                    Task { await session.signOut() }
                }
                .focused($focus, equals: .signOut)
            }
            .padding(.top, 48)
        }
        .frame(width: 456)
    }

    /// The facts, read and never focused: the account's, a rule, then this device's.
    private func facts(_ facts: AccountFacts) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Account")
            FactRow(symbol: "calendar", label: "Member since", value: facts.memberSince)
            FactRow(symbol: "gamecontroller", label: "Games played", value: facts.gamesPlayed)
            FactRow(symbol: "clock", label: "Last played", value: facts.lastPlayed)
            FactRow(symbol: "externaldrive", label: "Saves", value: facts.saves)
            Rectangle().fill(Sov.edge).frame(height: 1 * dp).padding(.horizontal, 18).padding(.vertical, 12)
            heading("This device")
            FactRow(symbol: "tv", label: "Device", value: UIDevice.current.model)
            FactRow(symbol: "info.circle", label: "App version", value: AppBuild.label)
            FactRow(symbol: "globe", label: "Server", value: AccountFormat.orEmpty(model.serverURL))
            FactRow(symbol: "server.rack", label: "Server version", value: facts.serverVersion)
            FactRow(symbol: "timer", label: "Server uptime", value: facts.serverUptime)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 18)
        .frame(maxWidth: 1140, alignment: .leading)
        .accountPanel()
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.sov(16 * dp, .bold)).foregroundStyle(.white)
            .padding(.leading, 18)
            .frame(height: 48)
    }

    // MARK: Settings

    /// The app's settings, as the account's dropdown had them: kept on this device (music) or on
    /// the account (the controllers, each system's display filter).
    private var settingsPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10 * dp) {
                Image(systemName: "slider.horizontal.3").decorative().font(.sov(20 * dp))
                Text("Settings").font(TVType.panelTitle)
            }
            .foregroundStyle(.white)
            .padding(.leading, 12 * dp).padding(.top, 4 * dp).padding(.bottom, 8 * dp)
            Rectangle().fill(Sov.edge).frame(height: 1 * dp).padding(.horizontal, 8 * dp)
            VStack(spacing: 4 * dp) {
                SettingRow(symbol: "music.note", label: "Music", hint: "Plays menu music while you browse.") {
                    settings.music.toggle()
                } control: {
                    SettingSwitch(on: settings.music)
                }
                .focused($focus, equals: .music)
                if settings.music {
                    HStack(spacing: 0) {
                        volumeEdge(.volumeLeft)
                        VolumeRow(volume: settings.musicVolume)
                            .focused($focus, equals: .musicVolume)
                        volumeEdge(.volumeRight)
                    }
                }
                SettingRow(symbol: "gamecontroller", label: "Controllers", hint: "Map buttons for each system.") {
                    controllersOpen = true
                } control: {
                    Chevron()
                }
                .focused($focus, equals: .controllers)
                SettingRow(symbol: "tv", label: "Display filters", hint: "Scanlines and screen shaders for each system.") {
                    displayFiltersOpen = true
                } control: {
                    Chevron()
                }
                .focused($focus, equals: .displayFilters)
                SettingRow(symbol: "gauge.with.dots.needle.33percent", label: "Connection test",
                           hint: "How fast a game's stream reaches this device, and by which path.") {
                    connectionTestOpen = true
                } control: {
                    Chevron()
                }
                .focused($focus, equals: .connectionTest)
            }
            .padding(.top, 8 * dp)
        }
        .padding(12 * dp)
        .frame(width: 640 * dp)
        .accountPanel()
        .frame(maxWidth: .infinity)
        .fullScreenCover(isPresented: $controllersOpen, onDismiss: { refocus(.controllers) }) {
            if let controller, let api {
                TVControllerSettings(controller: controller, api: api, systems: library.systemList, settings: settings) {
                    controllersOpen = false
                }
                // Only its own Back closes it: never tvOS's Back on the cover.
                .interactiveDismissDisabled()
            }
        }
        .background {
            // A second cover hangs off a view of its own: two on one view, and only one presents.
            Color.clear
                .fullScreenCover(isPresented: $displayFiltersOpen, onDismiss: { refocus(.displayFilters) }) {
                    TVDisplayFilters { displayFiltersOpen = false }
                        .environment(library)
                        .environment(\.api, api)
                        .interactiveDismissDisabled()
                }
        }
        .overlay {
            // A third cover, on a view of its own as the second is.
            Color.clear
                .allowsHitTesting(false)
                .fullScreenCover(isPresented: $connectionTestOpen, onDismiss: { refocus(.connectionTest) }) {
                    TVConnectionTest { connectionTestOpen = false }
                        .environment(\.api, api)
                        .interactiveDismissDisabled()
                }
        }
    }

    /// A point-wide stop beside Music volume, focusable only while the row (or the stop) has the
    /// focus. Left and right on the row would otherwise move the focus as well as the volume (the
    /// dock is on the left, and `onMoveCommand` does not keep the focus where it is), so the
    /// focus lands here instead, and `onChange(of: focus)` turns that into a step and puts it back.
    private func volumeEdge(_ edge: AccountFocus) -> some View {
        Color.clear
            .frame(width: 1, height: 64 * dp)
            .focusable(focus == .musicVolume || focus == edge)
            .focused($focus, equals: edge)
            .accessibilityHidden(true)
    }

    /// Back on the row that opened a cover, once the cover has gone.
    private func refocus(_ row: AccountFocus) {
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            focus = row
        }
    }
}

// MARK: - Parts

private extension View {
    /// A panel in the dock's language: its glass and hairline, rounded as the dock is. One shape
    /// for the fill and the edge, so the edge follows the corners (SovEmu.Android 3737393).
    func accountPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 24 * dp, style: .circular)
        return background(Sov.glass, in: shape)
            .overlay(shape.strokeBorder(Sov.hairline, lineWidth: 1 * dp))
    }
}

/// The role under the name: "Admin" in the accent, "Viewer" on the edge's grey.
private struct RolePill: View {
    let role: Role

    var body: some View {
        Text(AccountFormat.role(role))
            .font(.sov(14 * dp, .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 14 * dp).padding(.vertical, 4 * dp)
            .background(role == .admin ? Sov.accent : Sov.edge, in: Capsule())
    }
}

/// One of the identity column's buttons: a 360 × 60 pill, outlined at rest, the focus fill and the
/// halo with the focus. Sign out is the one red control (its outline and its glyph).
private struct AccountButton: View {
    let label: String
    let symbol: String
    var danger = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            AccountButtonLabel(label: label, symbol: symbol)
        }
        .buttonStyle(AccountButtonStyle(danger: danger))
        .accessibilityLabel(label)
    }
}

private struct AccountButtonStyle: ButtonStyle {
    let danger: Bool

    func makeBody(configuration: Configuration) -> some View { Pill(label: configuration.label, danger: danger) }

    private struct Pill<Label: View>: View {
        let label: Label
        let danger: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .background(Capsule().fill(focused ? Sov.focusFill : .clear))
                .overlay(Capsule().strokeBorder(danger ? Sov.red700 : Sov.hairline, lineWidth: 1 * dp))
                .focusHalo(focused, corner: 20 * dp)
                .environment(\.accountGlyph, danger ? Sov.red400 : focused ? .white : Sov.slate400)
        }
    }
}

/// An account button's glyph and label; the glyph's colour comes from the style.
private struct AccountButtonLabel: View {
    let label: String
    let symbol: String
    @Environment(\.accountGlyph) private var glyph

    var body: some View {
        HStack(spacing: 8 * dp) {
            Image(systemName: symbol).decorative().font(.sov(20 * dp)).foregroundStyle(glyph)
            Text(label).font(.sov(16 * dp, .semibold)).foregroundStyle(.white).lineLimit(1)
        }
        .frame(width: 360, height: 60)
    }
}

extension EnvironmentValues {
    /// The colour of an account button's glyph: red on Sign out, white with the focus, else muted.
    @Entry fileprivate var accountGlyph: Color = .white
}

/// A fact: its glyph (muted: the row is never focused), the label, and the value at the end, cut
/// short if it must be.
private struct FactRow: View {
    let symbol: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: symbol).decorative().font(.sov(20 * dp)).foregroundStyle(Sov.slate400)
                .frame(width: 20 * dp)
                .padding(.leading, 12 * dp)
            Text(label).font(.sov(16 * dp, .semibold)).foregroundStyle(Sov.slate300)
                .lineLimit(1).fixedSize()
                .padding(.leading, 12 * dp)
            Spacer(minLength: 16 * dp)
            Text(value).font(.sov(16 * dp)).foregroundStyle(.white)
                .lineLimit(1).truncationMode(.tail)
                .padding(.trailing, 16 * dp)
        }
        .frame(height: 60)
        .accessibilityElement(children: .combine)
    }
}

/// A setting: its glyph, the label over a one-line hint, and its control at the end, in a 64 dp
/// row with a 10 dp corner: bare at rest, the focus fill and the halo with the focus.
private struct SettingRow<Control: View>: View {
    let symbol: String
    let label: String
    let hint: String
    let action: () -> Void
    @ViewBuilder let control: () -> Control

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12 * dp) {
                SettingGlyph(symbol: symbol)
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(TVType.rowLabel).foregroundStyle(.white)
                    Text(hint).font(TVType.rowHint).foregroundStyle(Sov.slate400).truncationMode(.tail)
                }
                .lineLimit(1)
                Spacer(minLength: 12 * dp)
                control()
            }
            .padding(.horizontal, 16 * dp)
            .frame(maxWidth: .infinity)
            .frame(height: 64 * dp)
        }
        .buttonStyle(SettingRowStyle())
        .accessibilityLabel(label)
    }
}

private struct SettingRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(label: configuration.label) }

    private struct Row<Label: View>: View {
        let label: Label
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .foregroundStyle(.white)
                .background(RoundedRectangle(cornerRadius: 10 * dp, style: .circular).fill(focused ? Sov.focusFill : .clear))
                .focusHalo(focused, corner: 10 * dp)
                .environment(\.settingFocused, focused)
        }
    }
}

/// Music's switch, as Android's `SovSwitch` (44 × 24 dp): the accent track on, the edge's grey off,
/// the 18 dp white knob on the side it is set to.
private struct SettingSwitch: View {
    let on: Bool

    var body: some View {
        Capsule().fill(on ? Sov.accent : Sov.edge)
            .frame(width: 44 * dp, height: 24 * dp)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(.white).frame(width: 18 * dp, height: 18 * dp).padding(3 * dp)
            }
            .animation(.easeOut(duration: 0.15), value: on)
            .accessibilityValue(on ? "On" : "Off")
    }
}

/// The music's volume, under its switch while music is on, as on SovEmu.Android's TV: left and
/// right on the remote move it in 5% steps (through the stops either side of it, `volumeEdge`),
/// shown as a bar and the percentage. The row keeps the focus while they do; up and down leave it
/// as from any other row.
private struct VolumeRow: View {
    let volume: Float
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Button {} label: {
            HStack(spacing: 12 * dp) {
                SettingGlyph(symbol: "speaker.wave.2")
                VStack(alignment: .leading, spacing: 0) {
                    Text("Music volume").font(TVType.rowLabel).foregroundStyle(.white)
                    Text("How loud the menu music plays.").font(TVType.rowHint).foregroundStyle(Sov.slate400)
                        .truncationMode(.tail)
                }
                .lineLimit(1)
                Spacer(minLength: 12 * dp)
                VolumeBar(volume: volume)
                Text(MusicVolume.label(volume))
                    .font(.sov(14 * dp, .medium)).monospacedDigit().foregroundStyle(Sov.slate200)
                    .frame(width: 48 * dp, alignment: .trailing)
            }
            .padding(.horizontal, 16 * dp)
            .frame(maxWidth: .infinity)
            .frame(height: 64 * dp)
        }
        .buttonStyle(SettingRowStyle())
        .accessibilityLabel("Music volume")
        .accessibilityValue(MusicVolume.label(volume))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: settings.musicVolume = MusicVolume.step(volume, 1)
            case .decrement: settings.musicVolume = MusicVolume.step(volume, -1)
            @unknown default: break
            }
        }
    }
}

/// A setting's glyph: white on the focused row, else muted.
private struct SettingGlyph: View {
    let symbol: String
    @Environment(\.settingFocused) private var focused

    var body: some View {
        Image(systemName: symbol).decorative().font(.sov(20 * dp)).foregroundStyle(focused ? .white : Sov.slate400)
            .frame(width: 20 * dp)
    }
}

/// The volume's bar: the hairline track, filled in the accent, or white on the focused row.
private struct VolumeBar: View {
    let volume: Float
    @Environment(\.settingFocused) private var focused

    var body: some View {
        Capsule().fill(Sov.hairline)
            .frame(width: 160 * dp, height: 6 * dp)
            .overlay(alignment: .leading) {
                GeometryReader { box in
                    Rectangle().fill(focused ? .white : Sov.accent).frame(width: box.size.width * CGFloat(volume))
                }
            }
            .clipShape(Capsule())
    }
}

extension EnvironmentValues {
    /// Whether the setting row drawing this has the focus, for its glyph and the volume's bar.
    @Entry fileprivate var settingFocused = false
}

/// A setting that opens a screen of its own.
private struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").decorative().font(.sov(20 * dp)).foregroundStyle(Sov.slate400)
    }
}

// MARK: - Display filters

/// The Settings tab's *Display filters*, over the whole screen: the systems' list in the middle,
/// on the menus' surface. Back from the systems closes it, onto the row that opened it.
struct TVDisplayFilters: View {
    let close: () -> Void

    var body: some View {
        ZStack {
            Sov.surface.ignoresSafeArea()
            DisplayFiltersMenu()
                .focusSection()
                .onExitCommand(perform: close)
            Scanlines()
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Every system with games and how it is drawn; a system opens the six filters in the spec's
/// order, the one in force checked, and choosing one keeps it on the server for every client
/// (SovEmu's docs/DISPLAY_FILTERS.md). Back from the filters returns to the systems, on the system
/// that was open. Drawn as SovEmu.Android's `DisplayFiltersSettings`: a 560 dp panel with a title,
/// a line on what it does, and the in-game menu's rows.
private struct DisplayFiltersMenu: View {
    @Environment(Library.self) private var library
    @Environment(\.api) private var api
    @State private var settings = DisplayFilterSettings()
    /// The system whose filter is being chosen; nil while the systems are listed.
    @State private var editing: SystemSummary?
    @FocusState private var focused: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2 * dp) {
            Text(editing?.name ?? "Display filters")
                .font(TVType.dialogTitle).foregroundStyle(.white)
                .padding(.leading, 12 * dp).padding(.bottom, 4 * dp)
            Text(editing != nil
                 ? "How its games are drawn, on every TV, phone or browser you sign in to."
                 : "How each system's games are drawn, on every TV, phone or browser you sign in to.")
                .font(.sov(14 * dp)).foregroundStyle(Sov.slate400)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 12 * dp).padding(.bottom, 12 * dp)
            if let system = editing {
                filters(for: system).onExitCommand { close(system) }
            } else {
                systems
            }
            if let error = settings.error {
                // As Android's: the panel's message in amber, under the rows.
                Text(error).font(.sov(14 * dp)).foregroundStyle(Sov.amber200)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12 * dp)
            }
        }
        .padding(20 * dp)
        .frame(width: 560 * dp, alignment: .leading)
        .background(Sov.panel, in: RoundedRectangle(cornerRadius: 16 * dp, style: .circular))
        .overlay(RoundedRectangle(cornerRadius: 16 * dp, style: .circular).strokeBorder(Sov.edge, lineWidth: 1 * dp))
        .task { await settings.load(api) }
    }

    @ViewBuilder private var systems: some View {
        if let filters = settings.filters {
            let shown = library.systemList.filter { $0.gameCount > 0 }
            if shown.isEmpty {
                note("No games yet.")
            } else {
                // A long list scrolls, as the focus moves down it.
                ScrollView {
                    VStack(spacing: 2 * dp) {
                        ForEach(shown) { s in
                            FilterMenuItem(label: s.name, detail: filters.filter(for: s.id).label) {
                                editing = s
                                focused = filters.filter(for: s.id).rawValue
                            }
                            .focused($focused, equals: s.id)
                        }
                    }
                }
                // tvOS's scroll views don't clip, so the focused row's halo shows whole.
                .frame(maxHeight: 440 * dp)
                .fixedSize(horizontal: false, vertical: true)
            }
        } else if settings.error == nil {
            note("Loading…")
        }
    }

    private func filters(for system: SystemSummary) -> some View {
        let current = settings.filters?.filter(for: system.id) ?? .fallback
        return VStack(spacing: 2 * dp) {
            ForEach(DisplayFilter.allCases, id: \.self) { filter in
                FilterMenuItem(label: filter.label, symbol: filter == current ? "checkmark" : nil) {
                    Task { await settings.set(filter, for: system.id, api: api) }
                    close(system)
                }
                .focused($focused, equals: filter.rawValue)
            }
        }
    }

    /// Back to the systems, the focus on the one that was open.
    private func close(_ system: SystemSummary) {
        editing = nil
        focused = system.id
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.sov(14 * dp)).foregroundStyle(Sov.slate400).padding(12 * dp)
    }
}

/// A row of the display filters' panel, as the in-game menu's (Android's `MenuItem`): a glyph (or
/// its room), the label, and a detail under it; the focus fill and the halo with the focus.
private struct FilterMenuItem: View {
    let label: String
    var symbol: String?
    var detail: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12 * dp) {
                if let symbol {
                    MenuGlyph(symbol: symbol)
                } else {
                    Color.clear.frame(width: 18 * dp, height: 18 * dp)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(.sov(16 * dp)).foregroundStyle(.white).lineLimit(1)
                    if let detail {
                        Text(detail).font(TVType.rowHint).foregroundStyle(Sov.slate400).lineLimit(1)
                    }
                }
                .padding(.vertical, detail == nil ? 0 : 6 * dp)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12 * dp)
            .frame(maxWidth: .infinity, minHeight: 44 * dp)
        }
        .buttonStyle(FilterMenuItemStyle())
    }

    private struct MenuGlyph: View {
        let symbol: String
        @Environment(\.isFocused) private var focused

        var body: some View {
            Image(systemName: symbol).decorative().font(.sov(20 * dp)).foregroundStyle(focused ? .white : Sov.slate400)
                .frame(width: 20 * dp)
        }
    }
}

private struct FilterMenuItemStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(label: configuration.label) }

    private struct Row<Label: View>: View {
        let label: Label
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .background(RoundedRectangle(cornerRadius: 10 * dp, style: .circular).fill(focused ? Sov.focusFill : .clear))
                .focusHalo(focused, corner: 10 * dp)
        }
    }
}

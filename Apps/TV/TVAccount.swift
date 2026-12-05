// The TV's Account screen, which the dock's account entry opens: a header with the title and two
// tabs, Profile (who is signed in, with Change user or server and Sign out, beside a panel of
// facts about the account and this device) and Settings (music, the controllers and each
// system's display filter). As SovEmu.Android's TV `AccountScreen` and SovEmu.Web's
// `routes/account.tsx`; the words are SovEmuKit's `AccountFacts`. Sizes are points on the
// 1920-point screen.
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
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
            Text("Account").font(.sov(30 * dp, .bold)).foregroundStyle(.white)
            HStack(spacing: 2 * dp) {
                ForEach(AccountTab.allCases, id: \.self) { item in
                    Button { tab = item } label: {
                        Label(item.label, systemImage: item.symbol)
                            .labelStyle(AccountTabLabelStyle(selected: tab == item))
                            .padding(.horizontal, 14 * dp)
                            .frame(height: 32 * dp)
                    }
                    .buttonStyle(AccountTabStyle(selected: tab == item))
                    .focused($focus, equals: .tab(item))
                }
            }
            .padding(4 * dp)
            .background(Sov.surface.opacity(0.9), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1 * dp))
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
        HStack(alignment: .top, spacing: 60) {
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
            // *Who's watching?* and here.
            Text(session.current?.initials ?? name.map { String($0.prefix(2)).uppercased() } ?? "")
                .font(.sov(64, .bold)).foregroundStyle(.white)
                .frame(width: 180, height: 180)
                .background(Sov.accent, in: Circle())
                .padding(12)
                .overlay(Circle().strokeBorder(Sov.accent, lineWidth: 6))
            Text(name ?? AccountFormat.loading)
                .font(.sov(40, .bold)).foregroundStyle(.white)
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
        .padding(.top, 42)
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
            Rectangle().fill(Sov.edge).frame(height: 2).padding(.horizontal, 18).padding(.vertical, 12)
            heading("This device")
            FactRow(symbol: "tv", label: "Device", value: UIDevice.current.model)
            FactRow(symbol: "info.circle", label: "App version", value: AppBuild.label)
            FactRow(symbol: "globe", label: "Server", value: AccountFormat.orEmpty(model.serverURL))
            FactRow(symbol: "server.rack", label: "Server version", value: facts.serverVersion)
            FactRow(symbol: "timer", label: "Server uptime", value: facts.serverUptime)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 24)
        .frame(width: 1140, alignment: .leading)
        .accountPanel()
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.sov(24, .bold)).foregroundStyle(.white)
            .padding(.leading, 18)
            .frame(height: 48)
    }

    // MARK: Settings

    /// The app's settings, as the account's dropdown had them: kept on this device (music) or on
    /// the account (the controllers, each system's display filter).
    private var settingsPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 18) {
                Image(systemName: "gearshape").font(.sov(36))
                Text("Settings").font(.sov(40, .bold))
            }
            .foregroundStyle(.white)
            .frame(height: 60)
            Rectangle().fill(Sov.edge).frame(height: 2).padding(.top, 12)
            VStack(spacing: 18) {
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
            .padding(.top, 24)
        }
        .padding(.horizontal, 42)
        .padding(.vertical, 36)
        .frame(width: 1080)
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
            .frame(width: 1, height: 96)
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
    /// A panel: the menus' fill and edge, rounded.
    func accountPanel() -> some View {
        background(Sov.panel.opacity(0.95), in: RoundedRectangle(cornerRadius: 36))
            .overlay(RoundedRectangle(cornerRadius: 36).strokeBorder(Sov.edge, lineWidth: 3))
    }
}

/// A tab, as SovEmu.Android's `Chip`: the selected one quietly filled and outlined, the others muted;
/// the focused one lit and ringed, as every control on the screen.
private struct AccountTabStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View { Chip(label: configuration.label, selected: selected) }

    private struct Chip<Label: View>: View {
        let label: Label
        let selected: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .foregroundStyle(selected || focused ? .white : Sov.slate400)
                .background(Capsule().fill(.white.opacity(selected ? 0.15 : focused ? 0.1 : 0)))
                .overlay(Capsule().strokeBorder(.white.opacity(selected && !focused ? 0.25 : 0), lineWidth: 1 * dp))
                .overlay(Capsule().strokeBorder(.white.opacity(focused ? 0.6 : 0), lineWidth: 2 * dp))
        }
    }
}

/// A tab's glyph and label: 14 dp, the label semibold on the selected tab only.
private struct AccountTabLabelStyle: LabelStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6 * dp) {
            configuration.icon.font(.sov(14 * dp))
            configuration.title.font(.sov(14 * dp, selected ? .semibold : .regular))
        }
        .lineLimit(1)
        // Its own width: the header's row would otherwise squeeze the labels to an ellipsis.
        .fixedSize()
    }
}

/// The role under the name: "Admin" in the accent, "Viewer" plain.
private struct RolePill: View {
    let role: Role

    var body: some View {
        Text(AccountFormat.role(role))
            .font(.sov(20, .bold)).foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 36)
            .background(role == .admin ? Sov.accent.opacity(0.35) : Color.white.opacity(0.1), in: Capsule())
            .overlay(Capsule().strokeBorder(role == .admin ? Sov.accent : Sov.edge, lineWidth: 2))
    }
}

/// One of the identity column's buttons: a 360 × 60 pill, outlined at rest, lit and ringed with
/// the focus. Sign out is the one red control (its outline and its glyph).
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
                .background(Capsule().fill(focused ? Color.white.opacity(0.1) : .clear))
                .overlay(Capsule().strokeBorder(danger ? Sov.red700 : Sov.edge, lineWidth: 3))
                .overlay(Capsule().stroke(.white.opacity(focused ? 0.6 : 0), lineWidth: 3).padding(-4))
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
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.sov(26)).foregroundStyle(glyph)
            Text(label).font(.sov(24, .bold)).foregroundStyle(.white).lineLimit(1)
        }
        .frame(width: 360, height: 60)
    }
}

extension EnvironmentValues {
    /// The colour of an account button's glyph: red on Sign out, white with the focus, else muted.
    @Entry fileprivate var accountGlyph: Color = .white
}

/// A fact: its glyph (muted: the row is never focused), the label, and the value at the end.
private struct FactRow: View {
    let symbol: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: symbol).font(.sov(26)).foregroundStyle(Sov.slate400)
                .frame(width: 30)
                .padding(.leading, 18)
            Text(label).font(.sov(24, .bold)).foregroundStyle(.white)
                .lineLimit(1).fixedSize()
                .padding(.leading, 18)
            Spacer(minLength: 24)
            Text(value).font(.sov(24)).foregroundStyle(Sov.slate200)
                .lineLimit(1).truncationMode(.tail)
                .padding(.trailing, 24)
        }
        .frame(height: 60)
        .accessibilityElement(children: .combine)
    }
}

/// A setting: its glyph, the label over a one-line hint, and its control at the end, in a 96-tall
/// pill outlined at rest and lit and ringed with the focus.
private struct SettingRow<Control: View>: View {
    let symbol: String
    let label: String
    let hint: String
    let action: () -> Void
    @ViewBuilder let control: () -> Control

    var body: some View {
        Button(action: action) {
            HStack(spacing: 18) {
                Image(systemName: symbol).font(.sov(32)).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.sov(26, .bold)).foregroundStyle(.white)
                    Text(hint).font(.sov(20)).foregroundStyle(Sov.slate400)
                }
                .lineLimit(1)
                Spacer(minLength: 24)
                control()
            }
            .padding(.leading, 24)
            .padding(.trailing, 30)
            .frame(maxWidth: .infinity)
            .frame(height: 96)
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
                .background(Capsule().fill(focused ? Color.white.opacity(0.1) : .clear))
                .overlay(Capsule().strokeBorder(Sov.edge, lineWidth: 3))
                .overlay(Capsule().stroke(.white.opacity(focused ? 0.6 : 0), lineWidth: 3).padding(-4))
        }
    }
}

/// Music's switch: the accent track on, grey off, the white knob on the side it is set to.
private struct SettingSwitch: View {
    let on: Bool

    var body: some View {
        Capsule().fill(on ? Sov.accent : Sov.edge)
            .frame(width: 66, height: 36)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(.white).frame(width: 24, height: 24).padding(6)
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
            HStack(spacing: 18) {
                Image(systemName: "speaker.wave.2").font(.sov(32)).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Music volume").font(.sov(26, .bold)).foregroundStyle(.white)
                    Text("How loud the menu music plays.").font(.sov(20)).foregroundStyle(Sov.slate400)
                }
                .lineLimit(1)
                Spacer(minLength: 24)
                Capsule().fill(Sov.edge)
                    .frame(width: 240, height: 9)
                    .overlay(alignment: .leading) {
                        GeometryReader { box in
                            Capsule().fill(Sov.accent).frame(width: box.size.width * CGFloat(volume))
                        }
                    }
                Text(MusicVolume.label(volume))
                    .font(.sov(24, .semibold)).monospacedDigit().foregroundStyle(Sov.slate200)
                    .frame(width: 84, alignment: .trailing)
            }
            .padding(.leading, 24)
            .padding(.trailing, 30)
            .frame(maxWidth: .infinity)
            .frame(height: 96)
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

/// A setting that opens a screen of its own.
private struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.sov(24, .semibold)).foregroundStyle(Sov.slate400)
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
/// that was open.
private struct DisplayFiltersMenu: View {
    @Environment(Library.self) private var library
    @Environment(\.api) private var api
    @State private var settings = DisplayFilterSettings()
    /// The system whose filter is being chosen; nil while the systems are listed.
    @State private var editing: SystemSummary?
    @FocusState private var focused: String?

    var body: some View {
        Group {
            if let system = editing {
                filters(for: system).onExitCommand { close(system) }
            } else {
                systems
            }
        }
        .task { await settings.load(api) }
    }

    private var systems: some View {
        DockMenuPane(heading: "Display filters") {
            if let error = settings.error { note(error) }
            if let filters = settings.filters {
                ForEach(library.systemList.filter { $0.gameCount > 0 }) { s in
                    MenuRow(label: s.name, trailing: filters.filter(for: s.id).label) {
                        Circle().fill(s.accent).frame(width: 10 * dp, height: 10 * dp)
                    } action: {
                        editing = s
                        focused = filters.filter(for: s.id).rawValue
                    }
                    .focused($focused, equals: s.id)
                }
            } else if settings.error == nil {
                note("Loading…")
            }
        }
    }

    private func filters(for system: SystemSummary) -> some View {
        let current = settings.filters?.filter(for: system.id) ?? .fallback
        return DockMenuPane(heading: system.name) {
            ForEach(DisplayFilter.allCases, id: \.self) { filter in
                MenuRow(label: filter.label) {
                    if filter == current {
                        Image(systemName: "checkmark").font(.sov(16 * dp, .semibold)).foregroundStyle(Sov.accent)
                    }
                } action: {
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
        Text(text).font(.sov(14 * dp)).foregroundStyle(Sov.slate500)
            .padding(.horizontal, 16 * dp).padding(.vertical, 8 * dp)
    }
}

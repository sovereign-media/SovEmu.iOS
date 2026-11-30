// The signed-in TV app's frame, as SovEmu.Android's TV app (`Nav.kt`, after the web's SideNav):
// the wordmark at the top left, and a floating dock on the left edge, icons at rest and labelled
// pills while it has the focus: Home, Search, Systems (a menu of the systems with games, under
// their makers) and the account (a menu of the app's settings, the controllers, each system's
// display filter, changing user or server, and signing out). Sizes are Android TV's in dp, times `dp` (Android lays a TV out on 1280 dp,
// the web client at 150%: 1.5 points each on a 1920-point screen).
import SwiftUI
import SovEmuKit

/// Points per Android dp on a TV.
let dp: CGFloat = 1.5

/// Which section a page belongs to, lit in the dock.
enum TVSection: Hashable {
    case home, search, systems
}

/// A dock entry, for the focus.
private enum DockEntry: Hashable {
    case home, search, systems, account
}

/// The menu open beside the dock.
private enum DockMenu {
    case systems, account
    /// The account's *Display filters*, which goes back to the account's menu.
    case displayFilters
}

struct MainView: View {
    @Environment(Library.self) private var library
    @Environment(\.api) private var api
    @Environment(\.controller) private var controller
    @Environment(AppSettings.self) private var settings
    /// The account menu's *Controllers*, over everything while open.
    @State private var controllersOpen = false
    /// The admin's background behind every screen (Android TV's `NavFrame`); none is the surface.
    @State private var background: String?
    @State private var section = TVSection.home
    @State private var home: [Route] = []
    @State private var search: [Route] = []
    /// The system the Systems section shows, chosen from its menu, and the way back inside it.
    @State private var system: SystemSummary?
    @State private var systems: [Route] = []
    @State private var menu: DockMenu?
    @FocusState private var docked: DockEntry?
    @Namespace private var scope
    /// What a page has open over it (a panel, a drawer), which dims the dock with the page.
    @State private var navDim = NavDim()
    /// The wordmark's line, which a page's header shares; nil until it is laid out.
    @State private var brandLine: BrandLine?

    var body: some View {
        let dimmed = navDim.dimmed
        ZStack(alignment: .topLeading) {
            Sov.surface.ignoresSafeArea()
            RemoteImage(path: background).ignoresSafeArea()
            page
                .padding(.leading, 64 * dp)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .focusSection()
                .prefersDefaultFocus(in: scope)
                .disabled(menu != nil)
                .environment(navDim)
                .environment(\.brandLine, brandLine)
                .environment(\.focusDock, FocusDock { docked = entry(for: section) })
            // The page's scrim stops at its edge: the dock's column, the wordmark and the dock
            // dim with it, as the web's scrim covers its side nav.
            Color.black.opacity(dimmed ? navScrimAlpha : 0)
                .frame(width: 64 * dp)
                .frame(maxHeight: .infinity)
                .allowsHitTesting(false)
            Wordmark()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box in
                    // In the page's coordinates: it starts after the dock's column, at the top.
                    brandLine = BrandLine(end: box.maxX - 64 * dp, middle: box.midY)
                }
                .navScrim(dimmed)
                .padding(16 * dp)
            dock
                .navScrim(dimmed)
                .padding(.leading, 10 * dp)
                .frame(maxHeight: .infinity)
                // The dock's section is the whole column, not just the pill: Left from anything at
                // the page's left edge reaches it, at any height, as Android's 2D search does
                // (a top row of covers sits above the pill, outside a left press's beam).
                .contentShape(Rectangle())
                .focusSection()
                .disabled(menu != nil || dimmed)
            if let menu { menuPanel(menu) }
        }
        .animation(.easeOut(duration: 0.25), value: dimmed)
        .focusScope(scope)
        .ignoresSafeArea()
        .fullScreenCover(isPresented: $controllersOpen) {
            if let controller, let api {
                TVControllerSettings(controller: controller, api: api, systems: library.systemList, settings: settings) {
                    controllersOpen = false
                }
                // Only its own Back closes it: never tvOS's Back on the cover.
                .interactiveDismissDisabled()
            }
        }
        .onChange(of: controllersOpen) { _, open in
            // Back on the account's entry, as Android returns to where the menu was opened.
            if !open { docked = .account }
        }
        .task(id: api?.baseURL) {
            // Without a background the surface shows, as when the admin chose none: nothing to report.
            background = try? await api?.background()
        }
    }

    // MARK: - Pages

    @ViewBuilder private var page: some View {
        switch section {
        case .home:
            NavigationStack(path: $home) { TVHomeView().routes().backToDock(home.isEmpty) { docked = .home } }
        case .search:
            NavigationStack(path: $search) { TVSearchView(path: $search).routes().backToDock(search.isEmpty) { docked = .search } }
        case .systems:
            NavigationStack(path: $systems) {
                Group {
                    if let system { TVSystemView(system: system, openFirst: nil) } else { Color.clear }
                }
                .routes()
                .backToDock(systems.isEmpty) { docked = .systems }
            }
            .id(system?.id)
        }
    }

    // MARK: - The dock

    private var dock: some View {
        let open = docked != nil
        return VStack(spacing: 4 * dp) {
            entry(.home, symbol: "house", label: "Home", current: section == .home) { go(.home) }
            entry(.search, symbol: "magnifyingglass", label: "Search", current: section == .search) { go(.search) }
            entry(.systems, symbol: "gamecontroller", label: "Systems", current: section == .systems) { menu = .systems }
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1 * dp).padding(.horizontal, 8 * dp).padding(.vertical, 4 * dp)
            // Always there, signed in or not: signing out is the way to another server.
            let name = library.user?.username
            entry(.account, symbol: nil, avatar: name.map(initials), label: name ?? "Account", current: false) { menu = .account }
        }
        .frame(width: open ? 192 * dp : 44 * dp, alignment: .leading)
        .padding(2 * dp)
        .background(Sov.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: 24 * dp))
        .overlay(RoundedRectangle(cornerRadius: 24 * dp).stroke(.white.opacity(0.1), lineWidth: 1 * dp))
        .focusSection()
        .animation(.easeOut(duration: 0.2), value: open)
    }

    private func entry(
        _ item: DockEntry, symbol: String?, avatar: String? = nil, label: String, current: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            DockLabel(symbol: symbol, avatar: avatar, label: label, current: current, open: docked != nil)
        }
        .buttonStyle(DockButtonStyle(current: current))
        .focused($docked, equals: item)
        .accessibilityLabel(label)
    }

    private func go(_ to: TVSection) {
        section = to
    }

    /// The dock entry lit for a section: where the dock is entered by name.
    private func entry(for section: TVSection) -> DockEntry {
        switch section {
        case .home: .home
        case .search: .search
        case .systems: .systems
        }
    }

    // MARK: - The menus

    @ViewBuilder private func menuPanel(_ which: DockMenu) -> some View {
        let close = {
            if which == .displayFilters {
                menu = .account
                return
            }
            menu = nil
            docked = which == .systems ? .systems : .account
        }
        Group {
            switch which {
            case .systems:
                SystemsMenu(systems: library.systemList) { picked in
                    menu = nil
                    system = picked
                    systems = []
                    section = .systems
                }
            case .account:
                AccountMenu(close: close, openDisplayFilters: { menu = .displayFilters }, openControllers: {
                    menu = nil
                    controllersOpen = true
                })
            case .displayFilters:
                DisplayFiltersMenu()
            }
        }
        .padding(.leading, (10 + 56) * dp)
        .frame(maxHeight: .infinity)
        .focusSection()
        .onExitCommand(perform: close)
    }
}

/// A dock entry's contents: the icon (or the account's disc) in a 44 dp circle, and the
/// label beside it while the dock is open.
private struct DockLabel: View {
    let symbol: String?
    let avatar: String?
    let label: String
    let current: Bool
    let open: Bool
    @Environment(\.isFocused) private var focused

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                if let avatar {
                    Text(avatar).font(.system(size: 10 * dp, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 28 * dp, height: 28 * dp).background(Sov.accent, in: Circle())
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 18 * dp, weight: .regular))
                        .foregroundStyle(current || focused ? .white : Sov.slate400)
                }
            }
            .frame(width: 44 * dp, height: 44 * dp)
            if open {
                Text(label).font(.system(size: 14 * dp, weight: .medium)).lineLimit(1)
                    .foregroundStyle(current || focused ? .white : Sov.slate400)
                    .padding(.trailing, 16 * dp)
                Spacer(minLength: 0)
            }
        }
    }
}

/// The dock's pills: the current section filled with the accent, the focused one lit and ringed.
private struct DockButtonStyle: ButtonStyle {
    let current: Bool

    func makeBody(configuration: Configuration) -> some View {
        Pill(label: configuration.label, current: current)
    }

    private struct Pill<Label: View>: View {
        let label: Label
        let current: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .background(Capsule().fill(current ? Sov.accent : focused ? .white.opacity(0.1) : .clear))
                .overlay(Capsule().stroke(.white.opacity(focused ? 0.6 : 0), lineWidth: 2 * dp))
        }
    }
}

/// The wordmark: the mark, then "Sov" in white and "Emu" in the accent.
private struct Wordmark: View {
    var body: some View {
        HStack(spacing: 8 * dp) {
            Image("SovEmuMark").resizable().scaledToFit().frame(height: 27 * dp).foregroundStyle(Sov.accent)
            // One word, with no gap between "Sov" and "Emu".
            Text("Sov").foregroundStyle(.white) + Text("Emu").foregroundStyle(Sov.accent)
        }
        .font(.system(size: 18 * dp, weight: .black))
        .allowsHitTesting(false)
    }
}

// MARK: - Menus

/// A menu pane beside the dock: the web's dropdown (panel colour, edge, heading).
private struct DockMenuPane<Content: View>: View {
    let heading: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(heading.uppercased())
                .font(.system(size: 12 * dp, weight: .semibold)).kerning(1 * dp).foregroundStyle(Sov.slate500)
                .padding(.horizontal, 16 * dp).padding(.top, 8 * dp).padding(.bottom, 8 * dp)
            Rectangle().fill(Sov.edge).frame(height: 1 * dp)
            ScrollView { VStack(alignment: .leading, spacing: 0) { content() }.padding(.vertical, 4 * dp) }
        }
        .frame(minWidth: 208 * dp, maxWidth: 320 * dp, maxHeight: 480 * dp, alignment: .leading)
        .fixedSize(horizontal: true, vertical: true)
        .background(Sov.panel, in: RoundedRectangle(cornerRadius: 12 * dp))
        .overlay(RoundedRectangle(cornerRadius: 12 * dp).stroke(Sov.edge, lineWidth: 1 * dp))
    }
}

/// A menu row: an icon, the label (a detail under it, smaller, for a setting's trade-off), and a
/// count or status at the end.
private struct MenuRow<Leading: View>: View {
    let label: String
    var detail: String?
    var trailing: String?
    /// The row the focus moves to as its menu opens (the menu's first), as Android's do.
    var takesFocus = false
    @ViewBuilder let leading: () -> Leading
    let action: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12 * dp) {
                leading().frame(width: 16 * dp)
                VStack(alignment: .leading, spacing: 2 * dp) {
                    Text(label).font(.system(size: 14 * dp)).lineLimit(1)
                    if let detail {
                        Text(detail).font(.system(size: 11 * dp)).foregroundStyle(Sov.slate500).lineLimit(2)
                    }
                }
                Spacer(minLength: 12 * dp)
                if let trailing { Text(trailing).font(.system(size: 12 * dp)).foregroundStyle(Sov.slate500) }
            }
            .padding(.horizontal, 12 * dp)
            .frame(height: detail == nil ? 40 * dp : nil)
            .frame(minHeight: detail == nil ? nil : 56 * dp)
            .frame(maxWidth: detail == nil ? .infinity : 320 * dp)
        }
        .buttonStyle(MenuRowStyle())
        .focused($focused)
        .task {
            // The dock entry that opened the menu still has the focus: move it in.
            guard takesFocus else { return }
            try? await Task.sleep(for: .milliseconds(100))
            focused = true
        }
    }
}

private struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(label: configuration.label) }

    private struct Row<Label: View>: View {
        let label: Label
        @Environment(\.isFocused) private var focused
        var body: some View {
            label
                .foregroundStyle(focused ? .white : Sov.slate300)
                .background(focused ? Color.white.opacity(0.1) : .clear)
        }
    }
}

/// The systems with games, under their makers, each with its count or a status.
private struct SystemsMenu: View {
    let systems: [SystemSummary]
    let pick: (SystemSummary) -> Void

    var body: some View {
        let groups = groupByMaker(systems.filter { $0.gameCount > 0 })
        DockMenuPane(heading: "Systems") {
            if groups.isEmpty {
                Text("No games yet.").font(.system(size: 14 * dp)).foregroundStyle(Sov.slate500)
                    .padding(.horizontal, 16 * dp).padding(.vertical, 8 * dp)
            }
            ForEach(groups, id: \.maker) { group in
                Text(group.maker.uppercased())
                    .font(.system(size: 11 * dp, weight: .semibold)).kerning(1 * dp).foregroundStyle(Sov.slate500)
                    .padding(.leading, 16 * dp).padding(.top, 8 * dp).padding(.bottom, 4 * dp)
                ForEach(group.systems) { s in
                    MenuRow(label: s.name, trailing: s.badge ?? String(s.gameCount),
                            takesFocus: s.id == groups.first?.systems.first?.id) {
                        Circle().fill(s.accent).frame(width: 10 * dp, height: 10 * dp)
                    } action: {
                        pick(s)
                    }
                }
            }
        }
    }
}

/// The account's menu, as Android TV's: Music, Screensaver, Controllers, Display filters, Change
/// user or server, Sign out.
private struct AccountMenu: View {
    @Environment(TVSession.self) private var session
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    let close: () -> Void
    let openDisplayFilters: () -> Void
    let openControllers: () -> Void

    var body: some View {
        DockMenuPane(heading: library.user.map { "Signed in as \($0.username)" } ?? "Signed in") {
            MenuRow(label: settings.music ? "Music: on" : "Music: off", takesFocus: true) { icon("music.note") } action: {
                settings.music.toggle()
            }
            MenuRow(label: settings.screensaverMinutes == 0 ? "Screensaver: off" : "Screensaver: after \(settings.screensaverMinutes) min") {
                icon("play")
            } action: {
                let choices = AppSettings.screensaverChoices
                let at = choices.firstIndex(of: settings.screensaverMinutes) ?? 0
                settings.screensaverMinutes = choices[(at + 1) % choices.count]
            }
            MenuRow(label: "Controllers") { icon("gamecontroller") } action: { openControllers() }
            MenuRow(label: "Display filters") { icon("tv") } action: { openDisplayFilters() }
            MenuRow(label: "Change user or server") { icon("person.2") } action: {
                close()
                session.changeUserOrServer()
            }
            MenuRow(label: "Sign out") { icon("rectangle.portrait.and.arrow.right") } action: {
                close()
                Task { await session.signOut() }
            }
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 16 * dp)).foregroundStyle(Sov.slate300)
    }
}

/// The account's *Display filters*: every system with games and how it is drawn; a system opens
/// the six filters in the spec's order, the one in force checked, and choosing one keeps it on the
/// server for every client (SovEmu's docs/DISPLAY_FILTERS.md). Back from the filters returns to
/// the systems, on the system that was open.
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
                        Image(systemName: "checkmark").font(.system(size: 16 * dp, weight: .semibold)).foregroundStyle(Sov.accent)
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
        Text(text).font(.system(size: 14 * dp)).foregroundStyle(Sov.slate500)
            .padding(.horizontal, 16 * dp).padding(.vertical, 8 * dp)
    }
}

extension View {
    /// Where a section's links go.
    func routes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .system(let system, let open): TVSystemView(system: system, openFirst: open)
            }
        }
    }

    /// Back on a section's first page goes to the dock (where a second Back leaves the app), as
    /// on SovEmu.Android's TV app.
    @ViewBuilder fileprivate func backToDock(_ atRoot: Bool, _ toDock: @escaping () -> Void) -> some View {
        if atRoot { onExitCommand(perform: toDock) } else { self }
    }
}

// MARK: - The wordmark's line

/// The wordmark's line, in a page's own coordinates: it ends `end` from the page's left edge (the
/// dock's column is not the page's), and its middle is `middle` from the top. As SovEmu.Android's
/// `BrandLine`.
struct BrandLine: Equatable {
    var end: CGFloat
    var middle: CGFloat
}

extension EnvironmentValues {
    /// The wordmark's line for the page; nil where there is no wordmark.
    @Entry var brandLine: BrandLine?
    /// Puts the focus on the dock, for a page to name as where a press goes (Left off the first
    /// of something whose nearest neighbour on the left is not the dock), as SovEmu.Android's
    /// `LocalDockFocus`; nil where there is no dock.
    @Entry var focusDock: FocusDock?
}

/// Puts the focus on the dock's current entry.
struct FocusDock {
    let action: @MainActor () -> Void

    @MainActor func callAsFunction() { action() }
}

extension View {
    /// Puts a header on the wordmark's line, as SovEmu.Android's `Modifier.onBrandLine`: after it
    /// by `gap`, centred on it. `leading` is how far the header already sits from the page's left
    /// edge (its list's padding). With no line yet, it sits `fallback` from the top instead.
    @ViewBuilder func onBrandLine(_ line: BrandLine?, leading: CGFloat, gap: CGFloat = 24 * dp, fallback: CGFloat) -> some View {
        if let line {
            OnBrandLine(start: max(0, line.end + gap - leading), middle: line.middle) { self }
        } else {
            padding(.top, fallback)
        }
    }
}

/// The header moved along to start after the wordmark, and down so its middle is the wordmark's.
/// Its full height stays below the top it is placed at, so nothing under it moves into the
/// wordmark.
private struct OnBrandLine: Layout {
    let start: CGFloat
    let middle: CGFloat

    private func measure(_ subview: LayoutSubview, width: CGFloat?) -> (size: CGSize, top: CGFloat) {
        let size = subview.sizeThatFits(ProposedViewSize(width: width.map { max(0, $0 - start) }, height: nil))
        return (size, max(0, middle - size.height / 2))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let (size, top) = measure(subview, width: proposal.width)
        return CGSize(width: size.width + start, height: size.height + top)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let (size, top) = measure(subview, width: bounds.width)
        subview.place(at: CGPoint(x: bounds.minX + start, y: bounds.minY + top),
                      proposal: ProposedViewSize(width: max(0, bounds.width - start), height: size.height))
    }
}

// MARK: - Dimming with the page

/// How dark a page's scrim is over the dock.
private let navScrimAlpha = 0.6

/// The panels and drawers open over the page: while there are any, the dock dims with the page
/// (each marks itself with `dimsNav`).
@MainActor @Observable final class NavDim {
    private var open: Set<UUID> = []

    var dimmed: Bool { !open.isEmpty }

    fileprivate func set(_ id: UUID, open isOpen: Bool) {
        if isOpen { open.insert(id) } else { open.remove(id) }
    }
}

private struct DimsNav: ViewModifier {
    let active: Bool
    @Environment(NavDim.self) private var navDim: NavDim?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { navDim?.set(id, open: active) }
            .onChange(of: active) { _, now in navDim?.set(id, open: now) }
            .onDisappear { navDim?.set(id, open: false) }
    }
}

extension View {
    /// Dims the dock and the wordmark while `active`, for a panel or drawer whose scrim dims
    /// the page.
    func dimsNav(_ active: Bool) -> some View {
        modifier(DimsNav(active: active))
    }

    /// Darkens what this draws (and only that: the scrim is blended onto its own pixels) as the
    /// page's scrim darkens the page.
    fileprivate func navScrim(_ dimmed: Bool) -> some View {
        let shade: Color = .black.opacity(dimmed ? navScrimAlpha : 0)
        return overlay(Rectangle().fill(shade).blendMode(.sourceAtop)).compositingGroup()
    }
}

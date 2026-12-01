// Home on a TV, as SovEmu.Android's TV app (`Home.kt`): a hero of featured games (Sovereign's TV
// hero, Sovereign.Android's `HeroCarousel`), then rows of games to continue, favourites, systems,
// recently added and top rated games and each collection. A game opens its panel here, over Home:
// from the hero's ticker, from any row's card, and from Game details on a "Continue playing" card,
// which first opens a panel of where the player left off. A system card opens its page. Sizes
// are Android's in dp, times `dp`.
import SwiftUI
import SovEmuKit

/// The hero band's height: the first row sits on screen under it (Sovereign's 630 of 1080).
private let heroHeight: CGFloat = 420 * dp

/// The hero's place in the page, to scroll back to.
private let heroTop = "hero"

struct TVHomeView: View {
    @Environment(Library.self) private var library

    var body: some View {
        Group {
            switch library.home {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                Text(message).foregroundStyle(Sov.red300).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready(let feed): TVHomeContent(feed: feed)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct TVHomeContent: View {
    @Environment(Library.self) private var library
    @Environment(\.playGame) private var play
    let feed: HomeFeed
    /// The featured game showing: the band's copy and its artwork follow it.
    @State private var heroIndex = 0
    /// The "Continue playing" game whose panel is open.
    @State private var resumeId: Int64?
    /// The game whose details panel is open over Home, as it was when it opened (shown while
    /// neither its system's list nor the feed has a newer copy).
    @State private var opened: Game?
    /// What opened the details panel, for the focus to go back to when it closes.
    @State private var openedFrom: String?
    @FocusState private var focus: String?
    /// How far the page has scrolled: the hero's copy fades with it.
    @State private var scrolled: CGFloat = 0

    var body: some View {
        let systems = library.systemList.filter { $0.gameCount > 0 }
        let heroFocused = focus?.hasPrefix("hero:") ?? false
        let details = detailsGame
        let held = heroFocused || details != nil || resumeId != nil
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TVHero(games: feed.featured, index: heroIndex, empty: systems.isEmpty, focused: heroFocused,
                           copyOpacity: heroCopyOpacity(scrolled),
                           focus: $focus) { game, cell in openDetails(game, from: cell) }
                        .id(heroTop)
                    VStack(alignment: .leading, spacing: 40 * dp) {
                        if !feed.recent.isEmpty {
                            TVHomeRow(title: "Continue playing", symbol: "clock.arrow.circlepath") {
                                ForEach(feed.recent) { g in
                                    TVGameCard(game: g, wide: true, focus: $focus, key: "recent:\(g.id)") { resumeId = g.id }
                                }
                            }
                        }
                        games("Favourites", "heart", "favourite", feed.favourites)
                        if !systems.isEmpty {
                            TVHomeRow(title: "Systems", symbol: "gamecontroller") {
                                ForEach(systems) { s in TVSystemCard(system: s, focus: $focus) }
                            }
                        }
                        games("Recently added", "sparkles", "added", feed.added)
                        games("Top rated", "star", "rated", feed.topRated)
                        ForEach(feed.collections.filter { !$0.games.isEmpty }) { c in
                            games(c.name, "folder", "collection:\(c.id)", c.games)
                        }
                    }
                    .padding(.top, 8 * dp)
                }
                .padding(.bottom, 112 * dp)
            }
            .scrollClipDisabled()
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                scrolled = y
            }
            .onChange(of: focus) { _, now in
                guard let now, now.hasPrefix("hero:"), let i = Int(now.dropFirst(5)) else { return }
                // Arriving on a ticker cell shows its game.
                heroIndex = i
                // The hero is the top of the page: focusing it shows all of it, after tvOS's own
                // scroll to the focus, which would leave the band's copy above the screen.
                DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(heroTop, anchor: .top) } }
            }
        }
        .task {
            // The game showing on the hero's ticker has the focus at first (the top card where
            // there is no hero), as on SovEmu.Android's TV app; the dock opens only when it is
            // gone to.
            if focus == nil {
                focus = feed.featured.isEmpty ? feed.recent.first.map { "recent:\($0.id)" } : "hero:\(heroIndex)"
            }
        }
        .task(id: [heroIndex, feed.featured.count, held ? 1 : 0]) {
            // Moving on by itself: never while held, and never past the last game.
            guard let next = HeroCarousel.next(after: heroIndex, count: feed.featured.count, held: held) else { return }
            // A cancelled sleep is a change of game or of focus: this task starts again for it.
            try? await Task.sleep(for: HeroCarousel.advance)
            guard !Task.isCancelled else { return }
            heroIndex = next
        }
        .tvContinuePanel(
            game: resumeGame, system: resumeGame.flatMap { library.system($0.system) },
            onPlay: { start in
                if let game = resumeGame, let system = library.system(game.system) { play(system, game, start) }
            },
            onDetails: {
                // The game's own panel in this one's place, here over Home; closing it comes back
                // to the card.
                guard let game = resumeGame else { return }
                resumeId = nil
                openDetails(game, from: "recent:\(game.id)")
            },
            onClose: closeResume)
        .tvGamePanel(game: details, system: details.flatMap { library.system($0.system) }, onClose: closeDetails)
    }

    private var resumeGame: Game? { feed.recent.first { $0.id == resumeId } }

    /// The open game, as its system's list has it once loaded (a favourite or a patch shows at
    /// once there), else the feed's copy, else the one it opened with (a game the feed no longer
    /// shows, unfavourited from the Favourites row, keeps its panel).
    private var detailsGame: Game? {
        guard let opened else { return nil }
        return library.games(opened.system).value?.games.first { $0.id == opened.id } ?? feed.game(opened.id) ?? opened
    }

    /// A row of game cards that open the game's panel here.
    @ViewBuilder private func games(_ title: String, _ symbol: String, _ key: String, _ games: [Game]) -> some View {
        if !games.isEmpty {
            TVHomeRow(title: title, symbol: symbol) {
                ForEach(games) { g in
                    TVGameCard(game: g, wide: false, focus: $focus, key: "\(key):\(g.id)") {
                        openDetails(g, from: "\(key):\(g.id)")
                    }
                }
            }
        }
    }

    /// Opens `game`'s details over Home; `from` is the focus key to come back to.
    private func openDetails(_ game: Game, from: String) {
        // Its system's list, so a change made in the panel shows without waiting for Home.
        library.want(game.system)
        openedFrom = from
        opened = game
    }

    /// Closes the details panel; the focus goes back to what opened it.
    private func closeDetails() {
        guard opened != nil else { return }
        opened = nil
        let back = openedFrom
        DispatchQueue.main.async { focus = back }
    }

    /// Closes the Continue panel; the focus goes back to its card.
    private func closeResume() {
        guard let id = resumeId else { return }
        resumeId = nil
        DispatchQueue.main.async { focus = "recent:\(id)" }
    }
}

extension View {
    /// A game's panel over Home while `game` is set, as the system page's: the screen dimmed
    /// behind it, the panel sliding in from the right with the focus (the page behind cannot take
    /// it), and Menu closing it (`onClose` should send the focus back to what opened it).
    fileprivate func tvGamePanel(game: Game?, system: SystemSummary?, onClose: @escaping () -> Void) -> some View {
        disabled(game != nil)
            .overlay(alignment: .trailing) {
                ZStack(alignment: .trailing) {
                    if let game, let system {
                        Color.black.opacity(0.6).transition(.opacity)
                        TVGamePanelHost(game: game, system: system, onClose: onClose)
                            .transition(.move(edge: .trailing))
                    }
                }
                .ignoresSafeArea()
            }
            .animation(.easeOut(duration: 0.25), value: game?.id)
            .dimsNav(game != nil)
    }
}

// MARK: - The hero

/// The hero, after Sovereign's TV hero: featured games one at a time over their artwork, the copy
/// at the top (the title, the system's full name, the byline, the description) and no buttons.
/// The band's one control is the ticker at its bottom right, a cell per game: moving along it
/// changes game, Select opens the game's details, and *Press OK for details* shows over it while
/// it has the focus. The ends are ends: nothing wraps round, and Left off the first cell leaves
/// for the dock. The band is entered on the game showing, never the nearest cell.
/// The hero copy's opacity for a page scrolled `y` points: whole at the top, gone at 160 dp, as
/// Android's `fadesWithScroll`.
private func heroCopyOpacity(_ y: CGFloat) -> Double { Double(min(1, max(0, 1 - y / (160 * dp)))) }

private struct TVHero: View {
    @Environment(Library.self) private var library
    @Environment(\.focusDock) private var focusDock
    let games: [Game]
    let index: Int
    let empty: Bool
    /// A ticker cell has the focus.
    let focused: Bool
    /// The copy's opacity: it fades as the page scrolls, so it is gone before it slides under
    /// the wordmark, as Android's (`fadesWithScroll`).
    let copyOpacity: Double
    var focus: FocusState<String?>.Binding
    /// Opens a game's details; the key is the ticker cell the focus goes back to.
    let onDetails: (Game, String) -> Void

    var body: some View {
        if games.isEmpty {
            ZStack {
                RadialGradient(colors: [Color(hex: 0x1E2A4A), Sov.surface], center: .center, startRadius: 0, endRadius: 700)
                VStack(spacing: 12 * dp) {
                    Image(systemName: "gamecontroller").font(.system(size: 40 * dp)).foregroundStyle(Sov.slate500)
                    Text(empty
                         ? "No games yet. Add ROMs to the library (one folder per system: nes/, snes/, …) and rescan."
                         : "No artwork yet: fetch game information on the Library page to fill this space.")
                        .font(.system(size: 16 * dp)).foregroundStyle(Sov.slate400).multilineTextAlignment(.center)
                }
                .padding(32 * dp)
            }
            .frame(maxWidth: .infinity).frame(height: heroHeight)
        } else {
            let current = HeroCarousel.step(index, by: 0, count: games.count)
            let game = games[current]
            let system = library.system(game.system)
            ZStack(alignment: .topLeading) {
                // Under the dock: the page starts after it, the band's artwork does not.
                TVHeroBackdrop(game: game, system: system).padding(.leading, -64 * dp)
                copy(game, system).opacity(copyOpacity)
                ticker(current)
            }
            .frame(maxWidth: .infinity).frame(height: heroHeight)
        }
    }

    /// The title on one line, the system's full name, the byline and four lines of description,
    /// every line outlined so it reads over any picture.
    private func copy(_ game: Game, _ system: SystemSummary?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            OutlinedText(text: game.title, font: .system(size: 44 * dp, weight: .black), lineLimit: 1, reach: 2 * dp)
            if let system {
                OutlinedText(text: system.name, font: .system(size: 20 * dp, weight: .semibold), lineLimit: 1, reach: 1.5 * dp)
                    .padding(.top, 4 * dp)
            }
            if !game.byline.isEmpty {
                OutlinedText(text: game.byline, colour: Sov.slate300, font: .system(size: 16 * dp), lineLimit: 1, reach: 1.5 * dp)
                    .padding(.top, 8 * dp)
            }
            if let description = game.description {
                OutlinedText(text: description, colour: Sov.slate200, font: .system(size: 18 * dp), lineLimit: 4,
                             lineSpacing: 9 * dp, reach: 1.5 * dp)
                    .padding(.top, 12 * dp)
            }
        }
        .frame(maxWidth: 800 * dp, alignment: .leading)
        .padding(.leading, 48 * dp).padding(.top, 64 * dp).padding(.trailing, 48 * dp)
    }

    /// The hint over the ticker, bottom right: the band's one control and what it does.
    private func ticker(_ current: Int) -> some View {
        VStack(alignment: .trailing, spacing: 4 * dp) {
            OutlinedText(text: "Press OK for details", font: .system(size: 18 * dp, weight: .medium), reach: 1.5 * dp)
                // Faded rather than removed, so the ticker does not move as the focus arrives.
                .opacity(focused ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: focused)
            // A cell even for one game: the band's only control, so the game is always reachable.
            HStack(spacing: 12 * dp) {
                ForEach(games.indices, id: \.self) { i in
                    Button { onDetails(games[i], "hero:\(i)") } label: { EmptyView() }
                        .buttonStyle(TickerCellStyle(current: i == current))
                        .focused(focus, equals: "hero:\(i)")
                        // Coming in from outside, only the game showing can take the focus, so the
                        // band is entered on it (the nearest cell would change the game on the way
                        // in); once in, Left and Right move along every cell.
                        .disabled(!focused && i != current)
                        .onMoveCommand { direction in
                            // Left off the first cell is the dock's, named: the nearest thing on
                            // the left may be a card under it, a row down.
                            if i == 0, direction == .left { focusDock?() }
                        }
                        .accessibilityLabel("Go to slide \(i + 1)")
                }
            }
            .focusSection()
        }
        .padding(.trailing, 48 * dp).padding(.bottom, 16 * dp)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

/// The hero's artwork for `game`: dimmed so the copy reads, dark under the copy on the left, and
/// faded into the page at its foot (whatever the page's background is) rather than ending in an
/// edge. Changing game cross-fades.
private struct TVHeroBackdrop: View {
    let game: Game
    let system: SystemSummary?

    var body: some View {
        ZStack {
            TVSlide(game: game, system: system).id(game.id).transition(.opacity)
            // The page's colour over the whole picture.
            Sov.surface.opacity(0.45)
            // Under the copy: dark at the left edge, gone by the middle.
            LinearGradient(stops: [.init(color: .black.opacity(0.8), location: 0), .init(color: .clear, location: 0.55)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .animation(.easeInOut(duration: 0.7), value: game.id)
        .frame(maxWidth: .infinity).frame(height: heroHeight)
        .clipped()
        .fadeOut(from: 0.6)
    }
}

/// One featured game's backdrop: its screenshot, else its box art blurred behind a sharp copy.
private struct TVSlide: View {
    let game: Game
    let system: SystemSummary?

    var body: some View {
        ZStack(alignment: .trailing) {
            tile(system?.accent ?? Sov.accent, mix: 0.25)
            if let image = game.image {
                RemoteImage(path: image)
            } else if let thumb = game.thumb {
                RemoteImage(path: thumb).blur(radius: 24).opacity(0.5).scaleEffect(1.1)
                // Sized to the box's own shape, so it sits at the trailing edge with its corners
                // rounded, not centred in a frame as wide as the hero.
                RemoteImage(path: game.cover ?? thumb, contentMode: .fit)
                    .frame(width: heroHeight * 0.7 * (game.thumbAspect ?? defaultBoxAspect), height: heroHeight * 0.7)
                    .clipShape(RoundedRectangle(cornerRadius: 8 * dp))
                    .padding(.trailing, 64 * dp)
            }
        }
    }
}

/// One ticker cell, Sovereign's: a bar that is the focus mark itself (the accent while focused),
/// white for the game showing, faint for the rest.
private struct TickerCellStyle: ButtonStyle {
    let current: Bool

    func makeBody(configuration: Configuration) -> some View { Cell(current: current) }

    private struct Cell: View {
        let current: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            Capsule()
                .fill(focused ? Sov.accent : current ? Color.white : Color.white.opacity(0.3))
                .frame(width: 28 * dp, height: 6 * dp)
                .frame(width: 28 * dp, height: 24 * dp)
                .contentShape(Rectangle())
        }
    }
}

// MARK: - Rows and cards

/// A titled, horizontally scrolling row: Home's, and Search's row per system (no symbol there).
struct TVHomeRow<Content: View>: View {
    let title: String
    var symbol: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4 * dp) {
            HStack(spacing: 8 * dp) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 18 * dp)).foregroundStyle(Sov.slate400)
                }
                Text(title).font(.system(size: 18 * dp, weight: .bold)).foregroundStyle(.white)
            }
            .padding(.horizontal, 32 * dp)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16 * dp) { content() }
                    .padding(.horizontal, 32 * dp).padding(.vertical, 12 * dp)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }
}

/// A game: box art (portrait), or where the player left off (landscape, `wide`). Home's rows and
/// Search's draw it.
struct TVGameCard: View {
    @Environment(Library.self) private var library
    let game: Game
    let wide: Bool
    var focus: FocusState<String?>.Binding
    let key: String
    /// Opens the game: its details over Home, the Continue row's panel, or (from Search) its
    /// system's page.
    let onOpen: () -> Void
    @State private var covered = false

    var body: some View {
        let system = library.system(game.system)
        let short = system?.short ?? game.system.uppercased()
        // As tall as the row's other cards and as wide as its art's shape makes it, so the art
        // fills it; art whose shape is not known yet sits in the usual card (SovEmu.Web's GameCard).
        let art = cardArt(game, wide: wide)
        let height = (wide ? CardHeight.wide : CardHeight.portrait) * dp
        let width = height * cardAspect(art?.aspect, wide: wide)
        VStack(alignment: .leading, spacing: 8 * dp) {
            Button(action: onOpen) { picture(art, system, short).frame(width: width, height: height) }
                .buttonStyle(TVFocusCardStyle())
                .focused(focus, equals: key)
            VStack(alignment: .leading, spacing: 0) {
                Text(game.title).font(.system(size: 14 * dp, weight: .semibold)).foregroundStyle(Sov.slate100).lineLimit(1)
                // The system's full name ("Super Nintendo · 24 minutes ago"), cut short to fit.
                let ago = wide ? game.lastPlayedAt.map { " · " + formatAgo(GameIndex.playedAt($0), now: Int64(Date().timeIntervalSince1970)) } ?? "" : ""
                releaseLine(game.release, (system?.name ?? short) + ago, first: false)
                    .font(.system(size: 12 * dp)).foregroundStyle(Sov.slate400).lineLimit(1)
            }
            .padding(.horizontal, 2 * dp)
        }
        .frame(width: width)
    }

    private func picture(_ art: CardArt?, _ system: SystemSummary?, _ short: String) -> some View {
        ZStack {
            // Only the Continue row shows where the player left off; the others show box art.
            if let art, art.kind == .screenshot {
                // The whole frame at the shape the player shows it, on black like a TV.
                SaveShot(path: art.url, aspect: art.aspect, box: cardAspect(art.aspect, wide: wide))
            } else {
                // Art of a known shape fills a card of its shape (trimmed only beyond the card's
                // range); an unmeasured box sits whole on the system's tile.
                let fill = wide || art?.aspect != nil
                if !covered {
                    tile(system?.accent ?? Sov.accent)
                    Text(short).font(.system(size: 28 * dp, weight: .black)).foregroundStyle(.white.opacity(0.8))
                }
                RemoteImage(path: art?.url, contentMode: fill ? .fill : .fit) { loaded in
                    if fill { covered = loaded }
                }
            }
        }
    }
}

/// A system: its tile (the short name, and the server's photo of the hardware where it has one).
private struct TVSystemCard: View {
    let system: SystemSummary
    var focus: FocusState<String?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 8 * dp) {
            NavigationLink(value: Route.system(system, open: nil)) {
                ZStack {
                    tile(system.accent, mix: 0.35)
                    let short = Text(system.short).font(.system(size: 36 * dp, weight: .black)).foregroundStyle(.white)
                    if let photo = system.photoUrl {
                        // The server's photo of the hardware on the right, the short name on the
                        // left, as on the web and Android TV.
                        short.padding(.leading, 12 * dp).frame(maxWidth: .infinity, alignment: .leading)
                        GeometryReader { box in
                            RemoteImage(path: photo, contentMode: .fit)
                                .frame(width: box.size.width * 0.58, height: box.size.height * 0.76)
                                .padding(8 * dp)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        }
                    } else {
                        short
                    }
                    if let badge = system.badge {
                        Text(badge).font(.system(size: 11 * dp, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 8 * dp).padding(.vertical, 2 * dp)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4 * dp))
                            .padding(.horizontal, 12 * dp).padding(.vertical, 8 * dp)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }
                }
                .frame(height: 128 * dp)
                .overlay(RoundedRectangle(cornerRadius: 16 * dp).stroke(.white.opacity(0.1), lineWidth: 1 * dp))
            }
            .buttonStyle(TVFocusCardStyle(radius: 16 * dp))
            .focused(focus, equals: "system:\(system.id)")
            VStack(alignment: .leading, spacing: 0) {
                Text(system.name).font(.system(size: 14 * dp, weight: .semibold)).foregroundStyle(Sov.slate100).lineLimit(1)
                Text("\(system.manufacturer) · \(system.year) · \(system.gameCount) game\(system.gameCount == 1 ? "" : "s")")
                    .font(.system(size: 12 * dp)).foregroundStyle(Sov.slate400).lineLimit(1)
            }
            .padding(.horizontal, 2 * dp)
        }
        .frame(width: 224 * dp)
    }
}

// MARK: - Styles

/// SovEmu.Android's `FocusCard`: the focused card grows by 5% with a white ring (4 dp, 80%).
struct TVFocusCardStyle: ButtonStyle {
    var radius: CGFloat = 12 * dp

    func makeBody(configuration: Configuration) -> some View {
        Card(label: configuration.label, radius: radius)
    }

    private struct Card<Label: View>: View {
        let label: Label
        let radius: CGFloat
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .clipShape(RoundedRectangle(cornerRadius: radius))
                .overlay(RoundedRectangle(cornerRadius: radius).stroke(.white.opacity(focused ? 0.8 : 0), lineWidth: 4 * dp))
                .scaleEffect(focused ? 1.05 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// SovEmu.Android's `SovButton`: 44 dp tall (36 small), 6 dp corners, a 3 dp white ring outside
/// it when focused, its label 16 sp semibold.
struct TVButtonStyle: ButtonStyle {
    enum Variant { case primary, light, outline, ghost }
    var variant = Variant.primary
    var large = true

    func makeBody(configuration: Configuration) -> some View {
        Body(label: configuration.label, variant: variant, large: large)
    }

    private struct Body<Label: View>: View {
        let label: Label
        let variant: Variant
        let large: Bool
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            let (bg, fg): (Color, Color) = switch variant {
            case .primary: (Sov.accent, .white)
            case .light: (.white, Sov.slate950)
            case .outline: (.clear, Sov.slate200)
            case .ghost: (focused ? .white.opacity(0.1) : .clear, Sov.slate400)
            }
            label
                .labelStyle(TVButtonLabelStyle())
                .font(.system(size: (large ? 16 : 14) * dp, weight: .semibold))
                .foregroundStyle(fg)
                .lineLimit(1)
                .padding(.horizontal, (large ? 20 : 12) * dp)
                .frame(height: (large ? 44 : 36) * dp)
                .background(bg, in: RoundedRectangle(cornerRadius: 6 * dp))
                .overlay { if variant == .outline { RoundedRectangle(cornerRadius: 6 * dp).stroke(Sov.edge, lineWidth: 1 * dp) } }
                .padding(3 * dp)
                .overlay(RoundedRectangle(cornerRadius: 9 * dp).stroke(.white.opacity(focused ? 0.7 : 0), lineWidth: 3 * dp))
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

private struct TVButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8 * dp) {
            configuration.icon.font(.system(size: 14 * dp))
            configuration.title
        }
    }
}

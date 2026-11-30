import SovEmuKit
import SwiftUI

/// Home, as the other clients': a hero of featured games over rows of games to continue,
/// favourites, systems, recently added games and each collection. A game opens its panel here,
/// over Home: from the hero's Details, from any row's card, and from Game details on a "Continue
/// playing" card, which first opens a panel of where the player left off. A system card, and the
/// hero's More games, open the system's page.
struct HomeView: View {
    @Environment(Library.self) private var library

    var body: some View {
        Group {
            switch library.home {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                Text(message).foregroundStyle(Sov.red300).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready(let feed): HomeContent(feed: feed)
            }
        }
        .background(Sov.surface)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { library.refresh() }
    }
}

private struct HomeContent: View {
    @Environment(Library.self) private var library
    @Environment(\.playGame) private var play
    let feed: HomeFeed
    /// The featured game showing.
    @State private var heroIndex = 0
    /// The "Continue playing" game whose panel is open.
    @State private var resumeId: Int64?
    /// The game whose details panel is open over Home, as it was when it opened (shown while
    /// neither its system's list nor the feed has a newer copy).
    @State private var opened: Game?

    var body: some View {
        let systems = library.systemList.filter { $0.gameCount > 0 }
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                Hero(games: feed.featured, index: $heroIndex, empty: systems.isEmpty,
                     held: opened != nil || resumeId != nil, onDetails: openDetails)
                if !feed.recent.isEmpty {
                    HomeRow(title: "Continue playing", symbol: "clock.arrow.circlepath") {
                        ForEach(feed.recent) { g in GameCard(game: g, wide: true) { resumeId = g.id } }
                    }
                }
                games("Favourites", "heart", feed.favourites)
                if !systems.isEmpty {
                    HomeRow(title: "Systems", symbol: "gamecontroller") { ForEach(systems) { SystemCard(system: $0) } }
                }
                games("Recently added", "sparkles", feed.added)
                games("Top rated", "star", feed.topRated)
                ForEach(feed.collections.filter { !$0.games.isEmpty }) { c in games(c.name, "folder", c.games) }
            }
            .padding(.bottom, 48)
        }
        .ignoresSafeArea(edges: .top)
        .sidePanel(isPresented: Binding(get: { resumeId != nil || opened != nil }, set: { if !$0 { close() } })) {
            if let game = detailsGame, let system = library.system(game.system) {
                GamePanelHost(game: game, system: system, onClose: close)
            } else if let game = feed.recent.first(where: { $0.id == resumeId }) {
                let system = library.system(game.system)
                ContinuePanel(
                    game: game, system: system,
                    onPlay: { start in if let system { play(system, game, start) } },
                    // The game's own panel in this one's place, here over Home.
                    onDetails: { openDetails(game) },
                    onClose: close)
            }
        }
    }

    /// A row of game cards that open the game's panel here.
    @ViewBuilder private func games(_ title: String, _ symbol: String, _ games: [Game]) -> some View {
        if !games.isEmpty {
            HomeRow(title: title, symbol: symbol) { ForEach(games) { g in GameCard(game: g, wide: false) { openDetails(g) } } }
        }
    }

    /// The open game, as its system's list has it once loaded (a favourite or a patch shows at
    /// once there), else the feed's copy, else the one it opened with.
    private var detailsGame: Game? {
        guard let opened else { return nil }
        return library.games(opened.system).value?.games.first { $0.id == opened.id } ?? feed.game(opened.id) ?? opened
    }

    private func openDetails(_ game: Game) {
        // Its system's list, so a change made in the panel shows without waiting for Home.
        library.want(game.system)
        resumeId = nil
        opened = game
    }

    private func close() {
        resumeId = nil
        opened = nil
    }
}

/// The hero: featured games one at a time over their artwork, moving on by itself every 9 s.
/// The ends are ends: a swipe past the first or last game stays on it, and moving on by itself
/// stops at the last game and holds while a panel is open.
private struct Hero: View {
    @Environment(Library.self) private var library
    @Environment(\.horizontalSizeClass) private var size
    let games: [Game]
    @Binding var index: Int
    let empty: Bool
    /// A panel is open over Home: the hero stays on its game.
    let held: Bool
    let onDetails: (Game) -> Void

    var body: some View {
        let wide = size == .regular
        if games.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "gamecontroller").font(.system(size: 44)).foregroundStyle(Sov.slate500)
                Text(empty
                     ? "No games yet. Add ROMs to the library (one folder per system: nes/, snes/, …) and rescan."
                     : "No artwork yet: fetch game information on the Library page to fill this space.")
                    .foregroundStyle(Sov.slate400).multilineTextAlignment(.center)
            }
            .padding(32)
            // Clear of the status bar and an iPad's floating tab bar, which the hero runs under.
            .padding(.top, wide ? 72 : 48)
            .frame(maxWidth: .infinity)
            .aspectRatio(wide ? 16 / 6.3 : 1, contentMode: .fit)
            .background(RadialGradient(colors: [Color(hex: 0x1E2A4A), Sov.surface], center: .center, startRadius: 0, endRadius: 500))
        } else {
            // A paged view: a swipe past either end stays there, it never wraps round.
            TabView(selection: $index) {
                ForEach(Array(games.enumerated()), id: \.element.id) { i, game in
                    Slide(game: game, system: library.system(game.system), wide: wide) { onDetails(game) }
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: games.count > 1 ? .always : .never))
            .frame(maxWidth: .infinity)
            .aspectRatio(wide ? 16 / 6.3 : 0.9, contentMode: .fit)
            .task(id: [index, games.count, held ? 1 : 0]) {
                guard let next = HeroCarousel.next(after: index, count: games.count, held: held) else { return }
                // A cancelled sleep is a swipe or a panel opening: this task starts again for it.
                try? await Task.sleep(for: HeroCarousel.advance)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.7)) { index = next }
            }
        }
    }
}

/// One featured game: its screenshot (else its box art, blurred, behind a sharp copy), faded into
/// the page at its foot and reaching under an iPad's sidebar, its title, the system's full name,
/// what is known of it, and Details.
private struct Slide: View {
    let game: Game
    let system: SystemSummary?
    let wide: Bool
    let onDetails: () -> Void

    var body: some View {
        let short = system?.short ?? game.system.uppercased()
        ZStack(alignment: .bottomLeading) {
            backdrop
            // Outlined, so every line reads over any picture.
            VStack(alignment: .leading, spacing: 0) {
                OutlinedText(text: game.title, font: .system(size: wide ? 44 : 30, weight: .black), lineLimit: 2, reach: 2)
                if let system {
                    OutlinedText(text: system.name, font: .system(size: 18, weight: .semibold), lineLimit: 1, reach: 1.5)
                        .padding(.top, 4)
                }
                if !game.byline.isEmpty {
                    OutlinedText(text: game.byline, colour: Sov.slate300, font: .system(size: 14), lineLimit: 1, reach: 1.5)
                        .padding(.top, 8)
                }
                if let description = game.description {
                    OutlinedText(text: description, colour: Sov.slate300, font: .system(size: 14), lineLimit: wide ? 3 : 2,
                                 lineSpacing: 7, reach: 1.5)
                        .padding(.top, 12)
                }
                HStack(spacing: 8) {
                    // The game's panel, here over Home: details never take the player away.
                    Button(action: onDetails) { Label("Details", systemImage: "info.circle") }.buttonStyle(.sov(.light))
                    if let system {
                        NavigationLink(value: Route.system(system, open: nil)) {
                            Label("More \(short) games", systemImage: "square.grid.2x2")
                        }
                        .buttonStyle(.sov(.glass))
                    }
                }
                .padding(.top, 20)
            }
            .frame(maxWidth: 672, alignment: .leading)
            // High enough that the rows below never crowd it.
            .padding(.leading, wide ? 48 : 24).padding(.trailing, 48).padding(.bottom, wide ? 112 : 80)
        }
        .clipped()
    }

    /// The artwork, dark under the copy on the left, faded out at its foot with a mask (the
    /// page shows through, not an edge), and carried on under an iPad's sidebar.
    private var backdrop: some View {
        ZStack {
            ZStack {
                tile(system?.accent ?? Sov.accent, mix: 0.25)
                if game.image != nil {
                    RemoteImage(path: game.image)
                } else if game.thumb != nil {
                    RemoteImage(path: game.thumb).blur(radius: 24).opacity(0.5).scaleEffect(1.1)
                    if wide {
                        HStack {
                            Spacer()
                            RemoteImage(path: game.cover ?? game.thumb, contentMode: .fit)
                                .aspectRatio(3 / 4, contentMode: .fit)
                                .frame(maxHeight: .infinity)
                                .padding(.vertical, 40)
                                .padding(.trailing, 64)
                        }
                    }
                }
            }
            .underSidebar()
            LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0), .init(color: .black.opacity(0.35), location: 0.5),
                                   .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
        }
        .fadeOut()
    }
}

private extension View {
    /// Carries the artwork on under an iPad's sidebar (iOS 26's background extension); before
    /// iOS 26, and on an iPhone, the artwork stops at the page's edge.
    @ViewBuilder func underSidebar() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            backgroundExtensionEffect()
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// A titled, horizontally scrolling row.
private struct HomeRow<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: title, symbol: symbol).padding(.horizontal, onTV(24, tv: 60))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: onTV(16, tv: 40)) { content() }
                    .padding(.horizontal, onTV(24, tv: 60)).padding(.vertical, onTV(12, tv: 30))
            }
        }
    }
}

/// A game: box art (portrait), or where the player left off (landscape, `wide`). It opens the
/// game's panel on its system's page, unless it is given `onOpen` (Home opens its own).
struct GameCard: View {
    @Environment(Library.self) private var library
    let game: Game
    let wide: Bool
    /// What a tap does instead of opening the game's panel on its system's page (Home's cards open
    /// its own panels; Search's go to the system's page).
    var onOpen: (() -> Void)?
    @State private var covered = false

    var body: some View {
        let system = library.system(game.system)
        if let onOpen {
            Button(action: onOpen) { card(system) }.cardButtonStyle()
        } else {
            NavigationLink(value: system.map { Route.system($0, open: game.id) }) { card(system) }.cardButtonStyle()
        }
    }

    private func card(_ system: SystemSummary?) -> some View {
        let short = system?.short ?? game.system.uppercased()
        return VStack(alignment: .leading, spacing: 8) {
            ZStack {
                // Only the Continue row shows where the player left off; the others show box art.
                if wide, let shot = game.autoSave?.screenshotUrl {
                    Color.black
                    RemoteImage(path: shot, contentMode: .fit, pixelated: true)
                } else {
                    if !covered {
                        tile(system?.accent ?? Sov.accent)
                        Text(short).font(.system(size: 28, weight: .black)).foregroundStyle(.white.opacity(0.8))
                    }
                    RemoteImage(path: game.imageSmall ?? game.thumb, contentMode: wide ? .fill : .fit) { loaded in
                        if wide { covered = loaded }
                    }
                }
            }
            .aspectRatio(wide ? 16 / 9 : 3 / 4, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(game.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Sov.slate100).lineLimit(1)
                // The system's full name ("Super Nintendo · 24 minutes ago"), cut short to fit.
                let ago = wide ? game.lastPlayedAt.map { " · " + formatAgo(GameIndex.playedAt($0), now: Int64(Date().timeIntervalSince1970)) } ?? "" : ""
                releaseLine(game.release, (system?.name ?? short) + ago, first: false)
                    .font(.system(size: 12)).foregroundStyle(Sov.slate400).lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .frame(width: onTV(wide ? 288 : 160, tv: wide ? 460 : 250))
    }
}

private struct SystemCard: View {
    let system: SystemSummary

    var body: some View {
        NavigationLink(value: Route.system(system, open: nil)) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    tile(system.accent, mix: 0.35)
                    Text(system.short).font(.system(size: 36, weight: .black)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let badge = system.badge {
                        Text(badge).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                    }
                }
                .frame(width: onTV(224, tv: 340), height: onTV(128, tv: 194))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.1), lineWidth: 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text(system.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Sov.slate100).lineLimit(1)
                    Text("\(system.manufacturer) · \(String(system.year)) · \(system.gameCount) game\(system.gameCount == 1 ? "" : "s")")
                        .font(.system(size: 12)).foregroundStyle(Sov.slate400).lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .frame(width: onTV(224, tv: 340))
        }
        .cardButtonStyle()
    }
}

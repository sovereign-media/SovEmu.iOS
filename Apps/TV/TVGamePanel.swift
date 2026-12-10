// The Apple TV's game panel and collections drawer, as SovEmu.Android's `GamePanel`
// (`:common:feature` SystemParts.kt) and `CollectionsDrawer` (Collections.kt) on its TV app. The
// iPhone and iPad draw theirs in Apps/Shared (SystemView.swift's `GamePanel`, SearchView.swift's
// `CollectionsSheet`).
import SovEmuKit
import SwiftUI


/// A game's details in a panel on the right edge, over the grid: artwork (and its video snap),
/// facts, Continue / Start over or Play, the favourite, collections and patch, the description,
/// saves to start from and play history. It takes the focus when it opens (Continue, else Play)
/// and keeps it until Menu closes it. The remote reads on past the last button: each paragraph
/// of the description and the history take the focus in turn (`TVReadable`), and back on the
/// first buttons the title shows again.
struct TVGamePanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let game: Game
    let system: SystemSummary
    let slots: [SaveSlot]
    let patches: [GamePatch]
    let notice: String?
    /// Counts the collections drawer's closings: each sends the focus back to Collections.
    var backToCollections = 0
    let onPlay: (Start) -> Void
    let onFavourite: () -> Void
    let onCollections: () -> Void
    let onPatch: (GamePatch?) -> Void
    let onClose: () -> Void

    private enum Focus: Hashable { case first, startOver, collections }
    @FocusState private var focus: Focus?

    var body: some View {
        // The auto save comes with the game, so Continue never waits on the saves request.
        let auto = game.autoSave != nil || slots.contains { $0.slot == autoSlot }
        VStack(spacing: 0) {
            TVPanelArt(game: game, system: system)
                .overlay(alignment: .topTrailing) { TVPanelClose() }
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16 * dp) {
                    facts.id(Self.top)
                    HStack(spacing: 8 * dp) {
                        if auto {
                            TVSovButton("Continue", symbol: "play.fill") { onPlay(.continue) }
                                .focused($focus, equals: .first)
                            TVSovButton("Start over", symbol: "arrow.counterclockwise", variant: .outline) { onPlay(.new) }
                                .focused($focus, equals: .startOver)
                        } else {
                            TVSovButton("Play", symbol: "play.fill") { onPlay(.new) }
                                .focused($focus, equals: .first)
                        }
                    }
                    HStack(spacing: 8 * dp) {
                        TVSovButton(game.favourite ? "Favourite" : "Add to favourites",
                                    symbol: game.favourite ? "heart.fill" : "heart", variant: .outline, large: false,
                                    iconTint: game.favourite ? Sov.red300 : nil, action: onFavourite)
                        TVSovButton("Collections", symbol: "text.badge.plus", variant: .outline, large: false,
                                    action: onCollections)
                            .focused($focus, equals: .collections)
                    }
                    // Select, again and again, steps through the original and each patch: one
                    // button, no menu to navigate on a remote.
                    if !patches.isEmpty {
                        TVSovButton("Patch: \(game.patch ?? "Original")", symbol: "doc.badge.gearshape",
                                    variant: .outline, large: false) { onPatch(nextPatch(patches, after: game.patch)) }
                    }
                    if let notice { Text(notice).font(.sov(14 * dp)).foregroundStyle(Sov.red300) }
                    if let description = game.description {
                        // A paragraph at a time, so each is a step for the remote.
                        ForEach(Array(paragraphs(description).enumerated()), id: \.offset) { _, paragraph in
                            TVReadable {
                                Text(paragraph).font(TVType.body).foregroundStyle(Sov.slate300).lineSpacing(TVType.bodySpacing)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !slots.isEmpty {
                        VStack(alignment: .leading, spacing: 8 * dp) {
                            TVEyebrow("Start from a save")
                            FlowLayout(spacing: 10 * dp, lineSpacing: 10 * dp) {
                                ForEach(slots.sorted { $0.slot < $1.slot }, id: \.slot) { save in
                                    TVSaveThumb(save: save) { onPlay(.fromSlot(save.slot)) }
                                }
                            }
                        }
                    }
                    TVReadable { history }
                }
                .padding(.horizontal, 24 * dp)
                .padding(.top, 8 * dp)
                .padding(.bottom, 24 * dp)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: focus) { _, now in
                // Back on the first buttons, the title above them shows again: tvOS scrolls only
                // as far as the focus needs, which leaves it above the panel.
                guard now == .first || now == .startOver else { return }
                DispatchQueue.main.async { withAnimation(motion(.easeOut(duration: 0.25), reduced: reduceMotion)) { proxy.scrollTo(Self.top, anchor: .top) } }
            }
            }
        }
        .tvSidePanelChrome(onClose: onClose)
        .onAppear { DispatchQueue.main.async { focus = .first } }
        .onChange(of: game.id) { DispatchQueue.main.async { focus = .first } }
        .onChange(of: backToCollections) { DispatchQueue.main.async { focus = .collections } }
    }

    /// The top of the panel's list, to scroll back to.
    private static let top = "top"

    /// The title, its release and tags, the facts under them and the ESRB badge beside.
    private var facts: some View {
        HStack(alignment: .top, spacing: 16 * dp) {
            VStack(alignment: .leading, spacing: 0) {
                Text(game.title).font(.sov(24 * dp, .black)).foregroundStyle(.white).lineSpacing(4 * dp) // 24/28
                    .fixedSize(horizontal: false, vertical: true)
                if let release = game.release {
                    Text(release).font(.sov(14 * dp, .medium)).foregroundStyle(Sov.amber200).padding(.top, 4 * dp)
                }
                if !game.tags.isEmpty {
                    Text(game.tags.joined(separator: " · ")).font(.sov(12 * dp)).foregroundStyle(Sov.slate500)
                        .padding(.top, 4 * dp)
                }
                FlowLayout(spacing: 16 * dp, lineSpacing: 4 * dp) {
                    if let year = game.year { TVFact(symbol: "calendar", text: year) }
                    if let maker = game.developer ?? game.publisher { TVFact(symbol: "building.2", text: maker) }
                    if let genre = game.genre { TVFact(symbol: "tag", text: genre) }
                    if let most = maxPlayers(game.players) {
                        TVFact(symbol: "person.2", text: most == 1 ? "1 player" : "\(game.players ?? "") players")
                    }
                    if game.discs > 1 { TVFact(symbol: partSymbol(game.partKind), text: "\(game.discs) discs") }
                    if let stars = formatRating(game.rating) { TVFact(symbol: "star", text: stars) }
                    if !game.modes.isEmpty { TVFact(symbol: "gamecontroller", text: game.modes.joined(separator: ", ")) }
                    if !game.series.isEmpty { TVFact(symbol: "books.vertical", text: game.series.joined(separator: ", ")) }
                    if !game.themes.isEmpty { TVFact(symbol: "sparkles", text: game.themes.joined(separator: ", ")) }
                }
                .padding(.top, 12 * dp)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let esrb = game.esrb, let url = game.esrbBadgeUrl { EsrbBadge(rating: esrb, url: url, height: 56 * dp) }
        }
    }

    private var history: some View {
        let now = Int64(Date().timeIntervalSince1970)
        let played = game.playCount > 0
            ? "Played \(game.playCount)× · last \(formatAgo(GameIndex.playedAt(game.lastPlayedAt), now: now))" : "Not played yet"
        return VStack(alignment: .leading, spacing: 12 * dp) {
            Rectangle().fill(Sov.hairline).frame(height: 1 * dp)
            Text("\(played) · \(game.path) · \(formatSize(game.size))").font(.sov(12 * dp)).foregroundStyle(Sov.slate500)
        }
        .padding(.top, 4 * dp)
    }
}

/// The description's paragraphs: its blank-line breaks (a single newline stays inside one).
private func paragraphs(_ text: String) -> [String] {
    text.components(separatedBy: "\n\n")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
}

/// Text the remote can stop on, faintly lit while it has the focus, so the focus (and the panel's
/// scroll with it) reaches text past the last button and comes back up through it.
private struct TVReadable<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @FocusState private var focused: Bool

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6 * dp, style: .circular).fill(focused ? Sov.focusFill : .clear).padding(-6 * dp))
            .focusable()
            .focused($focused)
            .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// The panel's picture: the system's tile and badge under the game's artwork, its video snap over
/// them after a moment, and the box cover inset bottom left when the artwork is a screen.
private struct TVPanelArt: View {
    let game: Game
    let system: SystemSummary

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle().fill(tile(system.accent))
            Text(system.short).font(.sov(60 * dp, .black)).foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A vertical screenshot (an upright arcade game) would leave a strip of itself if it
            // filled the panel: it is shown whole, over a blur of itself (SovEmu.Web's GamePanel).
            let upright = game.image != nil && (game.imageAspect ?? 4 / 3) < 1
            if upright { RemoteImage(path: game.image).blur(radius: 24).scaleEffect(1.1) }
            RemoteImage(path: game.image ?? game.cover ?? game.thumb, contentMode: game.image != nil && !upright ? .fill : .fit)
            // Muted: the menus' music plays on.
            if game.video != nil { VideoSnap(path: game.video) }
            VStack(spacing: 0) {
                Color.clear
                LinearGradient(colors: [.clear, Sov.surface.opacity(0.8)], startPoint: .top, endPoint: .bottom)
            }
            if game.image != nil, let cover = game.cover ?? game.thumb {
                GeometryReader { proxy in
                    RemoteImage(path: cover, contentMode: .fit)
                        .frame(width: proxy.size.height * 0.5 * (game.thumbAspect ?? defaultBoxAspect),
                               height: proxy.size.height * 0.5)
                        .clipShape(RoundedRectangle(cornerRadius: 6 * dp, style: .circular))
                        .padding(.leading, 20 * dp).padding(.bottom, 12 * dp)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipped()
    }
}

/// A save, as a button that starts the game from it: its screenshot, slot and age. Focused, the
/// screenshot gets the focus halo and a play mark.
private struct TVSaveThumb: View {
    let save: SaveSlot
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) { EmptyView() }
            .buttonStyle(TVSaveStyle(save: save))
    }
}

private struct TVSaveStyle: ButtonStyle {
    let save: SaveSlot

    func makeBody(configuration: Configuration) -> some View { TVSaveBody(save: save) }
}

private struct TVSaveBody: View {
    let save: SaveSlot
    @Environment(\.isFocused) private var focused

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6 * dp, style: .circular)
        VStack(alignment: .leading, spacing: 4 * dp) {
            // At the shape the player shows it, the raw frame stretched to it (SovEmu.Web's).
            let aspect = save.screenshotAspect ?? 4 / 3
            ZStack {
                SaveShot(path: save.screenshotUrl, aspect: aspect)
                if focused {
                    Color.black.opacity(0.35)
                    Image(systemName: "play.fill").decorative().font(.sov(22 * dp)).foregroundStyle(.white)
                }
            }
            .aspectRatio(aspect, contentMode: .fit)
            .background(.black)
            .clipShape(shape)
            .overlay { if !focused { shape.strokeBorder(Sov.hairline, lineWidth: 1 * dp) } }
            .focusHalo(focused, corner: 6 * dp)
            Text(save.slot == autoSlot ? "Auto save" : "Slot \(save.slot)").font(.sov(12 * dp, .semibold))
                .foregroundStyle(focused ? .white : Sov.slate300)
            Text(formatAgo(Int64(save.savedAt), now: Int64(Date().timeIntervalSince1970))).font(.sov(11 * dp))
                .foregroundStyle(Sov.slate500)
        }
        .frame(width: 112 * dp)
    }
}

// MARK: - Collections

/// A game's collections, in a drawer from the right (as the filters): each of this user's
/// collections as a toggle that puts the game in it or takes it out, and a field to make a new
/// one with the game in it. Home follows every change. Menu closes it.
struct TVCollectionsDrawer: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    let game: Game
    let onClose: () -> Void
    @State private var choices: [CollectionChoice]?
    @State private var error: String?
    @State private var name = ""

    private enum Focus: Hashable { case first, field }
    @FocusState private var focus: Focus?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TVDrawerHeader(symbol: "folder.badge.person.crop", title: "Collections")
            ScrollView {
                VStack(alignment: .leading, spacing: 20 * dp) {
                    Text(game.title).font(.sov(14 * dp)).foregroundStyle(Sov.slate300)
                    if let choices {
                        if choices.isEmpty {
                            Text("No collections yet: name one below to start it with this game.")
                                .font(.sov(14 * dp)).foregroundStyle(Sov.slate500)
                        } else {
                            VStack(alignment: .leading, spacing: 8 * dp) {
                                ForEach(Array(choices.enumerated()), id: \.element.id) { i, c in
                                    if i == 0 {
                                        TVToggleRow(title: c.name, on: c.member) { toggle(c) }.focused($focus, equals: .first)
                                    } else {
                                        TVToggleRow(title: c.name, on: c.member) { toggle(c) }
                                    }
                                }
                            }
                        }
                    } else if error == nil {
                        Text("Loading…").font(.sov(14 * dp)).foregroundStyle(Sov.slate500)
                    }
                    VStack(alignment: .leading, spacing: 8 * dp) {
                        TVEyebrow("New collection")
                        TVTextBox(label: "Name", text: $name, onSubmit: create)
                            .focused($focus, equals: .field)
                            .onChange(of: name) { _, now in if now.count > 64 { name = String(now.prefix(64)) } }
                        TVSovButton("Create", symbol: "folder.badge.plus", variant: .outline, large: false, action: create)
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let error { Text(error).font(.sov(14 * dp)).foregroundStyle(Sov.red300) }
                }
                .padding(24 * dp)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .tvDrawerChrome(onClose: onClose)
        .task(id: game.id) {
            do {
                choices = try await model.api?.collectionChoices(gameId: game.id)
            } catch {
                self.error = "Could not load the collections: \(error.localizedDescription)"
            }
            // Once loaded: the first collection, or the field when there are none yet.
            focus = (choices ?? []).isEmpty ? .field : .first
        }
    }

    private func toggle(_ c: CollectionChoice) {
        let member = !c.member
        choices = choices?.map { $0.id == c.id ? CollectionChoice(id: $0.id, name: $0.name, member: member) : $0 }
        Task {
            do {
                try await model.api?.setInCollection(collectionId: c.id, gameId: game.id, member: member)
                error = nil
                library.collectionsChanged()
            } catch {
                choices = choices?.map { $0.id == c.id ? CollectionChoice(id: $0.id, name: $0.name, member: !member) : $0 }
                self.error = "Could not change \(c.name): \(error.localizedDescription)"
            }
        }
    }

    private func create() {
        // The field is cleared at once, so the value is taken first.
        let wanted = name.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty, let api = model.api else { return }
        name = ""
        Task {
            do {
                let id = try await api.createCollection(name: wanted)
                try await api.setInCollection(collectionId: id, gameId: game.id, member: true)
                error = nil
                choices = ((choices ?? []) + [CollectionChoice(id: id, name: wanted, member: true)])
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                library.collectionsChanged()
            } catch {
                name = wanted
                self.error = "Could not create the collection: \(error.localizedDescription)"
            }
        }
    }
}

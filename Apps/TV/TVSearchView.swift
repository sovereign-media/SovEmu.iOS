// Search on the TV, as Sovereign's TV search: the page's title on the wordmark's line, a field
// (Select opens tvOS's keyboard) and the line saying why there is nothing, then a row per system
// with a match (the server's order, the best match's system first), each Home's row of portrait
// game cards; one opens its system with its panel open. The asking is `SearchView`'s, shared with
// the iPhone and iPad. SovEmu.Android's TV app (`feature-tv`'s `ui/Search.kt`) is its counterpart.
import SovEmuKit
import SwiftUI


struct TVSearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    /// The Search tab's way back: a result opens its system's page with its panel open.
    @Binding var path: [Route]
    /// Kept with the screen, so Back from a system shows the same results.
    @State private var query = ""
    @State private var results: Load<[SearchGroup]>?
    @Environment(\.brandLine) private var brandLine
    @FocusState private var focus: LaunchFocus?
    /// The rows' cards, keyed `system:id` as Home's are.
    @FocusState private var card: String?
    /// The field takes the focus once, as the section opens (Android's `initial`); coming back
    /// from a result, the focus stays where tvOS restores it.
    @State private var arrived = false

    var body: some View {
        ScrollView {
            // The header and every row 40 dp apart, as Android's list.
            VStack(alignment: .leading, spacing: 40 * dp) {
                VStack(alignment: .leading, spacing: 16 * launchDp) {
                    // The heading on the wordmark's line; the field under it.
                    Text("Search").font(TVType.screenTitle).foregroundStyle(.white)
                        .onBrandLine(brandLine, leading: pageEdge, fallback: 40 * launchDp)
                    LaunchInput(placeholder: "Search every system: titles, makers, genres", text: $query, keyboard: .default,
                                focus: $focus, tag: .search)
                        .frame(maxWidth: 640 * launchDp)
                        .onChange(of: query) { _, typed in if typed.count > 100 { query = String(typed.prefix(100)) } }
                    Text(SearchView.summary(results) ?? " ")
                        .font(TVType.body)
                        .foregroundStyle(SearchView.isFailure(results) ? Sov.red300 : Sov.slate400)
                }
                .padding(.horizontal, pageEdge)
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
                // A row per system, as Home's: each row is its own focus section, so left and right
                // stay in a row and up and down move between rows (and from the field to the first).
                VStack(alignment: .leading, spacing: 40 * dp) {
                    ForEach(results?.value ?? []) { group in
                        TVHomeRow(title: library.system(group.system)?.name ?? group.system.uppercased(),
                                  symbol: "gamecontroller") {
                            ForEach(group.games) { game in
                                TVGameCard(game: game, wide: false, focus: $card, key: "\(group.system):\(game.id)") {
                                    if let system = library.system(game.system) {
                                        path.append(.system(system, open: game.id))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 112 * launchDp)
        }
        .scrollClipDisabled()
        // As the system page's: the heading measures from the screen's top, where the wordmark is.
        .ignoresSafeArea()
        // No fill of its own: the dock's frame draws the surface and the admin's background
        // behind every page, as Android TV's `NavFrame`.
        .toolbar(.hidden, for: .navigationBar)
        .task(id: query) { results = await SearchView.search(query, api: model.api) ?? results }
        .task {
            // Choosing Search in the dock lands in its field, as Android's: the dock still has
            // the focus as the page appears.
            guard !arrived else { return }
            arrived = true
            try? await Task.sleep(for: .milliseconds(150))
            focus = .search
        }
    }
}

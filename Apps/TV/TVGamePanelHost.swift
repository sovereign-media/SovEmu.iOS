// A game's panel wherever it opens on the Apple TV (a system's page, and Home's details), as
// SovEmu.Android's `GamePanelHost` (`:common:feature` GamePanelHost.kt) with its
// `GamePanelLoader`: the panel, the saves and patches it shows, the collections drawer it opens,
// and a line when a change fails.
import SovEmuKit
import SwiftUI

/// `TVGamePanel` for `game`, with what it needs from the server: its patches, and its saves after
/// a pause (moving quickly through games does not ask for each), asked for again when the patch
/// changes (a patched game's saves are its own). Collections opens its drawer over the panel.
///
/// Full height and as wide as the screen, the panel on its right: put it over the page, behind a
/// scrim of the caller's (the caller animates both in and out).
struct TVGamePanelHost: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.playGame) private var play
    let game: Game
    let system: SystemSummary
    let onClose: () -> Void

    @State private var slots: [SaveSlot] = []
    @State private var patches: [GamePatch] = []
    @State private var notice: String?
    @State private var collectionsOpen = false
    /// Counts the collections drawer's closings: each sends the focus back to the panel's button.
    @State private var backToCollections = 0

    var body: some View {
        ZStack(alignment: .trailing) {
            TVGamePanel(
                game: game, system: system, slots: slots, patches: patches, notice: notice,
                backToCollections: backToCollections,
                onPlay: { start in play(system, game, start) },
                onFavourite: {
                    Task { notice = await library.setFavourite(game, !game.favourite).map { "Could not change favourites: \($0)" } }
                },
                onCollections: { collectionsOpen = true },
                onPatch: { patch in
                    Task { notice = await library.setPatch(game, patch).map { "Could not change the patch: \($0)" } }
                },
                onClose: onClose)
                .disabled(collectionsOpen)
            if collectionsOpen {
                Color.black.opacity(0.6).ignoresSafeArea().transition(.opacity)
                TVCollectionsDrawer(game: game) {
                    collectionsOpen = false
                    backToCollections += 1
                }
                .transition(.move(edge: .trailing))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.25), value: collectionsOpen)
        .task(id: game.id) {
            patches = []
            slots = []
            notice = nil
            collectionsOpen = false
            guard let api = model.api else { return }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            // Either failing leaves its list empty: the panel still plays the game.
            async let p = try? api.patches(gameId: game.id)
            async let s = try? api.saves(gameId: game.id)
            patches = await p ?? []
            slots = await s ?? []
        }
        .onChange(of: game.patch) {
            guard let api = model.api else { return }
            let id = game.id
            // A failure keeps no saves: the panel offers Play from the start.
            Task { slots = (try? await api.saves(gameId: id)) ?? [] }
        }
    }
}

// A game's panel wherever it opens on an iPhone or iPad (a system's page, and Home's details), as
// SovEmu.Android's `GamePanelHost` (`:common:feature` GamePanelHost.kt) with its
// `GamePanelLoader`. The Apple TV's is Apps/TV/TVGamePanelHost.swift.
import SovEmuKit
import SwiftUI

/// `GamePanel` for `game`, with what it needs from the server: its patches, and its saves after a
/// pause (moving quickly through games does not ask for each), asked for again when the patch
/// changes (a patched game's saves are its own). Collections opens its sheet. Put it in a
/// `sidePanel`.
struct GamePanelHost: View {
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

    var body: some View {
        GamePanel(
            game: game, system: system, slots: slots, patches: patches, notice: notice,
            onPlay: { start in play(system, game, start) },
            onFavourite: {
                Task { notice = await library.setFavourite(game, !game.favourite).map { "Could not change favourites: \($0)" } }
            },
            onCollections: { collectionsOpen = true },
            onPatch: { patch in
                Task { notice = await library.setPatch(game, patch).map { "Could not change the patch: \($0)" } }
            },
            onClose: onClose)
            // Another game opens at its top, its title in view.
            .id(game.id)
            .sheet(isPresented: $collectionsOpen) {
                CollectionsSheet(game: game).presentationDetents([.medium, .large])
            }
            .task(id: game.id) {
                patches = []
                slots = []
                notice = nil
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

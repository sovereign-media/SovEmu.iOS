// What both apps show at the top: the server check, sign-in or the app, the menu music (each new
// track named in a toast at the bottom left) and the player over everything. Each app gives its
// own `ConnectView` (sign-in) and `MainView` (the signed-in app's navigation).
import SwiftUI
import SovEmuKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var phase
    @State private var checked = false
    @State private var playing: PlayRequest?
    @State private var music = MenuMusic()
    /// The track that started last, for the toast: `key` new for each start.
    @State private var nowPlaying: (key: Int, track: MenuTrack)?
    /// The controllers, for every game and for the Account screen's *Controllers*: one for the
    /// app's life, as SovEmu.Android's activity's, so a player chosen there holds in the games.
    @State private var controller = Controller()

    var body: some View {
        ZStack {
            if !checked {
                ProgressView()
            } else if !model.signedIn {
                ConnectView()
            } else {
                MainView()
                    .environment(\.playGame, PlayAction { system, game, start in playing = PlayRequest(system: system, game: game, start: start) })
                    .environment(\.controller, controller)
            }
            // A CRT look over the menus, always, as on Android (which has no setting for it); never
            // over a game, whose stream is the console's own picture.
            if playing == nil { Scanlines() }
            // Bottom left.
            if let now = nowPlaying, settings.music, model.signedIn, playing == nil {
                NowPlayingToast(track: now.track)
                    .id(now.key)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .allowsHitTesting(false)
            }
        }
        // Here rather than at the app's scene: this view draws again when someone signs in, so
        // what loads from the server gets the client that signed in (`AppModel.api` itself is
        // not observed).
        .environment(\.api, model.api)
        .fullScreenCover(item: $playing) { request in
            PlayerView(system: request.system, game: request.game, start: request.start, controller: controller,
                       systems: library.systemList) {
                playing = nil
            }
            .onDisappear { library.played(request.system.id) }
            // Only the player ends the game (its menu's Quit): never tvOS's Back on the cover.
            .interactiveDismissDisabled()
        }
        .task {
            // Ask how to sign in first, each launch the server answers; offline, the stored
            // answer stands.
            if model.api != nil { _ = try? await model.refreshBootstrap() }
            // A stored refresh token is a sign-in; asking who we are refreshes it, and ends it
            // if the server no longer honours it. Offline, stay signed in: the next screen says
            // what is wrong.
            if let api = model.api, api.isSignedIn {
                do {
                    if try await api.status().user == nil { await model.signOut() }
                } catch let error as APIError where error.isUnauthenticated {
                    model.signedIn = false
                } catch {}
            }
            checked = true
            if model.signedIn {
                library.refresh()
                await model.nameDevice()
            }
            music.onTrack = { track in nowPlaying = ((nowPlaying?.key ?? 0) + 1, track) }
        }
        .onChange(of: model.signedIn) { _, signedIn in
            library.clear()
            update()
            if signedIn {
                library.refresh()
                Task { await model.nameDevice() }
            }
        }
        .onAppear(perform: update)
        .onChange(of: playing == nil) { update() }
        .onChange(of: phase) { update() }
        .onChange(of: settings.music) { update() }
        .onChange(of: settings.musicVolume, initial: true) { music.volume = settings.musicVolume }
    }

    /// Music in the menus, never over a game (which has its own sound). The screen is kept awake
    /// by the player, only while a game plays (`PlayerView`): in the menus the system's own
    /// screensaver and sleep take over.
    private func update() {
        let menus = playing == nil
        model.playing = !menus
        music.api = model.signedIn ? model.api : nil
        music.play(settings.music && menus && phase == .active)
    }
}

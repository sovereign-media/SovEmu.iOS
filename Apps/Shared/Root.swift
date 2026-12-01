// What both apps show at the top: the server check, sign-in or the app, the screensaver, the
// menu music (each new track named in a toast at the top left) and the player over everything. Each app gives its own `ConnectView` (sign-in) and
// `MainView` (the signed-in app's navigation).
import SwiftUI
import SovEmuKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var phase
    @State private var checked = false
    @State private var playing: PlayRequest?
    @State private var idle = IdleWatcher()
    @State private var screensaver = false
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
            if screensaver && model.signedIn && playing == nil {
                ScreensaverView {
                    screensaver = false
                    idle.touched()
                }
                .transition(.opacity)
            }
            // Bottom left; over the screensaver, above its game's bar.
            if let now = nowPlaying, settings.music, model.signedIn, playing == nil {
                NowPlayingToast(track: now.track)
                    .id(now.key)
                    .padding(.bottom, screensaver ? ScreensaverView.barHeight : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: screensaver)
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
            idle.install()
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
        // The screensaver, after the chosen minutes without input in the menus.
        .task(id: settings.screensaverMinutes) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                let minutes = settings.screensaverMinutes
                if minutes > 0, model.signedIn, playing == nil, !screensaver,
                   Date().timeIntervalSince(idle.lastInput) >= Double(minutes * 60) {
                    screensaver = true
                }
            }
        }
        .onAppear(perform: update)
        .onChange(of: playing == nil) { update() }
        .onChange(of: screensaver) { update() }
        .onChange(of: phase) { update() }
        .onChange(of: settings.music) { update() }
        .onChange(of: settings.screensaverMinutes) { update() }
    }

    /// Music in the menus and over the screensaver (whose videos are silent; a game has its own
    /// sound), and the screen kept awake while a game plays, or in the menus while a screensaver
    /// will come.
    private func update() {
        let menus = playing == nil
        model.playing = !menus
        music.api = model.signedIn ? model.api : nil
        music.play(settings.music && menus && phase == .active)
        UIApplication.shared.isIdleTimerDisabled = !menus || (settings.screensaverMinutes > 0 && model.signedIn)
        if menus { idle.touched() }
    }
}

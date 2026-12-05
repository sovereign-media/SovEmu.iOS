import SwiftUI
import SovEmuKit

/// The account and the app's settings, as the other clients' account menu.
struct AccountView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                LabeledContent("Signed in as", value: library.user?.username ?? "…")
                LabeledContent("Server", value: model.serverURL)
            }
            Section {
                Toggle(isOn: $settings.music) { Label("Music", systemImage: "music.note") }
                if settings.music {
                    LabeledContent {
                        Slider(value: $settings.musicVolume, in: 0...1, step: MusicVolume.step)
                            .frame(maxWidth: 200)
                        Text(MusicVolume.label(settings.musicVolume)).monospacedDigit()
                    } label: {
                        Label("Music volume", systemImage: "speaker.wave.2")
                    }
                }
                NavigationLink {
                    DisplayFiltersView()
                } label: {
                    Label("Display filters", systemImage: "tv")
                }
            } footer: {
                Text("Music follows the silent switch.")
            }
            Section {
                // A TV signs itself in with a code; this approves one from here.
                NavigationLink {
                    SignInTVView()
                } label: {
                    Label(TvSignIn.title, systemImage: "tv")
                }
            }
            Section {
                Button(role: .destructive) {
                    Task { await model.signOut() }
                } label: {
                    Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        }
        .plainListBackground()
        .background(Sov.surface)
        .navigationTitle(library.user?.username ?? "Account")
    }
}

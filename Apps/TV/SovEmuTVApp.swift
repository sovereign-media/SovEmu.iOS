// The Apple TV app: SovEmu.Android's TV app (`:apps:androidtv`, `:common:feature-tv`) drawn
// the tvOS way, over SovEmuKit and Apps/Shared (the same screens as the iPhone and iPad app
// wherever a TV shows them alike). Its own here: sign-in, the sidebar and the Account screen.
import SwiftUI
import SovEmuKit
import UIKit

@main
struct SovEmuTVApp: App {
    /// The accounts (several, on several servers), which drive `model` for the shared screens.
    @State private var session: TVSession
    @State private var library: Library
    @State private var settings = AppSettings()

    init() {
        // The text cursor in the accent, as Android's fields draw it: tvOS's text fields are
        // UIKit's, and SwiftUI's `.tint` never reaches their cursor (it stayed the system's).
        UITextField.appearance().tintColor = UIColor(Sov.accent)
        UISearchBar.appearance().tintColor = UIColor(Sov.accent)
        let session = TVSession()
        let model = session.model
        _session = State(initialValue: session)
        _library = State(initialValue: Library(api: { [weak model] in model?.api }, signedOut: { [weak session] in session?.unauthenticated() }))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .launchScreens(session)
                .environment(session)
                .environment(session.model)
                .environment(library)
                .environment(settings)
                .preferredColorScheme(.dark)
                .tint(Sov.accent)
                // Roboto for text that sets no font of its own, so none falls back to San Francisco.
                .font(.sov(.body))
        }
    }
}

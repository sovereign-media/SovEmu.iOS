// The account's "Display filters" screen's state, on the phone (`DisplayFiltersView`) and the TV
// (the Account screen's Settings): every system's filter, changed there for every client. SovEmu.Web's
// and SovEmu.Android's display filter settings; the in-game menu changes one system's the same way.
import SovEmuKit
import SwiftUI

@MainActor
@Observable
final class DisplayFilterSettings {
    /// Nil until the list has loaded.
    private(set) var filters: DisplayFilters?
    /// Why the list could not be loaded, or a change kept.
    private(set) var error: String?

    /// Asked again each time the screen opens, as the spec says: another client may have changed it.
    func load(_ api: SovEmuAPI?) async {
        guard let api else { return }
        do {
            filters = try await api.displayFilters()
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = "Could not load the display filters: \(error.localizedDescription)"
        }
    }

    /// Shown at once; put back as it was when the server does not keep it.
    func set(_ filter: DisplayFilter, for system: String, api: SovEmuAPI?) async {
        guard let api, var next = filters else { return }
        let before = next
        next.set(filter, for: system)
        filters = next
        do {
            try await api.setDisplayFilter(system: system, filter: filter)
            error = nil
        } catch {
            filters = before
            self.error = "Could not keep the display filter: \(error.localizedDescription)"
        }
    }
}

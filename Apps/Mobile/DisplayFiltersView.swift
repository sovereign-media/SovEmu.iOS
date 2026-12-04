import SovEmuKit
import SwiftUI

/// *Display filters* (the account): how each system in the library is drawn, the six filters in
/// the spec's order (SovEmu's docs/DISPLAY_FILTERS.md). A change is kept on the server for every
/// client, as the in-game menu's.
struct DisplayFiltersView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var settings = DisplayFilterSettings()

    var body: some View {
        Form {
            if let error = settings.error {
                Section { Text(error).foregroundStyle(.red).font(.sov(.callout)) }
            }
            Section {
                if let filters = settings.filters {
                    ForEach(library.systemList.filter { $0.gameCount > 0 }) { system in
                        Picker(selection: choice(system, filters)) {
                            ForEach(DisplayFilter.allCases, id: \.self) { Text($0.label).tag($0) }
                        } label: {
                            HStack(spacing: 10) {
                                SystemBadge(short: system.short, colour: system.accent)
                                Text(system.name)
                            }
                        }
                    }
                } else if settings.error == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } footer: {
                Text("How each system's games are drawn, on every TV, phone or browser you sign in to. The in-game menu changes the game's system too.")
            }
        }
        .plainListBackground()
        .background(Sov.surface)
        .navigationTitle("Display filters")
        .task { await settings.load(model.api) }
        .refreshable { await settings.load(model.api) }
    }

    private func choice(_ system: SystemSummary, _ filters: DisplayFilters) -> Binding<DisplayFilter> {
        Binding(get: { filters.filter(for: system.id) }) { filter in
            Task { await settings.set(filter, for: system.id, api: model.api) }
        }
    }
}

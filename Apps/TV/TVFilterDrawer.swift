// The Apple TV's search and filters, as SovEmu.Android's `FilterDrawer` (`:common:feature`
// SystemParts.kt, with the fields of `:common:designsystem` FilterFields.kt) on its TV app: a
// drawer from the right. It offers the filters SovEmuKit's `GameFilters` has, in Android's order
// and with its labels: played and favourites, players and rating, age rating (ESRB), then genre,
// play modes, series and themes; the iPhone's are Apps/Shared/SystemView.swift's `FilterSheet`.
import SovEmuKit
import SwiftUI


/// Search, then dropdowns with one choice (played, favourites, players, rating) and with any
/// number of values (age rating, genres, play modes, series, themes), each listing only what
/// these games have. Menu or Play/Pause closes it; the remote cannot leave it for the grid behind.
struct TVFilterDrawer: View {
    let index: GameIndex
    @Binding var query: String
    @Binding var filters: GameFilters
    let onClose: () -> Void

    private enum Field: Hashable {
        case played, favourites, players, rating, esrb, search, clear
        case list(ListFilter)
    }
    @State private var menu: Field?
    @FocusState private var focus: Field?

    /// The most values a list filter's menu offers: past that it is easier to search.
    private static let maxValues = 60

    private static let playedOptions = [
        TVOption(value: PlayedFilter?.none, label: "Any"),
        TVOption(value: PlayedFilter?.some(.played), label: "Played before"),
        TVOption(value: PlayedFilter?.some(.unplayed), label: "Not played yet"),
    ]
    private static let favouriteOptions = [
        TVOption(value: false, label: "Any"),
        TVOption(value: true, label: "Favourites only"),
    ]
    private static let playerOptions = [
        TVOption(value: Int?.none, label: "Any"),
        TVOption(value: Int?.some(2), label: "2 or more"),
        TVOption(value: Int?.some(3), label: "3 or more"),
        TVOption(value: Int?.some(4), label: "4 or more"),
    ]
    private static let starOptions = [
        TVOption(value: Double?.none, label: "Any"),
        TVOption(value: Double?.some(3), label: "3 stars or more"),
        TVOption(value: Double?.some(4), label: "4 stars or more"),
        TVOption(value: Double?.some(4.5), label: "4.5 stars or more"),
    ]

    var body: some View {
        let n = filters.count + (query.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : 1)
        let lists = ListFilter.allCases.map { ($0, Array((index.valueCounts[$0] ?? []).prefix(Self.maxValues))) }
        VStack(alignment: .leading, spacing: 0) {
            TVDrawerHeader(symbol: "slider.horizontal.3", title: "Filters", count: n)
            ScrollView {
                VStack(alignment: .leading, spacing: 24 * dp) {
                    TVTextBox(label: "Search titles, makers, genres", text: $query)
                        .focused($focus, equals: .search)
                        .disabled(menu != nil)
                    HStack(alignment: .top, spacing: 12 * dp) {
                        choice(.played, "Played", Self.playedOptions, selected: filters.played) { filters.played = $0 }
                        choice(.favourites, "Favourites", Self.favouriteOptions, selected: filters.favourites) {
                            filters.favourites = $0
                        }
                    }
                    .zIndex(menu == .played || menu == .favourites ? 1 : 0)
                    if index.knowsPlayers || index.knowsRatings {
                        HStack(alignment: .top, spacing: 12 * dp) {
                            if index.knowsPlayers {
                                choice(.players, "Players", Self.playerOptions, selected: filters.minPlayers) {
                                    filters.minPlayers = $0
                                }
                            }
                            if index.knowsRatings {
                                choice(.rating, "Rating", Self.starOptions, selected: filters.minStars) { filters.minStars = $0 }
                            }
                        }
                        .zIndex(menu == .players || menu == .rating ? 1 : 0)
                    }
                    if !index.esrbCounts.isEmpty {
                        multi(.esrb, "Age rating (ESRB)",
                              index.esrbCounts.map { TVOption(value: $0.rating, label: "\($0.rating.name) (\($0.rating.code))", count: $0.count) },
                              selected: filters.esrb) { filters.esrb = $0 }
                            .zIndex(menu == .esrb ? 1 : 0)
                    }
                    ForEach(lists, id: \.0) { list, values in
                        if !values.isEmpty {
                            multi(.list(list), list.label, values.map { TVOption(value: $0.value, label: $0.value, count: $0.count) },
                                  selected: list.selected(filters)) { filters = list.with(filters, $0) }
                                .zIndex(menu == .list(list) ? 1 : 0)
                        }
                    }
                    if !index.knowsPlayers && !index.knowsRatings && lists.allSatisfy({ $0.1.isEmpty }) {
                        Text("Rating, player, genre and series filters appear once game information has been fetched for these games.")
                            .font(.system(size: 14 * dp)).foregroundStyle(Sov.slate500)
                    }
                }
                .padding(20 * dp)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollClipDisabled()
            if n > 0 {
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1 * dp)
                Button {
                    filters = GameFilters()
                    query = ""
                    focus = .played
                } label: {
                    HStack(spacing: 6 * dp) {
                        Image(systemName: "xmark").font(.system(size: 14 * dp))
                        Text("Clear search and filters").font(.system(size: 14 * dp))
                    }
                    .foregroundStyle(Sov.slate400)
                }
                .buttonStyle(TVChipStyleQuiet())
                .focused($focus, equals: .clear)
                .disabled(menu != nil)
                .padding(20 * dp)
            }
        }
        .tvDrawerChrome(onClose: { if menu == nil { onClose() } })
        .onPlayPauseCommand { if menu == nil { onClose() } }
        // The first choice takes the focus: the remote passes over the search box until select.
        .onAppear { DispatchQueue.main.async { focus = .played } }
    }

    private func choice<V: Hashable>(_ field: Field, _ label: String, _ options: [TVOption<V>], selected: V,
                                     onSelect: @escaping (V) -> Void) -> some View {
        TVFieldBox(label: label, summary: options.first { $0.value == selected }?.label ?? options[0].label) { menu = field }
            .focused($focus, equals: field)
            .disabled(menu != nil)
            .dropdownBelow {
                if menu == field {
                    TVDropdown(options: options, isOn: { $0 == selected }, minWidth: 170 * dp,
                               onPick: { value in
                                   onSelect(value)
                                   close(field)
                               },
                               onClose: { close(field) })
                }
            }
            .frame(maxWidth: .infinity)
    }

    /// A field that picks any number of values: "Any", the one picked, or how many.
    private func multi<V: Hashable>(_ field: Field, _ label: String, _ options: [TVOption<V>], selected: Set<V>,
                                    onChange: @escaping (Set<V>) -> Void) -> some View {
        let summary = switch selected.count {
        case 0: "Any"
        case 1: options.first { selected.contains($0.value) }?.label ?? "1 selected"
        default: "\(selected.count) selected"
        }
        return TVFieldBox(label: label, summary: summary) { menu = field }
            .focused($focus, equals: field)
            .disabled(menu != nil)
            .dropdownBelow {
                if menu == field {
                    // Stays open while values are ticked.
                    TVDropdown(options: options, isOn: { selected.contains($0) }, minWidth: 344 * dp,
                               onClear: selected.isEmpty ? nil : {
                                   onChange([])
                                   close(field)
                               },
                               onPick: { value in
                                   var next = selected
                                   if next.contains(value) { next.remove(value) } else { next.insert(value) }
                                   onChange(next)
                               },
                               onClose: { close(field) })
                }
            }
    }

    private func close(_ field: Field) {
        menu = nil
        DispatchQueue.main.async { focus = field }
    }
}

/// The drawer's "Clear" link: quiet text, a faint pill behind it when focused.
private struct TVChipStyleQuiet: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Body(label: configuration.label) }

    private struct Body<Label: View>: View {
        let label: Label
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .padding(.horizontal, 8 * dp).padding(.vertical, 4 * dp)
                .background(focused ? Color.white.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6 * dp))
                .overlay { if focused { RoundedRectangle(cornerRadius: 6 * dp).strokeBorder(.white.opacity(0.6), lineWidth: 2 * dp) } }
        }
    }
}

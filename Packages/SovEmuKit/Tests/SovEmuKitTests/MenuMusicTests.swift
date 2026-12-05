import Foundation
import Synchronization
import Testing
@testable import SovEmuKit

/// The same cases as SovEmu.Android's MenuMusicTest.
struct MenuMusicTests {
    private final class Clock: Sendable {
        private let at = Mutex(Date(timeIntervalSince1970: 0))
        var now: Date { at.withLock { $0 } }
        func advance(_ seconds: TimeInterval) { at.withLock { $0 += seconds } }
    }

    private func tracks(_ ids: String..., sig: Int = 1) -> [MenuTrack] {
        ids.map { MenuTrack(id: $0, url: URL(string: "https://sovemu.test/media/music/\($0)?Sov-Signature=\(sig)")!) }
    }

    @Test func isReadOnceAnHourSoNoSignedURLIsKeptPastItsExpiry() {
        let clock = Clock()
        var list = MenuTracks(now: { clock.now })
        #expect(list.stale, "never read")
        list.update(tracks("007"))
        clock.advance(MenuTracks.maxAge - 1)
        #expect(!list.stale)
        clock.advance(1)
        #expect(list.stale)
    }

    @Test func aListWhoseTracksAllFailedIsReadAgainAtOnce() {
        var list = MenuTracks(now: { Date(timeIntervalSince1970: 0) })
        list.update(tracks("007"))
        list.forget()
        #expect(list.stale)
        let kept = list.update(tracks("007"))
        #expect(!kept, "nothing to keep a place in")
    }

    @Test func theToastNamesTheArtistOnlyWhenThereIsOne() {
        let url = URL(string: "https://sovemu.test/media/music/x")!
        #expect(MenuTrack(id: "x", url: url, title: "Green Hill Zone", artist: "Masato Nakamura").shownArtist == "Masato Nakamura")
        #expect(MenuTrack(id: "x", url: url, title: "Green Hill Zone").shownArtist == nil)
        #expect(MenuTrack(id: "x", url: url, title: "Green Hill Zone", artist: " ").shownArtist == nil, "blank is none")
        #expect(MenuTrack(id: "title-theme", url: url).title == "title-theme")
    }

    @Test func theSameTracksWithRenewedURLsKeepThePlayersPlace() {
        // A list read again only renews the URLs: the track playing must not start over.
        var list = MenuTracks(now: { Date(timeIntervalSince1970: 0) })
        let first = list.update(tracks("007", "title"))
        #expect(!first, "nothing before")
        let renewed = list.update(tracks("title", "007", sig: 2))
        #expect(renewed)
        let added = list.update(tracks("007", "title", "boss", sig: 3))
        #expect(!added, "a track added")
        let emptied = list.update([])
        #expect(!emptied, "none now")
        let stillEmpty = list.update([])
        #expect(!stillEmpty, "none before")
    }

    /// A seeded generator, so a failure can be run again.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// No track in `heard` within `MenuShuffle.apart` of its last play.
    private func expectSpaced(_ heard: [String]) {
        for (i, id) in heard.enumerated() {
            let before = heard[max(0, i - MenuShuffle.apart)..<i]
            #expect(!before.contains(id), "\(id) again after only \(Array(before)) in \(heard)")
        }
    }

    @Test func noTrackPlaysAgainUntilTwoOthersHaveAcrossEveryReshuffle() {
        // The complaint it prevents: a song that just ended coming straight back after a reshuffle.
        for n in [3, 4, 6, 12] {
            let ids = (0..<n).map { "t\($0)" }
            for seed in UInt64(1)...50 {
                var rng = Seeded(state: seed)
                var recent: [String] = []
                var heard: [String] = []
                var order = ids
                for _ in 0..<8 {
                    order = MenuShuffle.spaced(order, after: recent, using: &rng)
                    for id in order {
                        heard.append(id)
                        recent = MenuShuffle.played(id, after: recent)
                    }
                }
                expectSpaced(heard)
            }
        }
    }

    @Test func aNewOrderKeepsAwayFromTheTracksPlayedLast() {
        // The last launch's last two (kept on the device), or the list's tracks changing.
        for seed in UInt64(1)...50 {
            var rng = Seeded(state: seed)
            let order = MenuShuffle.spaced(["a", "b", "c", "d"], after: ["c", "d"], using: &rng)
            #expect(order.sorted() == ["a", "b", "c", "d"], "every track once")
            expectSpaced(["c", "d"] + order)
        }
    }

    @Test func fewTracksPlayAsWellAsTheyCan() {
        var rng = Seeded(state: 1)
        #expect(MenuShuffle.spaced(["a", "b"], after: ["a"], using: &rng) == ["b", "a"])
        #expect(MenuShuffle.spaced(["a"], after: ["a"], using: &rng) == ["a"])
        #expect(MenuShuffle.spaced([], after: ["a"], using: &rng).isEmpty)
        let recent = ["b", "a", "b"].reduce(into: [String]()) { $0 = MenuShuffle.played($1, after: $0) }
        #expect(recent == ["a", "b"])
    }

    @Test func theVolumeStartsAtThreeQuarters() {
        #expect(MusicVolume.default == 0.75)
        #expect(MusicVolume.label(MusicVolume.default) == "75%")
    }

    @Test func theVolumeMovesOnTheStepsGridAndStopsAtTheEnds() {
        #expect(abs(MusicVolume.step(0.75, 1) - 0.8) < 1e-6)
        #expect(abs(MusicVolume.step(0.75, -1) - 0.7) < 1e-6)
        // Off the grid (a slider dragged), it lands on the nearest step.
        #expect(abs(MusicVolume.step(0.337, 0) - 0.35) < 1e-6)
        #expect(MusicVolume.step(0.05, -3) == 0)
        #expect(MusicVolume.step(0.95, 4) == 1)
        #expect(MusicVolume.label(MusicVolume.step(0, -1)) == "0%")
        #expect(MusicVolume.label(MusicVolume.step(1, 1)) == "100%")
    }

    @Test func anUnusableVolumeIsTheDefaultOrTheNearestEnd() {
        #expect(MusicVolume.clamp(.nan) == MusicVolume.default)
        #expect(MusicVolume.clamp(-0.2) == 0)
        #expect(MusicVolume.clamp(3) == 1)
        #expect(MusicVolume.clamp(0.4) == 0.4)
    }
}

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
}

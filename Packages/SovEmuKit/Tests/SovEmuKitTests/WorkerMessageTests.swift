import Foundation
import Testing
@testable import SovEmuKit

/// What the app does with messages it does not know, and the input round trips the acks give.
struct WorkerMessageTests {
    @Test func unknownKindsAreCountedAndEachSaidOnce() {
        let unknown = UnknownMessages()
        #expect(unknown.add("0x81"), "the first of a kind is logged")
        #expect(!unknown.add("0x81"), "a repeat, every frame perhaps, is not")
        #expect(unknown.add("something_new"), "a control message's type is a kind of its own")
        #expect(unknown.total == 3)
        #expect(unknown.kinds() == [
            UnknownMessages.Kind(kind: "0x81", count: 2),
            UnknownMessages.Kind(kind: "something_new", count: 1),
        ])
    }

    // MARK: - RecentRtts, as SovEmu.Android's RecentRttsTest

    @Test func keepsTheMostRecentOldestFirst() {
        let rtts = RecentRtts(capacity: 3)
        #expect(rtts.values() == [])
        for ms in Int64(1)...5 { rtts.add(ms) }
        #expect(rtts.values() == [3, 4, 5])
    }

    @Test func theWindowIsTheOtherClients() {
        // The worker compares every client's median and p95: over 32 (as this app had) a burst
        // of slow acks weighed twice what it does on the web and Android.
        #expect(RecentRtts.defaultCapacity == 60)
        let rtts = RecentRtts()
        for ms in Int64(1)...100 { rtts.add(ms) }
        #expect(rtts.values() == Array(41...100))
    }
}

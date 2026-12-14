import Foundation
import Testing
@testable import SeichiTabi

struct RecentWorkSearchesTests {
    private func defaults() -> UserDefaults {
        let suite = "RecentWorkSearchesTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func recordKeepsMostRecentFirstWithoutDuplicates() {
        let defaults = defaults()
        _ = RecentWorkSearches.record(1, in: defaults)
        _ = RecentWorkSearches.record(2, in: defaults)
        _ = RecentWorkSearches.record(3, in: defaults)
        #expect(RecentWorkSearches.load(from: defaults) == [3, 2, 1])

        _ = RecentWorkSearches.record(1, in: defaults)
        #expect(RecentWorkSearches.load(from: defaults) == [1, 3, 2])
        #expect(RecentWorkSearches.load(from: defaults).count == 3)
    }

    @Test func recordCapsAtFiveAndDropsOldest() {
        let defaults = defaults()
        for id in 1...7 { _ = RecentWorkSearches.record(id, in: defaults) }
        #expect(RecentWorkSearches.load(from: defaults) == [7, 6, 5, 4, 3])
        #expect(RecentWorkSearches.load(from: defaults).count == RecentWorkSearches.limit)
    }

    @Test func removeAndClearPersist() {
        let defaults = defaults()
        _ = RecentWorkSearches.record(10, in: defaults)
        _ = RecentWorkSearches.record(20, in: defaults)

        _ = RecentWorkSearches.remove(10, from: defaults)
        #expect(RecentWorkSearches.load(from: defaults) == [20])

        _ = RecentWorkSearches.clear(in: defaults)
        #expect(RecentWorkSearches.load(from: defaults).isEmpty)
    }

    @Test func pruneDropsIdsNoLongerInCatalogue() {
        let defaults = defaults()
        _ = RecentWorkSearches.record(1, in: defaults)
        _ = RecentWorkSearches.record(2, in: defaults)

        let pruned = RecentWorkSearches.prune(available: [2, 3], in: defaults)
        #expect(pruned == [2])
        #expect(RecentWorkSearches.load(from: defaults) == [2])
    }
}

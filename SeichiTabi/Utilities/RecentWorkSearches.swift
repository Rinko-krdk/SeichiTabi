import Foundation

/// Persists the most recently selected Atlas works as IDs, newest first.
/// Deliberately lightweight: only IDs and order live in UserDefaults; names and
/// covers are resolved from the existing Atlas catalogue.
nonisolated enum RecentWorkSearches {
    static let limit = 5
    static let key = "recentWorkSearchIDs"

    static func load(from defaults: UserDefaults = .standard) -> [Int] {
        (defaults.array(forKey: key) as? [Int]) ?? []
    }

    @discardableResult
    static func record(_ workID: Int, in defaults: UserDefaults = .standard) -> [Int] {
        var ids = load(from: defaults).filter { $0 != workID }
        ids.insert(workID, at: 0)
        if ids.count > limit { ids = Array(ids.prefix(limit)) }
        save(ids, to: defaults)
        return ids
    }

    @discardableResult
    static func remove(_ workID: Int, from defaults: UserDefaults = .standard) -> [Int] {
        var ids = load(from: defaults)
        ids.removeAll { $0 == workID }
        save(ids, to: defaults)
        return ids
    }

    @discardableResult
    static func clear(in defaults: UserDefaults = .standard) -> [Int] {
        save([], to: defaults)
        return []
    }

    /// Drops IDs that no longer exist in the loaded catalogue.
    @discardableResult
    static func prune(available: Set<Int>, in defaults: UserDefaults = .standard) -> [Int] {
        let ids = load(from: defaults)
        let pruned = ids.filter { available.contains($0) }
        if pruned != ids { save(pruned, to: defaults) }
        return pruned
    }

    private static func save(_ ids: [Int], to defaults: UserDefaults) {
        defaults.set(ids, forKey: key)
    }
}

import Foundation

/// Scores static, directed walking paths. Geographic connections guide ordering only.
nonisolated enum SpatialRoutePlanner {
    struct Stop: Sendable {
        let id: UUID
        let coordinate: SpotCoordinate
    }

    struct Weights: Sendable {
        var walking = 1.0
        var boundary = 0.5
        var compactness = 0.5
        var walkPreference = 0.5
        var connections = 0.25
    }

    struct Result: Sendable {
        let groups: [[UUID]]
        let score: Double
        let ordersTried: Int
        let statesEvaluated: Int
    }

    static func legs(_ coordinates: [SpotCoordinate]) -> [WalkingRouting.Leg] {
        let unique = Array(Set(coordinates))
        return unique.flatMap { from in
            unique.compactMap { to in from == to ? nil : .init(from: from, to: to) }
        }
    }

    static func recommend(_ stops: [Stop], costs: [WalkingRouting.Leg: WalkingRouting.State],
                          preference: SpatialWalkingPreference, start: SpotCoordinate? = nil,
                          finish: SpotCoordinate? = nil, weights: Weights = .init(),
                          additionalOrders: Bool = true) throws -> Result {
        guard stops.count <= 100, preference.isValid, stops.allSatisfy({ $0.coordinate.isValid }),
              Set(stops.map(\.id)).count == stops.count else { throw WalkingRouting.Failure.invalidInput }
        guard !stops.isEmpty else { return .init(groups: [], score: 0, ordersTried: 0, statesEvaluated: 0) }
        let n = stops.count
        let geometry = stops.map { a in stops.map { b in distance(a.coordinate, b.coordinate) } }
        let walking = stops.map { a in stops.map { b -> Double? in
            if a.coordinate == b.coordinate { return 0 }
            guard let cost = costs[.init(from: a.coordinate, to: b.coordinate)]?.cost, cost.isValid else { return nil }
            return cost.seconds / 60
        } }
        let stable = stops.indices.sorted { stops[$0].id.uuidString < stops[$1].id.uuidString }
        let walkTarget = Double(preference.minutes)
        let diameterTarget = walkTarget * 50
        let normalizer = Double(n)

        func distanceCost(_ metres: Double) -> Double {
            // Compress long geographic jumps without assigning them a transport duration.
            weights.connections * log1p(metres / diameterTarget) / normalizer
        }
        func nearestOrder(first: Int, directed: Bool) -> [Int] {
            var order = [first]
            var remaining = stable.filter { $0 != first }
            while let last = order.last, !remaining.isEmpty {
                let next = remaining.indices.min { a, b in
                    let i = remaining[a], j = remaining[b]
                    if directed {
                        let l = walking[last][i] ?? .infinity, r = walking[last][j] ?? .infinity
                        if l != r { return l < r }
                    }
                    if geometry[last][i] != geometry[last][j] { return geometry[last][i] < geometry[last][j] }
                    return stops[i].id.uuidString < stops[j].id.uuidString
                }!
                order.append(remaining.remove(at: next))
            }
            return order
        }

        var orders = [Array(stops.indices)]
        if additionalOrders {
            let seeds = [stable[0], stable[n / 2], stable[n - 1],
                         stable.min { a, b in
                             guard let start else { return false }
                             return distance(start, stops[a].coordinate) < distance(start, stops[b].coordinate)
                         } ?? stable[0]]
            for seed in Set(seeds).sorted() {
                orders.append(nearestOrder(first: seed, directed: false))
                orders.append(nearestOrder(first: seed, directed: true))
            }
            orders += orders.map { Array($0.reversed()) }
        }
        var visitedOrders = Set<[Int]>()
        var bestGroups: [[Int]] = []
        var bestScore = Double.infinity
        var bestKey: [String] = []
        var evaluations = 0

        for order in orders where visitedOrders.insert(order).inserted {
            try Task.checkCancellation()
            // Shortest path over successive positions. Each edge represents one cluster.
            var values = Array(repeating: Double.infinity, count: n + 1)
            var previous = Array(repeating: 0, count: n + 1)
            values[0] = start.map { distanceCost(distance($0, stops[order[0]].coordinate)) } ?? 0
            for lower in order.indices {
                var walk = 0.0
                var diameter = 0.0
                let boundary = lower == 0 ? 0 :
                    weights.boundary / normalizer + distanceCost(geometry[order[lower - 1]][order[lower]])
                for upper in lower..<n {
                    if upper > lower {
                        guard let leg = walking[order[upper - 1]][order[upper]] else { break }
                        walk += leg
                        if preference.strict && (leg > Double(preference.maximumLeg) || walk > walkTarget) { break }
                        for member in lower..<upper {
                            diameter = max(diameter, geometry[order[member]][order[upper]])
                        }
                    }
                    evaluations += 1
                    let score = values[lower] + boundary + (
                        weights.walking * walk / walkTarget +
                        weights.walkPreference * max(0, walk / walkTarget - 1) +
                        weights.compactness * max(0, diameter / diameterTarget - 1)
                    ) / normalizer
                    if score < values[upper + 1] {
                        values[upper + 1] = score
                        previous[upper + 1] = lower
                    }
                }
            }
            let score = values[n] + (finish.map { distanceCost(distance(stops[order[n - 1]].coordinate, $0)) } ?? 0)
            var groups: [[Int]] = []
            var end = n
            while end > 0 {
                let lower = previous[end]
                groups.append(Array(order[lower..<end]))
                end = lower
            }
            groups.reverse()
            let key = groups.flatMap { group in group.map { stops[$0].id.uuidString } + [""] }
            if score < bestScore - 1e-10 || (abs(score - bestScore) < 1e-10 && key.lexicographicallyPrecedes(bestKey)) {
                bestScore = score
                bestGroups = groups
                bestKey = key
            }
        }
        if additionalOrders && bestGroups.count > 2 && weights.connections > 0 {
            func link(_ from: [Int]?, _ to: [Int]?) -> Double {
                let a = from?.last.map { stops[$0].coordinate } ?? start
                let b = to?.first.map { stops[$0].coordinate } ?? finish
                guard let a, let b else { return 0 }
                return distanceCost(distance(a, b))
            }
            // Improve whole-group order independently of the station order used to split.
            for _ in 0..<3 {
                var move: (from: Int, to: Int, delta: Double)?
                for from in bestGroups.indices {
                    var rest = bestGroups
                    let group = rest.remove(at: from)
                    let before = from > 0 ? rest[from - 1] : nil
                    let after = from < rest.count ? rest[from] : nil
                    let removed = link(before, after) - link(before, group) - link(group, after)
                    for to in 0...rest.count where to != from {
                        let left = to > 0 ? rest[to - 1] : nil
                        let right = to < rest.count ? rest[to] : nil
                        let delta = removed + link(left, group) + link(group, right) - link(left, right)
                        if delta < (move?.delta ?? -1e-10) { move = (from, to, delta) }
                    }
                }
                guard let move else { break }
                let group = bestGroups.remove(at: move.from)
                bestGroups.insert(group, at: move.to)
                bestScore += move.delta
            }
        }
        return .init(groups: bestGroups.map { $0.map { stops[$0].id } }, score: bestScore,
                     ordersTried: visitedOrders.count, statesEvaluated: evaluations)
    }

    static func distance(_ a: SpotCoordinate, _ b: SpotCoordinate) -> Double {
        let radians = Double.pi / 180
        let latitude = (b.latitude - a.latitude) * radians / 2
        let longitude = (b.longitude - a.longitude) * radians / 2
        let h = pow(sin(latitude), 2) + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(longitude), 2)
        return 12_742_000 * asin(sqrt(min(1, max(0, h))))
    }

    /// Insert ordered locked blocks into the recommendation without modifying their members.
    static func preservingLocks(_ locked: [SpatialRouteArrangement.Group], in unlocked: [SpatialRouteArrangement.Group],
                                locations: [UUID: SpotCoordinate], start: SpotCoordinate?, finish: SpotCoordinate?)
        -> [SpatialRouteArrangement.Group] {
        func gap(_ a: SpotCoordinate?, _ b: SpotCoordinate?) -> Double {
            guard let a, let b else { return 0 }
            return distance(a, b)
        }
        var groups = unlocked
        var firstSlot = 0
        for group in locked {
            let entry = group.spotIDs.first.flatMap { locations[$0] }
            let exit = group.spotIDs.last.flatMap { locations[$0] }
            let slot = (firstSlot...groups.count).min { a, b in
                func cost(_ index: Int) -> Double {
                    let before = index == 0 ? start : groups[index - 1].spotIDs.last.flatMap { locations[$0] }
                    let after = index == groups.count ? finish : groups[index].spotIDs.first.flatMap { locations[$0] }
                    return gap(before, entry) + gap(exit, after) - gap(before, after)
                }
                return cost(a) < cost(b)
            } ?? firstSlot
            groups.insert(group, at: slot)
            firstSlot = slot + 1
        }
        return groups
    }
}

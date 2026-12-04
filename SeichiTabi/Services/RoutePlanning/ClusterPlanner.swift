import Foundation

/// M1 research solver. All costs are supplied by the caller.
nonisolated enum ClusterPlanner {
    struct Point: Sendable {
        let stop: RoutePlanningProblem.Stop
        let x: Double
        let y: Double
    }

    struct Endpoint {
        let id: String
        let x: Double
        let y: Double
        /// Index refers to a selected Spot. For start this travels to the Spot,
        /// for finish this travels from the Spot at the supplied departure minute.
        let estimate: (Int, Int) -> (minutes: Int, walking: Int)?
    }

    struct Input {
        var start: Endpoint? = nil
        var finish: Endpoint? = nil
        let points: [Point]
        let walking: [[RoutePlanningProblem.TravelTime?]]
        let departure: Int
        let deadline: Int
        /// Includes waiting and riding; second value is walking access/egress.
        let transfer: (Int, Int, Int) -> (minutes: Int, walking: Int)?
    }

    struct Settings: Sendable {
        var maximumLeg = 12
        var maximumClusterWalk = 30
        var preferredDiameter = 25
        var preferredWalk = 30
        var preferredDuration = 60
        var transferPenalty = 12.0
        var softWeight = 1.0
        var candidateOrders = 8
        var evaluationLimit = 20_000
        var pointLimit = 9
    }

    enum Algorithm: String, CaseIterable {
        case greedy, sequential, spatialSequential, multiOrderSequential, hierarchical
    }

    struct Result: Sendable {
        let groups: [[Int]]
        let violations: [String]
        let walking: Int
        let transit: Int
        let softMinutes: Int
        let diameter: Int
        let unknownPairs: Int
        let value: Int
        let finish: Int
        let objective: Double
    }

    struct Run: Sendable {
        let result: Result
        let evaluations: Int
        let exhausted: Bool
        let completedOrders: Int
        let attemptedOrders: Int
        var hasFeasibleSolution: Bool { result.violations.isEmpty }
        let matrixElements: Int
        /// Retained scalar count, excluding Swift collection overhead and caller closures.
        let retainedScalarEstimate: Int
    }

    enum Failure: Error { case invalidInput, candidateLimit }

    /// Proposed row requests for offline evaluation. Includes known route legs so
    /// a geometric prefilter cannot discard the supplied incumbent's connections.
    static func sparseRows(points: [Point], neighbours: Int, preserving order: [Int]) throws -> [[Int]] {
        guard neighbours >= 0, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              order.allSatisfy({ points.indices.contains($0) }) else { throw Failure.invalidInput }
        var rows = points.indices.map { a in
            points.indices.filter { $0 != a }.sorted {
                let first = hypot(points[a].x-points[$0].x, points[a].y-points[$0].y)
                let second = hypot(points[a].x-points[$1].x, points[a].y-points[$1].y)
                return first == second ? points[$0].stop.id < points[$1].stop.id : first < second
            }.prefix(neighbours).map { $0 }
        }
        for (a, b) in zip(order, order.dropFirst()) where a != b && !rows[a].contains(b) {
            rows[a].append(b)
        }
        return rows.map { $0.sorted() }
    }

    static func solve(_ input: Input, settings: Settings, algorithm: Algorithm) throws -> Run {
        let n = input.points.count
        guard n <= settings.pointLimit, n <= 50 else { throw Failure.candidateLimit }
        guard n > 0, input.walking.count == n, input.walking.allSatisfy({ $0.count == n }),
              settings.maximumLeg >= 0, settings.maximumClusterWalk >= 0,
              settings.preferredDiameter >= 0, settings.preferredWalk >= 0, settings.preferredDuration >= 0,
              settings.transferPenalty.isFinite, settings.transferPenalty >= 0,
              settings.softWeight.isFinite, settings.softWeight >= 0,
              settings.candidateOrders > 0, settings.evaluationLimit > 0,
              input.departure >= 0, input.departure < input.deadline, input.deadline <= 1440,
              Set(input.points.map { $0.stop.id }).count == n,
              input.points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw Failure.invalidInput }
        guard input.points.allSatisfy({ $0.stop.duration <= 1440 }),
              input.walking.flatMap({ $0 }).allSatisfy({
                  if case .minutes(let value) = $0 { return (0...100_000).contains(value) }
                  return true
              }) else { throw Failure.invalidInput }
        guard [input.start, input.finish].compactMap({ $0 }).allSatisfy({
            !$0.id.isEmpty && $0.x.isFinite && $0.y.isFinite
        }) else { throw Failure.invalidInput }
        // Reuse domain validation and the production time-window evaluator.
        let stops = input.points.map(\.stop)
        var matrix: [String: [String: RoutePlanningProblem.TravelTime]] = [:]
        for a in 0..<n {
            for b in 0..<n {
                matrix[stops[a].id, default: [:]][stops[b].id] = input.walking[a][b] ?? .unreachable
            }
        }
        let problem = try RoutePlanningProblem(startID: stops[0].id, endID: stops[n-1].id,
            window: .init(opensAt: input.departure, closesAt: input.deadline), stops: stops, travelTimes: matrix)
        let evaluator = RouteEvaluator(problem: problem)
        var evaluations = 0
        var exhausted = false
        var best: Result?
        var completedOrders = 0
        var attemptedOrders = 0

        func minutes(_ a: Int, _ b: Int) -> Int? {
            if a == b { return 0 }
            if case .minutes(let value) = input.walking[a][b] { return value }
            return nil
        }

        func evaluate(_ groups: [[Int]]) -> Result? {
            guard evaluations < settings.evaluationLimit else { exhausted = true; return nil }
            evaluations += 1
            var clock = input.departure
            var walking = 0, transit = 0, soft = 0, diameter = 0, unknown = 0, value = 0
            var violations: [String] = []
            func connect(_ estimate: (minutes: Int, walking: Int)?) {
                if let estimate, (0...100_000).contains(estimate.minutes),
                   (0...100_000).contains(estimate.walking) {
                    transit += estimate.minutes
                    walking += estimate.walking
                    clock += estimate.minutes + estimate.walking
                } else {
                    violations.append("transfer unavailable")
                    clock = input.deadline + 1
                }
            }
            if let start = input.start { connect(start.estimate(groups[0][0], clock)) }
            var previous: Int?
            for group in groups {
                var groupWalk = 0, groupDiameter = 0
                if let previous {
                    connect(input.transfer(previous, group[0], clock))
                }
                let began = clock
                for a in group {
                    for b in group where a != b {
                        if let cost = minutes(a, b) { groupDiameter = max(groupDiameter, cost) }
                        else { unknown += 1 }
                    }
                }
                for (index, spot) in group.enumerated() {
                    let travel: Int
                    if index > 0 {
                        if let cost = minutes(group[index-1], spot) {
                            travel = cost
                            groupWalk += cost
                            walking += cost
                            if cost > settings.maximumLeg { violations.append("walking leg budget") }
                        } else {
                            violations.append(input.walking[group[index-1]][spot] == nil
                                ? "walking estimate missing" : "walking unreachable")
                            travel = 0
                            clock = input.deadline + 1
                        }
                    } else { travel = 0 }
                    let stop = stops[spot]
                    // A two-location evaluation retains the exact production window semantics.
                    let from = index > 0 ? stops[group[index-1]].id : stop.id
                    let progress = RouteEvaluator.Progress(locationID: from, time: clock)
                    if let step = evaluator.advance(progress, to: stop) {
                        clock = step.progress.time
                        value += stop.priority.rawValue
                    } else {
                        violations.append("time window: " + stop.id)
                        clock = max(clock + travel, stop.window?.opensAt ?? clock) + stop.duration
                    }
                }
                if groupWalk > settings.maximumClusterWalk { violations.append("cluster walking budget") }
                diameter = max(diameter, groupDiameter)
                soft += max(0, groupWalk - settings.preferredWalk)
                    + max(0, groupDiameter - settings.preferredDiameter)
                    + max(0, clock - began - settings.preferredDuration)
                previous = group.last
            }
            if let finish = input.finish { connect(finish.estimate(groups.last!.last!, clock)) }
            if clock > input.deadline { violations.append("deadline") }
            let score = (Double(walking + transit) + settings.transferPenalty * Double(groups.count-1)
                + settings.softWeight * Double(soft)) / 30
            return Result(groups: groups, violations: violations, walking: walking, transit: transit,
                softMinutes: soft, diameter: diameter, unknownPairs: unknown, value: value,
                finish: clock, objective: score)
        }

        func better(_ a: Result, _ b: Result) -> Bool {
            if a.violations.count != b.violations.count { return a.violations.count < b.violations.count }
            if a.value != b.value { return a.value > b.value }
            if a.objective != b.objective { return a.objective < b.objective }
            if a.finish != b.finish { return a.finish < b.finish }
            return a.groups.map { $0.map { stops[$0].id }.joined(separator: ",") }.joined(separator: "|")
                < b.groups.map { $0.map { stops[$0].id }.joined(separator: ",") }.joined(separator: "|")
        }
        func consider(_ groups: [[Int]]) -> Result? {
            guard let result = evaluate(groups) else { return nil }
            if best == nil || better(result, best!) { best = result }
            return result
        }
        func partition(_ order: [Int], allowance: Int) {
            attemptedOrders += 1
            let until = min(settings.evaluationLimit, evaluations + allowance)
            let count = UInt64(1) << (n-1)
            // Evaluate both coarse and fine partitions early, so constrained routes
            // have a feasible incumbent before the exponential search.
            var seedMask: UInt64 = 0
            var clusterWalking = 0
            for index in 1..<n {
                if let cost = minutes(order[index-1], order[index]),
                   cost <= settings.maximumLeg, clusterWalking + cost <= settings.maximumClusterWalk {
                    clusterWalking += cost
                } else {
                    seedMask |= UInt64(1) << (index-1)
                    clusterWalking = 0
                }
            }
            var masks: [UInt64] = []
            for mask in [seedMask, count-1, 0] where !masks.contains(mask) { masks.append(mask) }
            var inspected: UInt64 = 0
            func test(_ mask: UInt64) {
                var groups = [[order[0]]]
                for index in 1..<n {
                    if mask & (UInt64(1) << (index-1)) != 0 { groups.append([]) }
                    groups[groups.count-1].append(order[index])
                }
                _ = consider(groups)
            }
            for mask in masks where evaluations < until {
                test(mask)
                inspected += 1
            }
            var mask: UInt64 = 0
            while mask < count && evaluations < until {
                if !masks.contains(mask) { test(mask); inspected += 1 }
                mask += 1
            }
            if inspected == count { completedOrders += 1 }
            else { exhausted = true }
        }
        let canonical = Array(0..<n).sorted { stops[$0].id < stops[$1].id }
        func spatialOrder(start: Int) -> [Int] {
            var order = [start]
            var remaining = canonical.filter { $0 != start }
            while !remaining.isEmpty {
                let last = input.points[order.last!]
                let next = remaining.min {
                    let a = input.points[$0], b = input.points[$1]
                    let da = pow(a.x-last.x, 2) + pow(a.y-last.y, 2)
                    let db = pow(b.x-last.x, 2) + pow(b.y-last.y, 2)
                    return da == db ? stops[$0].id < stops[$1].id : da < db
                }!
                order.append(next)
                remaining.removeAll { $0 == next }
            }
            return order
        }
        switch algorithm {
        case .sequential: partition(Array(0..<n), allowance: settings.evaluationLimit)
        case .spatialSequential: partition(spatialOrder(start: canonical[0]), allowance: settings.evaluationLimit)
        case .multiOrderSequential:
            var orders = [Array(0..<n)]
            func appendOrder(_ order: [Int]) {
                if !orders.contains(order) { orders.append(order) }
            }
            appendOrder(spatialOrder(start: canonical[0]))
            appendOrder(canonical.sorted {
                let left = stops[$0].window?.closesAt ?? input.deadline
                let right = stops[$1].window?.closesAt ?? input.deadline
                return left == right ? stops[$0].id < stops[$1].id : left < right
            })
            appendOrder(canonical.sorted {
                let left = stops[$0].window?.opensAt ?? input.departure
                let right = stops[$1].window?.opensAt ?? input.departure
                return left == right ? stops[$0].id < stops[$1].id : left < right
            })
            for start in canonical.prefix(settings.candidateOrders) {
                appendOrder(spatialOrder(start: start))
            }
            let selected = Array(orders.prefix(settings.candidateOrders))
            for (index, order) in selected.enumerated() {
                let remaining = settings.evaluationLimit - evaluations
                guard remaining > 0 else { exhausted = true; break }
                let allocation = max(1, remaining / (selected.count-index))
                partition(order, allowance: allocation)
            }
        case .greedy, .hierarchical:
            var groups = algorithm == .greedy ? Array(0..<n).map { [$0] } : canonical.map { [$0] }
            _ = consider(groups)
            while groups.count > 1 && !exhausted {
                var step: Result?
                for a in groups.indices {
                    for b in groups.indices where b > a {
                        if algorithm == .greedy && b != a+1 { continue }
                        // Bounded orientations allow directed edges without factorial local search.
                        let choices = algorithm == .greedy ? [groups[a] + groups[b]] :
                            [groups[a]+groups[b], groups[b]+groups[a],
                             Array(groups[a].reversed())+groups[b], groups[a]+Array(groups[b].reversed())]
                        for merged in choices {
                            let costs = zip(merged, merged.dropFirst()).compactMap { minutes($0, $1) }
                            guard costs.count == merged.count-1,
                                  costs.allSatisfy({ $0 <= settings.maximumLeg }),
                                  costs.reduce(0,+) <= settings.maximumClusterWalk else { continue }
                            var candidate = groups
                            candidate[a] = merged
                            candidate.remove(at: b)
                            if let result = consider(candidate), step == nil || better(result, step!) { step = result }
                        }
                    }
                }
                guard let step else { break }
                groups = step.groups
            }
        }
        return Run(result: best!, evaluations: evaluations, exhausted: exhausted, completedOrders: completedOrders, attemptedOrders: attemptedOrders,
                   matrixElements: n*n, retainedScalarEstimate: n*n + n*8)
    }
}

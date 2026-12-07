import Foundation

@main
struct SpatialBenchmark {
    static let sizes = [5, 10, 20, 50, 100]
    static let scenarios = ["dense", "chain", "barrier", "missing"]

    static func fixture(_ count: Int, _ kind: String)
        -> ([SpatialRoutePlanner.Stop], [WalkingRouting.Leg: WalkingRouting.State]) {
        let stops = (0..<count).map { index in
            let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012x", index))!
            let x = kind == "chain" ? index : index % 5 + (index / 15) * 8
            let y = kind == "chain" ? 0 : (index % 15) / 5
            return SpatialRoutePlanner.Stop(id: id,
                coordinate: .init(latitude: 35 + Double(y) * 0.002, longitude: 139 + Double(x) * 0.002))
        }
        var costs: [WalkingRouting.Leg: WalkingRouting.State] = [:]
        for a in stops.indices {
            for b in stops.indices where a != b {
                let edge = WalkingRouting.Leg(from: stops[a].coordinate, to: stops[b].coordinate)
                if kind == "missing" && (a * 11 + b * 7) % 9 == 0 { continue }
                if kind == "barrier" && a % 5 == 2 && b % 5 == 3 { costs[edge] = .unreachable; continue }
                let metres = SpatialRoutePlanner.distance(edge.from, edge.to) * 1.2
                let detour = kind == "barrier" && (a % 5 < 3) != (b % 5 < 3) ? 1_600.0 : 0
                let direction = a < b ? 1.0 : 1.25
                costs[edge] = .known(.init(seconds: (metres + detour) * direction / 1.2, metres: metres + detour))
            }
        }
        return (stops, costs)
    }

    static func exhaustive(_ input: [SpatialRoutePlanner.Stop], costs: [WalkingRouting.Leg: WalkingRouting.State],
                           preference: SpatialWalkingPreference, weights: SpatialRoutePlanner.Weights) throws -> Double {
        if input.isEmpty { return 0 }
        var best = Double.infinity
        func visit(_ order: [SpatialRoutePlanner.Stop], _ remaining: [SpatialRoutePlanner.Stop]) throws {
            if remaining.isEmpty {
                // Fixed-order DP tries every contiguous split. Every partition and
                // visitation ordering occurs under at least one permutation.
                let candidate = try SpatialRoutePlanner.recommend(order, costs: costs, preference: preference,
                    weights: weights, additionalOrders: false)
                best = min(best, candidate.score)
            } else {
                for index in remaining.indices {
                    var tail = remaining
                    let next = tail.remove(at: index)
                    try visit(order + [next], tail)
                }
            }
        }
        try visit([], input)
        return best
    }

    static func main() throws {
        print("points,scenario,boundary,compactness,connections,preferred_min,groups,singletons,walking_min,walking_m,score,fixed_score,geo_missing_or_unreachable_legs,exhaustive_gap,orders,states,matrix_edges,median_ms")
        for count in sizes {
            for scenario in scenarios {
                let (stops, costs) = fixture(count, scenario)
                let coordinates = Dictionary(uniqueKeysWithValues: stops.map { ($0.id, $0.coordinate) })
                let geoCosts = Dictionary(uniqueKeysWithValues: SpatialRoutePlanner.legs(stops.map(\.coordinate)).map { edge in
                    let metres = SpatialRoutePlanner.distance(edge.from, edge.to)
                    return (edge, WalkingRouting.State.known(.init(seconds: metres / 1.2, metres: metres)))
                })
                let baseline = SpatialRoutePlanner.Weights()
                let settings: [(SpatialRoutePlanner.Weights, Int)] = [
                    (baseline, 30), (.init(boundary: 2), 30), (.init(boundary: 4), 30),
                    (.init(compactness: 0), 30), (.init(compactness: 2), 30),
                    (.init(connections: 0), 30), (.init(connections: 1), 30), (baseline, 15), (baseline, 60)
                ]
                for (weights, minutes) in settings {
                    let preference = SpatialWalkingPreference(minutes: minutes)
                    var durations: [Double] = []
                    var output: SpatialRoutePlanner.Result?
                    for _ in 0..<5 {
                        let began = ProcessInfo.processInfo.systemUptime
                        output = try SpatialRoutePlanner.recommend(stops, costs: costs, preference: preference, weights: weights)
                        durations.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
                    }
                    let result = output!
                    let legs = result.groups.flatMap { group in
                        zip(group, group.dropFirst()).map { WalkingRouting.Leg(from: coordinates[$0]!, to: coordinates[$1]!) }
                    }
                    let used = legs.compactMap { costs[$0]?.cost }
                    precondition(result.groups.flatMap { $0 }.count == count && Set(result.groups.flatMap { $0 }).count == count)
                    precondition(legs.count == used.count)
                    let fixed = try SpatialRoutePlanner.recommend(stops, costs: costs, preference: preference,
                        weights: weights, additionalOrders: false)
                    let spatialOnly = try SpatialRoutePlanner.recommend(stops, costs: geoCosts,
                        preference: preference, weights: weights)
                    let geoFailures = spatialOnly.groups.flatMap { group in
                        zip(group, group.dropFirst()).map {
                            WalkingRouting.Leg(from: coordinates[$0]!, to: coordinates[$1]!)
                        }
                    }.count(where: { costs[$0]?.cost == nil })
                    let gap = try count == 5 ? String(result.score - exhaustive(stops, costs: costs, preference: preference, weights: weights)) : ""
                    print([String(count), scenario, String(weights.boundary), String(weights.compactness), String(weights.connections),
                        String(minutes), String(result.groups.count), String(result.groups.count(where: { $0.count == 1 })),
                        String(used.reduce(0) { $0 + $1.seconds / 60 }), String(used.reduce(0) { $0 + $1.metres }),
                        String(result.score), String(fixed.score), String(geoFailures), gap, String(result.ordersTried), String(result.statesEvaluated),
                        String(count * (count - 1)), String(durations.sorted()[2])].joined(separator: ","))
                }
            }
        }
    }
}

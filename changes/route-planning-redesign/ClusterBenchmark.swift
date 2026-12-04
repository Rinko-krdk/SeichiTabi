// Compile with ClusterPlanner, RoutePlanningProblem and RouteEvaluator.
import Foundation

@main
struct ClusterBenchmark {
    static func main() throws {
        if CommandLine.arguments.contains("--scale") {
            try scale()
            return
        }
        let softWeight = CommandLine.arguments.dropFirst().first.flatMap(Double.init) ?? 1
        let fixtures: [(String, [Double])] = [
            ("dense", [0, 2, 4, 7, 9]), ("linear", [0, 12, 22, 32, 44]),
            ("separated", [0, 4, 9, 27, 33]), ("rural", [0, 33, 65, 93]),
            ("barrier", [0, 3, 6, 9, 12]), ("asymmetric", [0, 6, 13, 21, 26]),
            ("isolated", [0, 7, 14, 21, 28]), ("windows", [0, 4, 18, 23, 28])
        ]
        print("fixture,order,budget,penalty,algorithm,feasible,walking,diameter,clusters,transfers,soft,value,finish,objective,microseconds,evaluations,exhausted,matrix_elements,retained_scalars,api_requests,sparse_elements,sparse_row_requests,missed_walk_legs,refined_elements,sparse_feasible,sparse_objective")
        for (name, positions) in fixtures {
            let n = positions.count
            // Deterministic permutations include an adverse interleaving.
            var orders = [Array(0..<n), Array((0..<n).reversed()), Array((0..<n).filter { $0%2 == 0 } + (0..<n).filter { $0%2 == 1 })]
            var seed: UInt64 = 42
            for _ in 0..<3 {
                var shuffled = Array(0..<n)
                for i in stride(from: n-1, through: 1, by: -1) {
                    seed = seed &* 6364136223846793005 &+ 1
                    shuffled.swapAt(i, Int(seed % UInt64(i+1)))
                }
                orders.append(shuffled)
            }
            for (orderIndex, order) in orders.enumerated() {
                let points = order.map { id in
                    let window: RoutePlanningProblem.TimeWindow? = name == "windows"
                        ? (id == 0 ? .init(opensAt: 50, closesAt: 75) : id == 2 ? .init(opensAt: 0, closesAt: 22) : nil) : nil
                    return ClusterPlanner.Point(stop: .init(id: String(id), window: window, duration: 10, isRequired: true),
                                                x: positions[id], y: 0)
                }
                let matrix: [[RoutePlanningProblem.TravelTime?]] = order.map { a in
                    order.map { b in
                        if name == "isolated" && a != b && (a == n-1 || b == n-1) { return .unreachable }
                        let barrier = name == "barrier" && (a < 2) != (b < 2) ? 25 : 0
                        let asymmetry = name == "asymmetric" && a > b ? 8 : 0
                        return .minutes(a == b ? 0 : Int(abs(positions[a]-positions[b])) + barrier + asymmetry)
                    }
                }
                let endpoint = ClusterPlanner.Endpoint(id: "start", x: -1, y: 0, estimate: { i,_ in
                    (max(1, Int(points[i].x / 4)), 1)
                })
                let finish = ClusterPlanner.Endpoint(id: "finish", x: 45, y: 0, estimate: { i,_ in
                    (max(1, Int(abs(45-points[i].x) / 4)), 1)
                })
                let input = ClusterPlanner.Input(start: endpoint, finish: finish, points: points, walking: matrix, departure: 0, deadline: 300,
                    transfer: { a,b,time in
                        let ride = max(5, Int(abs(points[a].x-points[b].x)/2))
                        return ((15-(time+2)%15)%15 + ride, 4)
                    })
                for budget in [30, 60] {
                    for penalty in [0.0, 12.0, 24.0] {
                        var settings = ClusterPlanner.Settings()
                        settings.maximumClusterWalk = budget
                        settings.transferPenalty = penalty
                        settings.softWeight = softWeight
                        for algorithm in ClusterPlanner.Algorithm.allCases {
                            let start = DispatchTime.now().uptimeNanoseconds
                            let run = try ClusterPlanner.solve(input, settings: settings, algorithm: algorithm)
                            let elapsed = Double(DispatchTime.now().uptimeNanoseconds-start)/1000
                            let r = run.result
                            let sparse = try ClusterPlanner.sparseRows(points: points, neighbours: 2, preserving: [])
                            var refined = sparse
                            var missed = 0
                            for group in r.groups {
                                for (a,b) in zip(group, group.dropFirst()) where !refined[a].contains(b) {
                                    missed += 1
                                    refined[a].append(b)
                                }
                            }
                            let elements = sparse.reduce(0) { $0 + $1.count }
                            let requests = sparse.filter { !$0.isEmpty }.count
                            let refinedElements = refined.reduce(0) { $0 + $1.count }
                            let sparseMatrix = matrix.enumerated().map { a, row in
                                row.enumerated().map { b, cost in
                                    a == b || sparse[a].contains(b) ? cost : nil
                                }
                            }
                            let sparseInput = ClusterPlanner.Input(start: endpoint, finish: finish,
                                points: points, walking: sparseMatrix, departure: 0, deadline: 300, transfer: input.transfer)
                            let replay = try ClusterPlanner.solve(sparseInput, settings: settings, algorithm: algorithm).result
                            print("\(name),\(orderIndex),\(budget),\(penalty),\(algorithm.rawValue),\(r.violations.isEmpty),\(r.walking),\(r.diameter),\(r.groups.count),\(r.groups.count-1),\(r.softMinutes),\(r.value),\(r.finish),\(r.objective),\(elapsed),\(run.evaluations),\(run.exhausted),\(run.matrixElements),\(run.retainedScalarEstimate),0,\(elements),\(requests),\(missed),\(refinedElements),\(replay.violations.isEmpty),\(replay.objective)")
                        }
                    }
                }
            }
        }
    }

    static func scale() throws {
        let args = CommandLine.arguments
        guard (5...6).contains(args.count), let n = Int(args[2]), let budget = Int(args[3]),
              let algorithm = ClusterPlanner.Algorithm(rawValue: args[4]) else {
            fatalError("Usage: benchmark --scale count evaluations algorithm")
        }
        let constrained = args.count == 6 && args[5] == "windows"
        let points = (0..<n).map { i in
            let window: RoutePlanningProblem.TimeWindow? = constrained
                ? (i == n-1 ? .init(opensAt: 0, closesAt: 20) : i == 0 ? .init(opensAt: 200, closesAt: 220) : nil) : nil
            return ClusterPlanner.Point(stop: .init(id: String(format: "%03d", i), window: window, duration: 5, isRequired: true),
                                 x: Double(i*3), y: Double(i%3))
        }
        let matrix: [[RoutePlanningProblem.TravelTime?]] = (0..<n).map { a in
            (0..<n).map { b in .minutes(abs(a-b)*3) }
        }
        let input = ClusterPlanner.Input(points: points, walking: matrix, departure: 0, deadline: 1440,
            transfer: { _,_,time in ((10-time%10)%10+5,2) })
        var settings = ClusterPlanner.Settings()
        settings.pointLimit = 50
        settings.evaluationLimit = budget
        let start = DispatchTime.now().uptimeNanoseconds
        let run = try ClusterPlanner.solve(input, settings: settings, algorithm: algorithm)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds-start)/1_000_000
        let r = run.result
        print("n,budget,algorithm,ms,evaluations,exhausted,feasible,objective,walking,clusters,completed_orders,attempted_orders")
        print("\(n),\(budget),\(algorithm.rawValue),\(elapsed),\(run.evaluations),\(run.exhausted),\(r.violations.isEmpty),\(r.objective),\(r.walking),\(r.groups.count),\(run.completedOrders),\(run.attemptedOrders)")
    }
}

import Foundation
import Testing
@testable import SeichiTabi

@MainActor
struct ClusterPlannerTests {
    static let fixtures: [(String, [[Int?]])] = [
        ("compact", [[0, 3, 7, 11], [3, 0, 4, 8], [7, 4, 0, 4], [11, 8, 4, 0]]),
        ("street_chain", [[0, 12, 22, 32, 44], [12, 0, 10, 20, 32], [22, 10, 0, 10, 22], [32, 20, 10, 0, 12], [44, 32, 22, 12, 0]]),
        ("separate_areas", [[0, 4, 9, 27, 33], [4, 0, 5, 23, 29], [9, 5, 0, 18, 24], [27, 23, 18, 0, 6], [33, 29, 24, 6, 0]]),
        ("barrier", [[0, 4, 25, 29], [4, 0, 22, 26], [27, 24, 0, 5], [29, 26, 6, 0]]),
        ("sparse_rural", [[0, 33, 65, 93], [33, 0, 32, 60], [65, 32, 0, 28], [93, 60, 28, 0]]),
        ("isolated", [[0, 7, nil], [8, 0, nil], [nil, nil, 0]]),
        ("kamakura", [[0, 11, 15, 23, 72], [10, 0, 7, 15, 64], [14, 7, 0, 9, 58], [22, 16, 9, 0, 54], [69, 61, 55, 51, 0]]),
        ("numazu", [[0, 29, 102, 167, 166], [30, 0, 87, 152, 151], [101, 85, 0, 67, 66], [169, 154, 69, 0, 8], [167, 152, 68, 7, 0]]),
    ]

    static func input(_ matrix: [[Int?]], windows: [Int: RoutePlanningProblem.TimeWindow] = [:]) -> ClusterPlanner.Input {
        let points = matrix.indices.map { index in
            ClusterPlanner.Point(stop: .init(id: String(index), window: windows[index],
                duration: 10, isRequired: true), x: Double(index), y: 0)
        }
        return .init(points: points, walking: matrix.map { $0.map { $0.map { .minutes($0) } } },
            departure: 0, deadline: 300, transfer: { from, to, time in
                let ride = matrix[from][to].map { max(5, ($0+1)/2) } ?? 22
                return ((15 - (time+2)%15)%15 + ride, 4)
            })
    }

    @Test func knownFixturesPreserveEverySpotAndExactDominatesGreedy() throws {
        for (_, matrix) in Self.fixtures {
            let input = Self.input(matrix)
            let settings = ClusterPlanner.Settings()
            let exact = try ClusterPlanner.solve(input, settings: settings, algorithm: .sequential)
            let greedy = try ClusterPlanner.solve(input, settings: settings, algorithm: .greedy)
            #expect(exact.result.violations.isEmpty)
            #expect(exact.result.objective <= greedy.result.objective)
            for method in ClusterPlanner.Algorithm.allCases {
                let run = try ClusterPlanner.solve(input, settings: settings, algorithm: method)
                #expect(run.result.groups.flatMap { $0 }.sorted() == Array(matrix.indices))
                #expect(run.evaluations > 0 && run.matrixElements == matrix.count * matrix.count)
            }
        }
    }

    @Test func longChainHasTwoGroupFeasiblePartition() throws {
        let matrix = Self.fixtures.first { $0.0 == "street_chain" }!.1
        let result = try ClusterPlanner.solve(Self.input(matrix), settings: .init(), algorithm: .sequential).result
        #expect(result.groups.count == 2)
        #expect(result.violations.isEmpty)
    }

    @Test func softPreferencesAllowSmallExcessAndHardBudgetsRejectIt() throws {
        var settings = ClusterPlanner.Settings()
        settings.maximumLeg = 50
        settings.maximumClusterWalk = 60
        settings.preferredWalk = 1
        settings.transferPenalty = 100
        settings.softWeight = 0.1
        let input = Self.input([[0, 8], [9, 0]])
        let soft = try ClusterPlanner.solve(input, settings: settings, algorithm: .sequential).result
        #expect(soft.groups.count == 1 && soft.softMinutes > 0)
        settings.maximumLeg = 7
        let hard = try ClusterPlanner.solve(input, settings: settings, algorithm: .sequential).result
        #expect(hard.groups.count == 2)
    }

    @Test func missingAndUnreachableWalkingCanUseMockTransfer() throws {
        var input = Self.input([[0, nil], [nil, 0]])
        let run = try ClusterPlanner.solve(input, settings: .init(), algorithm: .sequential)
        #expect(run.result.groups.count == 2 && run.result.violations.isEmpty)
        input = .init(points: input.points, walking: [[.minutes(0), .unreachable], [.unreachable, .minutes(0)]],
                      departure: 0, deadline: 300, transfer: { _,_,_ in nil })
        #expect(try !ClusterPlanner.solve(input, settings: .init(), algorithm: .sequential).result.violations.isEmpty)
    }

    @Test func windowsUseProductionEvaluatorAndWorkBudgetIsBounded() throws {
        let input = Self.input([[0, 4, 18], [4, 0, 14], [18, 14, 0]], windows: [0: .init(opensAt: 50, closesAt: 75), 2: .init(opensAt: 0, closesAt: 22)])
        #expect(try !ClusterPlanner.solve(input, settings: .init(), algorithm: .sequential).result.violations.isEmpty)
        var settings = ClusterPlanner.Settings()
        settings.evaluationLimit = 1
        let limited = try ClusterPlanner.solve(input, settings: settings, algorithm: .multiOrderSequential)
        #expect(limited.evaluations == 1 && limited.exhausted)
        settings.pointLimit = 2
        #expect(throws: ClusterPlanner.Failure.candidateLimit) {
            try ClusterPlanner.solve(input, settings: settings, algorithm: .sequential)
        }
    }

    @Test func emptyAndInvalidConfigurationFailExplicitly() throws {
        #expect(throws: ClusterPlanner.Failure.invalidInput) {
            try ClusterPlanner.solve(Self.input([]), settings: .init(), algorithm: .sequential)
        }
        var settings = ClusterPlanner.Settings()
        settings.softWeight = .nan
        #expect(throws: ClusterPlanner.Failure.invalidInput) {
            try ClusterPlanner.solve(Self.input([[0]]), settings: settings, algorithm: .sequential)
        }
    }

    @Test func spatialBaselineSeparatesOrderingFromPartitioning() throws {
        let coordinates = [0.0, 24, 4, 28]
        let matrix = coordinates.map { a in coordinates.map { b in Int(abs(a-b)) as Int? } }
        let base = Self.input(matrix)
        let points = base.points.enumerated().map { i, point in
            ClusterPlanner.Point(stop: point.stop, x: coordinates[i], y: 0)
        }
        let input = ClusterPlanner.Input(points: points, walking: base.walking,
            departure: 0, deadline: 300, transfer: base.transfer)
        let run = try ClusterPlanner.solve(input, settings: .init(), algorithm: .spatialSequential)
        #expect(run.result.groups.flatMap { $0 } == [0, 2, 1, 3])
        let multi = try ClusterPlanner.solve(input, settings: .init(), algorithm: .multiOrderSequential)
        #expect(multi.result.objective <= run.result.objective)
        #expect(multi.evaluations <= 8 * 8)
    }

    @Test func deadlineAndClosingBoundaryRemainHard() throws {
        let base = Self.input([[0]])
        let closes = RoutePlanningProblem.Stop(id: "0", window: .init(opensAt: 0, closesAt: 10),
                                               duration: 10, isRequired: true)
        let input = ClusterPlanner.Input(points: [.init(stop: closes, x: 0, y: 0)],
            walking: base.walking, departure: 0, deadline: 10, transfer: base.transfer)
        #expect(try ClusterPlanner.solve(input, settings: .init(), algorithm: .sequential).result.violations.isEmpty)
        let late = ClusterPlanner.Input(points: input.points, walking: base.walking,
            departure: 1, deadline: 10, transfer: base.transfer)
        #expect(try !ClusterPlanner.solve(late, settings: .init(), algorithm: .sequential).result.violations.isEmpty)
    }

    @Test func timeWindowOrderRecoversFeasibilityWithoutRemovingOriginalIncumbent() throws {
        let base = Self.input([[0, 4, 18], [4, 0, 14], [18, 14, 0]],
                              windows: [0: .init(opensAt: 50, closesAt: 75), 2: .init(opensAt: 0, closesAt: 22)])
        let result = try ClusterPlanner.solve(base, settings: .init(), algorithm: .multiOrderSequential)
        #expect(result.hasFeasibleSolution)
        #expect(result.result.groups.flatMap { $0 }.first == 2)
        let normal = Self.input([[0, 8], [8, 0]])
        var settings = ClusterPlanner.Settings()
        settings.evaluationLimit = 1
        let limited = try ClusterPlanner.solve(normal, settings: settings, algorithm: .multiOrderSequential)
        #expect(limited.hasFeasibleSolution && limited.exhausted)
        #expect(limited.result.groups.flatMap { $0 } == [0, 1])
        #expect(limited.completedOrders == 0 && limited.attemptedOrders == 1)
        // Later spatial orders cannot replace a feasible original-order incumbent
        // with a cheaper candidate that uses unavailable directed connections.
        let directed = Self.input([[0, 4, nil], [nil, 0, 4], [nil, nil, 0]])
        let coordinates = [2.0, 0, 1]
        let originalOnly = ClusterPlanner.Input(points: directed.points.enumerated().map { index, point in
            .init(stop: point.stop, x: coordinates[index], y: 0)
        }, walking: directed.walking, departure: 0, deadline: 300, transfer: { _,_,_ in nil })
        let retained = try ClusterPlanner.solve(originalOnly, settings: .init(), algorithm: .multiOrderSequential)
        #expect(retained.hasFeasibleSolution && retained.attemptedOrders > 1)
        #expect(retained.result.groups == [[0, 1, 2]])
    }

    @Test func endpointsAreChargedAndCanMakeWholeItineraryInfeasible() throws {
        var input = Self.input([[0]])
        input.start = .init(id: "hotel", x: -1, y: 0, estimate: { _,time in
            #expect(time == 0)
            return (5, 2)
        })
        input.finish = .init(id: "hotel", x: -1, y: 0, estimate: { _,time in
            #expect(time == 17)
            return (8, 3)
        })
        let result = try ClusterPlanner.solve(input, settings: .init(), algorithm: .sequential)
        #expect(result.result.finish == 28 && result.result.walking == 5 && result.result.transit == 13)
        let lateArrival = ClusterPlanner.Input(start: input.start, finish: input.finish,
            points: input.points, walking: input.walking, departure: 0, deadline: 25, transfer: input.transfer)
        #expect(try ClusterPlanner.solve(lateArrival, settings: .init(), algorithm: .sequential)
            .result.violations.contains("deadline"))
        input.finish = .init(id: "hotel", x: -1, y: 0, estimate: { _,_ in nil })
        #expect(try !ClusterPlanner.solve(input, settings: .init(), algorithm: .sequential).hasFeasibleSolution)
    }

    @Test func largeInputsHaveBoundedSearchAndSparseRowsPreserveIncumbent() throws {
        for n in [15, 20, 30, 50] {
            let matrix = (0..<n).map { a in (0..<n).map { b in abs(a-b) as Int? } }
            let input = Self.input(matrix)
            var settings = ClusterPlanner.Settings()
            settings.pointLimit = 50
            settings.evaluationLimit = 3
            let run = try ClusterPlanner.solve(input, settings: settings, algorithm: .multiOrderSequential)
            #expect(run.evaluations <= 3 && run.exhausted)
            #expect(run.result.groups.flatMap { $0 }.sorted() == Array(0..<n))
            let order = Array((0..<n).reversed())
            let rows = try ClusterPlanner.sparseRows(points: input.points, neighbours: 2, preserving: order)
            for (a, b) in zip(order, order.dropFirst()) { #expect(rows[a].contains(b)) }
            #expect(rows.reduce(0) { $0 + $1.count } <= 3*n)
        }
    }
}

import Foundation

/// Explicit acquisition → bounded search → refinement → selected geometry.
/// No network work occurs inside ClusterPlanner or RouteEvaluator.
nonisolated enum WalkingClusterPipeline {
    enum Strategy: Sendable {
        case dense
        case sparse(neighbours: Int, refinementRounds: Int, legsPerRound: Int)
    }
    struct Request: Sendable {
        let spots: [WalkingRouting.Spot]
        let start: WalkingRouting.Location
        let end: WalkingRouting.Location
        let departure: Int
        let deadline: Int
        var settings = ClusterPlanner.Settings()
        var strategy = Strategy.dense
        var fetchGeometry = true
        /// M2 costs are injected simulations, never verified transit schedules.
        let transfer: @Sendable (Int, Int, Int) -> (minutes: Int, walking: Int)?
    }
    enum Validation: String, Sendable {
        case walkingValidated, incompleteData, constraintConflicts, routeCostsChanged
    }
    struct Output: Sendable {
        let run: ClusterPlanner.Run?
        let localItinerary: RouteItinerary?
        let states: [WalkingRouting.Leg: WalkingRouting.State]
        let selectedLegs: [WalkingRouting.Leg]
        let geometries: [WalkingRouting.Leg: WalkingRouting.Geometry]
        let geometryFailures: [WalkingRouting.Leg: WalkingRouting.Failure]
        let discrepancies: [WalkingRouting.Leg]
        let validation: Validation
        let issues: [String]
        let metrics: WalkingRouting.Metrics
        let matrixMetrics: WalkingRouting.Metrics
        let refinementRounds: Int
        let solverEvaluations: Int
        let optimisationSeconds: Double
        let totalSeconds: Double
        let unknownConnections: Int
        let transportationVerified = false
        /// Only selected pedestrian connections; excludes simulated transit access.
        var pedestrianMetres: Double? {
            var metres = 0.0
            for leg in selectedLegs {
                guard let cost = states[leg]?.cost else { return nil }
                metres += cost.metres
            }
            return metres
        }
    }

    static func plan(_ request: Request, provider: any WalkingRoutingProvider) async throws -> Output {
        try Task.checkCancellation()
        try validate(request)
        return try await compute(request, provider: provider, fixedOrder: false)
    }

    /// Independent fixed-membership, fixed-order recalculation at the supplied
    /// entry time. The caller owns downstream invalidation; it never rearranges
    /// another cluster or proves global transportation feasibility.
    static func recalculate(_ request: Request, provider: any WalkingRoutingProvider) async throws -> Output {
        try Task.checkCancellation()
        try validate(request)
        return try await compute(request, provider: provider, fixedOrder: true)
    }

    private static func validate(_ request: Request) throws {
        guard request.spots.count <= request.settings.pointLimit, request.spots.count <= 50,
              request.start.coordinate.isValid, request.end.coordinate.isValid,
              !request.start.id.isEmpty, !request.end.id.isEmpty,
              request.spots.allSatisfy({ $0.coordinate.isValid }),
              Set(request.spots.map { $0.stop.id }).count == request.spots.count,
              request.departure >= 0, request.departure < request.deadline, request.deadline <= 1440,
              request.settings.maximumLeg >= 0, request.settings.maximumClusterWalk >= 0,
              request.settings.evaluationLimit > 0 else {
            throw WalkingRouting.Failure.invalidInput
        }
        // IDs carry domain identity; conflicting coordinates must never imply a free leg.
        var locations: [String: SpotCoordinate] = [:]
        for (id, coordinate) in [(request.start.id, request.start.coordinate), (request.end.id, request.end.coordinate)]
            + request.spots.map({ ($0.stop.id, $0.coordinate) }) {
            if let previous = locations[id], previous != coordinate { throw WalkingRouting.Failure.invalidInput }
            locations[id] = coordinate
        }
        if case .sparse(let neighbours, let rounds, let legs) = request.strategy {
            guard (0...50).contains(neighbours), (0...4).contains(rounds), (1...256).contains(legs) else {
                throw WalkingRouting.Failure.invalidInput
            }
        }
    }

    private static func compute(_ request: Request, provider: any WalkingRoutingProvider,
                                fixedOrder: Bool) async throws -> Output {
        let began = Date()
        let spots = request.spots
        // A local equirectangular projection is only a candidate heuristic.
        // Verified route costs always come from the provider.
        let origin = request.start.coordinate
        let points = spots.map { spot in
            ClusterPlanner.Point(stop: spot.stop,
                x: (spot.coordinate.longitude-origin.longitude) * cos(origin.latitude * .pi / 180) * 111_195,
                y: (spot.coordinate.latitude-origin.latitude) * 111_195)
        }
        func leg(_ a: SpotCoordinate, _ b: SpotCoordinate) -> WalkingRouting.Leg { .init(from: a, to: b) }
        let direct = leg(request.start.coordinate, request.end.coordinate)
        var all = Set<WalkingRouting.Leg>()
        for a in spots {
            all.insert(leg(request.start.coordinate, a.coordinate))
            all.insert(leg(a.coordinate, request.end.coordinate))
            for b in spots where a.coordinate != b.coordinate { all.insert(leg(a.coordinate, b.coordinate)) }
        }
        if spots.isEmpty { all.insert(direct) }
        var initial = Set<WalkingRouting.Leg>()
        for spot in spots {
            initial.insert(leg(request.start.coordinate, spot.coordinate))
            initial.insert(leg(spot.coordinate, request.end.coordinate))
        }
        if spots.isEmpty { initial.insert(direct) }
        else if fixedOrder {
            for (a,b) in zip(spots, spots.dropFirst()) { initial.insert(leg(a.coordinate, b.coordinate)) }
        } else {
            switch request.strategy {
            case .dense: initial = all
            case .sparse(let neighbours, _, _):
                let rows = try ClusterPlanner.sparseRows(points: points, neighbours: neighbours,
                                                        preserving: Array(points.indices))
                for a in rows.indices { for b in rows[a] { initial.insert(leg(spots[a].coordinate, spots[b].coordinate)) } }
            }
        }
        var states: [WalkingRouting.Leg: WalkingRouting.State] = [:]
        for coordinate in spots.map(\.coordinate) + [request.start.coordinate, request.end.coordinate] {
            states[leg(coordinate, coordinate)] = .known(.init(seconds: 0, metres: 0))
        }
        var metrics = WalkingRouting.Metrics()
        func ordered(_ legs: Set<WalkingRouting.Leg>) -> [WalkingRouting.Leg] {
            legs.sorted {
                let a = WalkingRouting.distance($0.from, $0.to), b = WalkingRouting.distance($1.from, $1.to)
                if a != b { return a < b }
                return [$0.from.latitude, $0.from.longitude, $0.to.latitude, $0.to.longitude]
                    .lexicographicallyPrecedes([$1.from.latitude, $1.from.longitude, $1.to.latitude, $1.to.longitude])
            }
        }
        func acquire(_ legs: Set<WalkingRouting.Leg>) async throws {
            let pending = ordered(legs.filter { (states[$0] ?? .unknown).needsData })
            guard !pending.isEmpty else { return }
            let reply = try await provider.matrix(pending)
            try Task.checkCancellation()
            for edge in pending {
                let state = reply.states[edge] ?? .unknown
                if case .known(let cost) = state, !cost.isValid { states[edge] = .unknown }
                else { states[edge] = state }
            }
            metrics.add(reply.metrics)
        }
        try await acquire(initial)
        var run: ClusterPlanner.Run?
        var fixedVisits: RouteItinerary?
        var selected: [WalkingRouting.Leg] = []
        var required = Set<WalkingRouting.Leg>()
        var optimisation = 0.0
        var rounds = 0
        var totalEvaluations = 0
        var incumbent: ClusterPlanner.Run?
        let permittedRounds: Int
        if case .sparse(_, let limit, _) = request.strategy, !fixedOrder {
            permittedRounds = min(limit, request.settings.evaluationLimit-1)
        } else { permittedRounds = 0 }
        func prefer(_ a: ClusterPlanner.Result, _ b: ClusterPlanner.Result) -> Bool {
            if a.value != b.value { return a.value > b.value }
            if a.objective != b.objective { return a.objective < b.objective }
            return a.finish < b.finish
        }
        func select(_ groups: [[Int]]) {
            selected = []; required = []
            selected.append(leg(request.start.coordinate, spots[groups[0][0]].coordinate))
            for group in groups {
                for (a,b) in zip(group, group.dropFirst()) { selected.append(leg(spots[a].coordinate, spots[b].coordinate)) }
                if !fixedOrder {
                    for a in group { for b in group where a != b { required.insert(leg(spots[a].coordinate, spots[b].coordinate)) } }
                }
            }
            selected.append(leg(spots[groups.last!.last!].coordinate, request.end.coordinate))
            required.formUnion(selected)
        }
        func makeInput() -> ClusterPlanner.Input {
            let table = states
            let matrix: [[RoutePlanningProblem.TravelTime?]] = spots.map { a in spots.map { b in
                if a.coordinate == b.coordinate { return .minutes(0) }
                switch table[leg(a.coordinate,b.coordinate)] ?? .unknown {
                case .known(let cost): return .minutes(cost.minutes)
                case .unreachable: return .unreachable
                default: return nil
                }
            } }
            return .init(start: .init(id: request.start.id, x: 0, y: 0, estimate: { i,_ in
                table[leg(request.start.coordinate, spots[i].coordinate)]?.cost.map { (0, $0.minutes) }
            }), finish: .init(id: request.end.id, x: 0, y: 0, estimate: { i,_ in
                table[leg(spots[i].coordinate, request.end.coordinate)]?.cost.map { (0, $0.minutes) }
            }), points: points, walking: matrix, departure: request.departure,
                deadline: request.deadline, transfer: request.transfer)
        }
        func solve() throws {
            let tick = Date()
            defer { optimisation += Date().timeIntervalSince(tick) }
            selected = []; required = []
            if spots.isEmpty { selected = [direct]; required = [direct]; return }
            let groups: [[Int]]
            if fixedOrder {
                groups = [Array(spots.indices)]
                var matrix: [String: [String: RoutePlanningProblem.TravelTime]] = [:]
                let localSpots = spots.map(\.stop)
                for edge in RoutePlanningProblem.requiredLegs(startID: request.start.id, endID: request.end.id,
                                                             stopIDs: Set(localSpots.map(\.id))) {
                    let coordinates = Dictionary(spots.map { ($0.stop.id, $0.coordinate) }, uniquingKeysWith: { a,_ in a })
                    let a = edge.from == request.start.id ? request.start.coordinate : coordinates[edge.from]!
                    let b = edge.to == request.end.id ? request.end.coordinate : coordinates[edge.to]!
                    let state = states[leg(a,b)] ?? .unknown
                    matrix[edge.from, default: [:]][edge.to] = a == b ? .minutes(0) : state.cost.map { .minutes($0.minutes) } ?? .unreachable
                }
                let problem = try RoutePlanningProblem(startID: request.start.id, endID: request.end.id,
                    window: .init(opensAt: request.departure, closesAt: request.deadline), stops: localSpots, travelTimes: matrix)
                fixedVisits = RouteEvaluator(problem: problem).evaluate(order: localSpots.map(\.id))
            } else {
                var settings = request.settings
                settings.evaluationLimit = max(1, (request.settings.evaluationLimit-totalEvaluations) / (permittedRounds-rounds+1))
                let latest = try ClusterPlanner.solve(makeInput(), settings: settings, algorithm: .multiOrderSequential)
                totalEvaluations += latest.evaluations
                // Across refinement rounds costs only become known. Keep the current
                // fully rescored run; never keep an old score computed from missing data.
                run = latest
                groups = latest.result.groups
            }
            select(groups)
            if let run, run.hasFeasibleSolution,
               required.allSatisfy({ !(states[$0] ?? .unknown).needsData }),
               incumbent == nil || prefer(run.result, incumbent!.result) {
                incumbent = run
            }
        }
        try solve()
        if !fixedOrder, case .sparse(_, _, let perRound) = request.strategy {
            for _ in 0..<permittedRounds {
                let necessary = ordered(required.filter { (states[$0] ?? .unknown).needsData })
                // Explore additional nearby unknown links across preliminary groups;
                // preliminary membership never permanently removes a connection.
                let extra = ordered(all.filter { (states[$0] ?? .unknown).needsData && !required.contains($0) })
                let pending = Set((necessary + extra).prefix(perRound))
                guard !pending.isEmpty else { break }
                try await acquire(pending)
                rounds += 1
                try Task.checkCancellation()
                try solve()
            }
        }
        if let incumbent, let latest = run,
           !latest.hasFeasibleSolution || required.contains(where: { (states[$0] ?? .unknown).needsData })
                || prefer(incumbent.result, latest.result) {
            // All incumbent scoring edges were known before refinement and are
            // immutable within this operation. Preserve its solution, but report
            // the latest search status rather than an old completion claim.
            run = .init(result: incumbent.result, evaluations: latest.evaluations,
                exhausted: latest.exhausted, completedOrders: latest.completedOrders,
                attemptedOrders: latest.attemptedOrders, matrixElements: latest.matrixElements,
                retainedScalarEstimate: latest.retainedScalarEstimate)
            select(incumbent.result.groups)
        }
        let missing = required.contains { (states[$0] ?? .unknown).needsData }
        var issues = run?.result.violations ?? []
        if fixedOrder && !spots.isEmpty && fixedVisits == nil { issues.append("local time window or deadline") }
        if selected.contains(where: { states[$0] == .unreachable }) { issues.append("walking unreachable") }
        let groups = run?.result.groups ?? [Array(spots.indices)]
        // Validate pedestrian endpoints as well as internal legs. Transfer access
        // walking remains the injected transportation provider's responsibility.
        if selected.contains(where: { (states[$0]?.cost?.minutes ?? 0) > request.settings.maximumLeg }) {
            issues.append("walking leg budget")
        }
        for (index, group) in groups.enumerated() {
            var edges = zip(group, group.dropFirst()).map { leg(spots[$0].coordinate, spots[$1].coordinate) }
            if index == 0, let first = selected.first { edges.append(first) }
            if index == groups.count-1, let last = selected.last, !spots.isEmpty { edges.append(last) }
            let walking = edges.reduce(0) { $0 + (states[$1]?.cost?.minutes ?? 0) }
            if walking > request.settings.maximumClusterWalk { issues.append("cluster walking budget including endpoints") }
        }
        if spots.isEmpty, let cost = states[direct]?.cost, request.departure + cost.minutes > request.deadline {
            issues.append("deadline")
        }
        var geometries: [WalkingRouting.Leg: WalkingRouting.Geometry] = [:]
        var failures: [WalkingRouting.Leg: WalkingRouting.Failure] = [:]
        var discrepancies: [WalkingRouting.Leg] = []
        let matrixMetrics = metrics
        // Geometry failures do not erase a matrix-validated route.
        if request.fetchGeometry && !missing && issues.isEmpty {
            for edge in ordered(Set(selected)) where states[edge]?.cost != nil {
                try Task.checkCancellation()
                let reply: WalkingRouting.GeometryReply
                do { reply = try await provider.geometry(edge) }
                catch is CancellationError { throw CancellationError() }
                catch { reply = .init(geometry: nil, failure: error as? WalkingRouting.Failure ?? .network) }
                try Task.checkCancellation()
                metrics.add(reply.metrics)
                if let geometry = reply.geometry, geometry.leg == edge, geometry.cost.isValid {
                    geometries[edge] = geometry
                    let cost = states[edge]!.cost!
                    if geometry.cost.minutes != cost.minutes
                        || abs(geometry.cost.seconds-cost.seconds) > max(120, cost.seconds * 0.25)
                        || abs(geometry.cost.metres-cost.metres) > max(100, cost.metres * 0.25) {
                        discrepancies.append(edge)
                    }
                } else { failures[edge] = reply.failure ?? .malformedResponse }
            }
        }
        let validation: Validation = missing ? .incompleteData : !issues.isEmpty ? .constraintConflicts
            : !discrepancies.isEmpty ? .routeCostsChanged : .walkingValidated
        try Task.checkCancellation()
        return Output(run: run, localItinerary: fixedVisits, states: states, selectedLegs: selected, geometries: geometries,
            geometryFailures: failures, discrepancies: discrepancies, validation: validation, issues: issues,
            metrics: metrics, matrixMetrics: matrixMetrics, refinementRounds: rounds, solverEvaluations: totalEvaluations, optimisationSeconds: optimisation,
            totalSeconds: Date().timeIntervalSince(began),
            unknownConnections: all.filter { (states[$0] ?? .unknown).needsData }.count)
    }
}

/// Session owner for async replacement/cancellation; no persistence or UI binding.
actor WalkingClusterCoordinator {
    private var operation: Task<WalkingClusterPipeline.Output, Error>?
    private var generation = UUID()

    func plan(_ request: WalkingClusterPipeline.Request, provider: any WalkingRoutingProvider) async throws -> WalkingClusterPipeline.Output {
        operation?.cancel()
        let token = UUID()
        generation = token
        let task = Task.detached { try await WalkingClusterPipeline.plan(request, provider: provider) }
        operation = task
        return try await withTaskCancellationHandler {
            let result = try await task.value
            try Task.checkCancellation()
            guard generation == token else { throw CancellationError() }
            operation = nil
            return result
        } onCancel: { task.cancel() }
    }
    func cancel() { generation = UUID(); operation?.cancel(); operation = nil }
}

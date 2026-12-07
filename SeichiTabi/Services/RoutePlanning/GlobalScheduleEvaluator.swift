import Foundation

/// Pure forward propagation. The orchestration layer supplies exact-time estimates.
nonisolated enum GlobalScheduleEvaluator {
    struct Cluster: Equatable, Sendable {
        let id: String
        let spotIDs: [String]
        var locked = false
    }
    enum Connection: Sendable { case walking, transit }
    struct Input: Sendable {
        let sessionID: UUID
        /// Absolute anchor for minute zero. All windows use elapsed minutes on
        /// this same axis; wall-clock/DST conversion belongs to the input adapter.
        let referenceDate: Date
        let timeZoneIdentifier: String
        let spots: [WalkingRouting.Spot]
        let clusters: [Cluster]
        let start: WalkingRouting.Location
        let end: WalkingRouting.Location
        let departure: Int
        let deadline: Int
        var walking: [WalkingRouting.Leg: WalkingRouting.State]
        var startConnection = Connection.walking
        var endConnection = Connection.walking
        var bufferMinutes = 5
        var maximumWalkingLeg = 12
        var maximumClusterWalking = 30
        var manualCosts: [TransitRouting.Leg: TransitRouting.ManualCost] = [:]
        var changedGeometry: Set<WalkingRouting.Leg> = []
        func date(_ minute: Int) -> Date { referenceDate.addingTimeInterval(Double(minute)*60) }
    }
    enum Status: String, Sendable { case validated, validatedWithManualCosts, simulated, partial, conflicts }
    struct VisitCluster: Sendable {
        let cluster: Cluster
        let arrival: Int?
        let departure: Int?
        let visits: [RouteItinerary.Visit]
    }
    struct Segment: Sendable {
        let originID: String
        let destinationID: String
        let from: Int
        let to: Int?
        let buffer: Int
        let walking: Bool
        let state: TransitRouting.State?
        let query: TransitRouting.Query?
        var walkingState: WalkingRouting.State? = nil
    }
    struct Evaluation: Sendable {
        let status: Status
        let isComplete: Bool
        let clusters: [VisitCluster]
        let segments: [Segment]
        let finish: Int?
        let issues: [String]
        var notes: [String] = []
        let nextQuery: TransitRouting.Query?
        let walkingMinutes: Int
        let visitingMinutes: Int
        let waitingMinutes: Int
        let transitMinutes: Int
        let bufferMinutes: Int
        let omittedOptionalIDs: [String]
    }
    enum Failure: Error { case invalidInput }

    static func validate(_ input: Input) throws {
        let ids = input.spots.map { $0.stop.id }
        let members = input.clusters.flatMap(\.spotIDs)
        guard input.referenceDate.timeIntervalSince1970.isFinite,
              TimeZone(identifier:input.timeZoneIdentifier) != nil,
              input.departure >= 0,input.departure < input.deadline,input.deadline <= 1440,
              input.spots.count <= 50, Set(ids).count == ids.count, ids.allSatisfy({ !$0.isEmpty }),
              Set(input.clusters.map(\.id)).count == input.clusters.count,
              input.clusters.allSatisfy({ !$0.id.isEmpty && !$0.spotIDs.isEmpty }),
              Set(members).count == members.count, Set(members).isSubset(of:Set(ids)),
              input.start.coordinate.isValid,input.end.coordinate.isValid,
              !input.start.id.isEmpty,!input.end.id.isEmpty,
              input.spots.allSatisfy({ $0.coordinate.isValid && (1...1440).contains($0.stop.duration)
                  && $0.stop.window?.isWithinDay != false }),
              (0...1440).contains(input.bufferMinutes),input.maximumWalkingLeg >= 0,input.maximumClusterWalking >= 0,
              !input.clusters.isEmpty || input.startConnection == input.endConnection else { throw Failure.invalidInput }
        var coordinates: [String:SpotCoordinate] = [:]
        for (id,coordinate) in [(input.start.id,input.start.coordinate),(input.end.id,input.end.coordinate)]
            + input.spots.map({ ($0.stop.id,$0.coordinate) }) {
            if let old = coordinates[id], old != coordinate { throw Failure.invalidInput }
            coordinates[id] = coordinate
        }
        guard input.walking.values.allSatisfy({ if case .known(let cost) = $0 { return cost.isValid }; return true }),
              input.manualCosts.allSatisfy({ leg,cost in
                  cost.estimate(for:.init(leg:leg,timing:cost.confirmedTiming))?.isValid == true
              }) else { throw Failure.invalidInput }
    }

    static func evaluate(_ input: Input, estimates: [TransitRouting.Query: TransitRouting.State]) throws -> Evaluation {
        try validate(input)
        let byID = Dictionary(uniqueKeysWithValues:input.spots.map { ($0.stop.id,$0) })
        let members = Set(input.clusters.flatMap(\.spotIDs))
        var issues = input.spots.filter { $0.stop.isRequired && !members.contains($0.stop.id) }.map { "required spot omitted: " + $0.stop.id }
        // Reuse exact visit-window semantics with zero self movement; physical
        // walking is checked explicitly before invoking advance.
        let problem = try RoutePlanningProblem(startID:input.start.id,endID:input.end.id,
            window:.init(opensAt:input.departure,closesAt:input.deadline),stops:input.spots.map(\.stop),
            travelTimes:Dictionary(grouping:RoutePlanningProblem.requiredLegs(startID:input.start.id,endID:input.end.id,stopIDs:Set(byID.keys)),by:\.from)
                .mapValues { Dictionary(uniqueKeysWithValues:$0.map { ($0.to,RoutePlanningProblem.TravelTime.unreachable) }) })
        let evaluator = RouteEvaluator(problem:problem)
        var clock = input.departure
        var segments: [Segment] = [], clusters: [VisitCluster] = []
        var notes: [String] = []
        var next: TransitRouting.Query?
        var complete = true, provisional = false, simulated = false, manual = false
        var walking = 0, visiting = 0, waiting = 0, transit = 0, buffers = 0
        var current = input.start
        var clusterWalk = 0
        func move(to destination: WalkingRouting.Location, connection: Connection) -> Bool {
            let edge = WalkingRouting.Leg(from:current.coordinate,to:destination.coordinate)
            let began = clock
            if connection == .walking || edge.from == edge.to {
                let state = edge.from == edge.to ? WalkingRouting.State.known(.init(seconds:0,metres:0)) : input.walking[edge] ?? .unknown
                guard let cost = state.cost else {
                    if state == .unreachable { issues.append("walking unavailable: \(current.id) → \(destination.id)") }
                    segments.append(.init(originID:current.id,destinationID:destination.id,from:began,to:nil,buffer:0,walking:true,state:nil,query:nil,walkingState:state))
                    complete = false; return false
                }
                if cost.minutes > input.maximumWalkingLeg { issues.append("walking leg budget: \(current.id) → \(destination.id)") }
                if input.changedGeometry.contains(edge) { provisional = true; notes.append("walking cost requires refresh: \(current.id) → \(destination.id)") }
                clock += cost.minutes; walking += cost.minutes; clusterWalk += cost.minutes
                segments.append(.init(originID:current.id,destinationID:destination.id,from:began,to:clock,buffer:0,walking:true,state:nil,query:nil,walkingState:state))
            } else {
                let depart = clock + input.bufferMinutes
                let query = TransitRouting.Query(leg:.init(origin:edge.from,destination:edge.to),timing:.depart(input.date(depart)))
                let state: TransitRouting.State
                if let override = input.manualCosts[query.leg], let cost = override.estimate(for:query) { state = .known(cost) }
                else { state = estimates[query] ?? .missing(.notRequested) }
                guard let estimate = state.estimate, estimate.applies(to:query), estimate.reliability != .unreliable else {
                    segments.append(.init(originID:current.id,destinationID:destination.id,from:began,to:nil,
                                          buffer:input.bufferMinutes,walking:false,state:state,query:query))
                    if estimates[query] == nil && input.manualCosts[query.leg] == nil { next = query }
                    if case .unavailable(let reason) = state {
                        let message = "transport unavailable: \(current.id) → \(destination.id): \(reason.rawValue)"
                        if reason == .noService { issues.append(message) } else { notes.append(message) }
                    }
                    if case .known = state { notes.append("unreliable transportation estimate: \(current.id) → \(destination.id)") }
                    complete = false; return false
                }
                let minutes = ceil(estimate.arrival.timeIntervalSince(input.referenceDate)/60)
                guard minutes.isFinite, let arrival = Int(exactly:minutes), arrival >= depart else {
                    notes.append("invalid transport arrival: \(current.id) → \(destination.id)")
                    complete = false; provisional = true; return false
                }
                clock = arrival; buffers += input.bufferMinutes; transit += arrival-depart
                simulated = simulated || estimate.source == .simulated || estimate.reliability == .simulated
                manual = manual || estimate.source == .user
                provisional = provisional || [.unvalidated,.needsConfirmation].contains(estimate.reliability)
                if estimate.reliability == .needsConfirmation { notes.append("manual duration needs reconfirmation: \(current.id) → \(destination.id)") }
                if estimate.reliability == .unvalidated { notes.append("provider coverage not validated: \(current.id) → \(destination.id)") }
                segments.append(.init(originID:current.id,destinationID:destination.id,from:began,to:clock,
                                      buffer:input.bufferMinutes,walking:false,state:state,query:query))
            }
            current = destination
            return true
        }
        var canContinue = true
        for (index,cluster) in input.clusters.enumerated() {
            clusterWalk = 0
            var visits: [RouteItinerary.Visit] = []
            let began = clock
            for (offset,id) in cluster.spotIDs.enumerated() {
                let spot = byID[id]!
                let connection = offset > 0 ? Connection.walking : index == 0 ? input.startConnection : .transit
                guard move(to:.init(id:id,coordinate:spot.coordinate),connection:connection) else { canContinue = false; break }
                let arrival = clock
                if let step = evaluator.advance(.init(locationID:id,time:clock),to:spot.stop) {
                    visits.append(step.visit); clock = step.progress.time
                    waiting += step.visit.visitStart-arrival
                } else {
                    issues.append("time window or deadline: " + id)
                    let visitStart = max(clock,spot.stop.window?.opensAt ?? clock)
                    visits.append(.init(stopID:id,arrival:clock,visitStart:visitStart,departure:visitStart+spot.stop.duration))
                    waiting += visitStart-clock; clock = visitStart+spot.stop.duration
                }
                visiting += spot.stop.duration
            }
            if clusterWalk > input.maximumClusterWalking { issues.append("cluster walking budget: " + cluster.id) }
            if !canContinue {
                clusters.append(.init(cluster:cluster,arrival:visits.first?.arrival,departure:nil,visits:visits))
                break
            }
            clusters.append(.init(cluster:cluster,arrival:visits.first?.arrival ?? began,departure:clock,visits:visits))
        }
        if canContinue {
            if input.clusters.isEmpty { clusterWalk = 0 }
            let connection = input.clusters.isEmpty ? input.startConnection : input.endConnection
            if !move(to:input.end,connection:connection) { canContinue = false }
            if clusterWalk > input.maximumClusterWalking { issues.append("final cluster walking budget") }
        }
        if clock > input.deadline { issues.append("overall deadline") }
        let status: Status = !issues.isEmpty ? .conflicts : !complete || provisional ? .partial : simulated ? .simulated
            : manual ? .validatedWithManualCosts : .validated
        return .init(status:status,isComplete:complete && canContinue,clusters:clusters,segments:segments,
                     finish:complete && canContinue ? clock : nil,issues:issues,notes:notes,nextQuery:next,
                     walkingMinutes:walking,visitingMinutes:visiting,waitingMinutes:waiting,transitMinutes:transit,
                     bufferMinutes:buffers,omittedOptionalIDs:input.spots.filter { !$0.stop.isRequired && !members.contains($0.stop.id) }.map { $0.stop.id })
    }
}

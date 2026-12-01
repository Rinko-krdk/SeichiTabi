nonisolated struct RouteItinerary: Equatable, Sendable {
    struct Visit: Equatable, Sendable {
        let stopID: String
        let arrival: Int
        let visitStart: Int
        let departure: Int
    }

    let visits: [Visit]
    let endArrival: Int
    let score: Int
    let travelMinutes: Int
    let waitingMinutes: Int
    let visitingMinutes: Int
}

nonisolated struct RouteEvaluator: Sendable {
    struct Progress: Sendable {
        let locationID: String
        let time: Int
        var score = 0
        var travelMinutes = 0
        var waitingMinutes = 0
        var visitingMinutes = 0
    }

    let problem: RoutePlanningProblem

    var start: Progress {
        Progress(locationID: problem.startID, time: problem.window.opensAt)
    }

    func evaluate(order: [String]) -> RouteItinerary? {
        var progress = start
        var seen: Set<String> = []
        var visits: [RouteItinerary.Visit] = []
        for id in order {
            guard let stop = problem.stopsByID[id], seen.insert(id).inserted,
                  let step = advance(progress, to: stop) else { return nil }
            progress = step.progress
            visits.append(step.visit)
        }
        guard problem.stops.allSatisfy({ !$0.isRequired || seen.contains($0.id) }) else { return nil }
        return finish(progress, visits: visits)
    }

    func advance(_ progress: Progress, to stop: RoutePlanningProblem.Stop)
        -> (visit: RouteItinerary.Visit, progress: Progress)? {
        let closesAt = min(stop.window?.closesAt ?? problem.window.closesAt, problem.window.closesAt)
        guard let travel = problem.travelMinutes(from: progress.locationID, to: stop.id),
              travel <= closesAt - progress.time else { return nil }
        let arrival = progress.time + travel
        let visitStart = max(arrival, stop.window?.opensAt ?? arrival)
        guard stop.duration <= closesAt - visitStart else { return nil }

        let departure = visitStart + stop.duration
        let visit = RouteItinerary.Visit(stopID: stop.id, arrival: arrival, visitStart: visitStart, departure: departure)
        let next = Progress(
            locationID: stop.id, time: departure, score: progress.score + stop.priority.rawValue,
            travelMinutes: progress.travelMinutes + travel, waitingMinutes: progress.waitingMinutes + visitStart - arrival,
            visitingMinutes: progress.visitingMinutes + stop.duration
        )
        return (visit, next)
    }

    func travelToEnd(from progress: Progress) -> Int? {
        guard let travel = problem.travelMinutes(from: progress.locationID, to: problem.endID),
              travel <= problem.window.closesAt - progress.time else { return nil }
        return travel
    }

    // Callers check mandatory membership before accepting a complete itinerary.
    func finish(_ progress: Progress, visits: [RouteItinerary.Visit]) -> RouteItinerary? {
        guard let travel = travelToEnd(from: progress) else { return nil }
        return RouteItinerary(
            visits: visits, endArrival: progress.time + travel, score: progress.score,
            travelMinutes: progress.travelMinutes + travel, waitingMinutes: progress.waitingMinutes,
            visitingMinutes: progress.visitingMinutes
        )
    }
}

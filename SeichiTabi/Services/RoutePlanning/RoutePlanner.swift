nonisolated enum RoutePlanner {
    enum Outcome: Equatable, Sendable {
        case found(RouteItinerary)
        case heuristicFoundNoItinerary
        case infeasible
        case exactLimitExceeded(maximum: Int)
    }

    static let exactStopLimit = 9

    private struct Candidate {
        let index: Int
        let visit: RouteItinerary.Visit
        let progress: RouteEvaluator.Progress
    }

    static func greedy(_ problem: RoutePlanningProblem) -> Outcome {
        let evaluator = RouteEvaluator(problem: problem)
        var progress = evaluator.start
        var visits: [RouteItinerary.Visit] = []
        var required = problem.stops.filter(\.isRequired)
        var optional = problem.stops.filter { !$0.isRequired }

        while !required.isEmpty {
            let next = required.enumerated().lazy.compactMap { index, stop in
                evaluator.advance(progress, to: stop).map {
                    Candidate(index: index, visit: $0.visit, progress: $0.progress)
                }
            }.min { first, second in
                let deadline = problem.window.closesAt
                let firstClose = min(required[first.index].window?.closesAt ?? deadline, deadline)
                let secondClose = min(required[second.index].window?.closesAt ?? deadline, deadline)
                return (firstClose, first.visit.departure, first.visit.stopID)
                    < (secondClose, second.visit.departure, second.visit.stopID)
            }
            guard let next else { return .heuristicFoundNoItinerary }
            progress = next.progress
            visits.append(next.visit)
            required.remove(at: next.index)
        }

        while !optional.isEmpty {
            let next = optional.enumerated().lazy.compactMap { index, stop -> Candidate? in
                guard let step = evaluator.advance(progress, to: stop),
                      evaluator.travelToEnd(from: step.progress) != nil else { return nil }
                return Candidate(index: index, visit: step.visit, progress: step.progress)
            }.min { first, second in
                // Compare reward per minute using integer arithmetic. Each visit takes at least one minute.
                let firstReward = optional[first.index].priority.rawValue
                let secondReward = optional[second.index].priority.rawValue
                let firstProduct = firstReward * (second.visit.departure - progress.time)
                let secondProduct = secondReward * (first.visit.departure - progress.time)
                if firstProduct != secondProduct { return firstProduct > secondProduct }
                return first.visit.stopID < second.visit.stopID
            }
            guard let next else { break }
            progress = next.progress
            visits.append(next.visit)
            optional.remove(at: next.index)
        }

        guard let itinerary = evaluator.finish(progress, visits: visits) else { return .heuristicFoundNoItinerary }
        return .found(itinerary)
    }

    static func exact(_ problem: RoutePlanningProblem) -> Outcome {
        guard problem.stops.count <= exactStopLimit else { return .exactLimitExceeded(maximum: exactStopLimit) }
        let evaluator = RouteEvaluator(problem: problem)
        var best: RouteItinerary?
        var used = Array(repeating: false, count: problem.stops.count)
        var visits: [RouteItinerary.Visit] = []

        func search(_ progress: RouteEvaluator.Progress, requiredRemaining: Int) {
            if requiredRemaining == 0, progress.score >= (best?.score ?? 0),
               let itinerary = evaluator.finish(progress, visits: visits) {
                if let bestSoFar = best {
                    if isBetter(itinerary, than: bestSoFar) { best = itinerary }
                } else {
                    best = itinerary
                }
            }

            // An indirect continuation can reach the end even when the direct leg cannot.
            for index in problem.stops.indices where !used[index] {
                let stop = problem.stops[index]
                guard let step = evaluator.advance(progress, to: stop) else { continue }
                used[index] = true
                visits.append(step.visit)
                search(step.progress, requiredRemaining: requiredRemaining - (stop.isRequired ? 1 : 0))
                visits.removeLast()
                used[index] = false
            }
        }

        search(evaluator.start, requiredRemaining: problem.stops.filter(\.isRequired).count)
        guard let best else { return .infeasible }
        return .found(best)
    }

    private static func isBetter(_ first: RouteItinerary, than second: RouteItinerary) -> Bool {
        if first.score != second.score { return first.score > second.score }
        if first.endArrival != second.endArrival { return first.endArrival < second.endArrival }
        return first.visits.lexicographicallyPrecedes(second.visits) { $0.stopID < $1.stopID }
    }
}

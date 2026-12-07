import Foundation

nonisolated enum GroupedRoutePreview {
    enum TimeError: Error {
        case unavailableLocalTime
        case unsupportedDayLength
        case invalidDuration
    }

    struct Input: Sendable {
        let snapshot: RoutePlanningSnapshot
        let referenceDate: Date
        let request: WalkingClusterPipeline.Request

        init(snapshot: RoutePlanningSnapshot) throws {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = snapshot.dateDisplayTimeZone
            let tripDay = calendar.dateComponents([.year, .month, .day], from: snapshot.tripDate)
            calendar.timeZone = snapshot.timeZone
            var noon = tripDay
            noon.hour = 12
            guard let dateOnDay = calendar.date(from: noon),
                  calendar.dateComponents([.year, .month, .day], from: dateOnDay) == tripDay,
                  let day = calendar.dateInterval(of: .day, for: dateOnDay) else {
                throw TimeError.unavailableLocalTime
            }

            func resolve(_ minute: Int) throws -> Date {
                var match = tripDay
                match.hour = minute / 60
                match.minute = minute % 60
                match.second = 0
                let searchStart = day.start.addingTimeInterval(-1)
                guard let first = calendar.nextDate(after: searchStart, matching: match,
                                                    matchingPolicy: .strict, repeatedTimePolicy: .first),
                      let last = calendar.nextDate(after: searchStart, matching: match,
                                                   matchingPolicy: .strict, repeatedTimePolicy: .last),
                      first == last, day.contains(first) else {
                    throw TimeError.unavailableLocalTime
                }
                return first
            }

            let departure = try resolve(snapshot.window.opensAt)
            let deadline = try resolve(snapshot.window.closesAt)
            let dates = try snapshot.stops.map { stop in
                guard let window = stop.window else { return (nil as Date?, nil as Date?) }
                return (try resolve(window.opensAt), try resolve(window.closesAt))
            }
            // Starting the elapsed axis at the earliest relevant time also supports
            // most schedules on a 25-hour day without shifting any displayed time.
            let reference = dates.compactMap { $0.0 }.reduce(departure) { min($0, $1) }
            func elapsed(_ date: Date) throws -> Int {
                let minutes = date.timeIntervalSince(reference) / 60
                guard let value = Int(exactly: minutes), (0...1440).contains(value) else {
                    throw TimeError.unsupportedDayLength
                }
                return value
            }
            let spots = try zip(snapshot.stops, dates).map { stop, dates -> WalkingRouting.Spot in
                guard (1...1440).contains(stop.duration) else { throw TimeError.invalidDuration }
                let window: RoutePlanningProblem.TimeWindow?
                if let open = dates.0, let close = dates.1 {
                    window = try .init(opensAt: elapsed(open), closesAt: elapsed(close))
                } else { window = nil }
                let adjusted = RoutePlanningProblem.Stop(id: stop.id, window: window, duration: stop.duration,
                                                         isRequired: stop.isRequired, priority: stop.priority)
                return .init(stop: adjusted, coordinate: snapshot.locationsByID[stop.id]!.coordinate)
            }
            self.snapshot = snapshot
            referenceDate = reference
            request = try .init(
                spots: spots,
                start: .init(id: snapshot.start.id, coordinate: snapshot.start.coordinate),
                end: .init(id: snapshot.finish.id, coordinate: snapshot.finish.coordinate),
                departure: elapsed(departure), deadline: elapsed(deadline),
                fetchGeometry: false
            ) { from, to, _ in
                let a = spots[from].coordinate
                let b = spots[to].coordinate
                guard a != b else { return (0, 0) }
                // Candidate ranking only: five minutes of buffer plus straight-line
                // travel at 20 km/h. The displayed schedule uses the transit broker.
                return (5 + Int(ceil(WalkingRouting.distance(a, b) / (20_000.0 / 60))), 0)
            }
        }
    }

    struct Connection {
        let origin: RoutePlanningSnapshot.Location
        let destination: RoutePlanningSnapshot.Location
        let walking: Bool
        let segment: GlobalScheduleEvaluator.Segment?

        var buffer: Int { segment?.buffer ?? 0 }

        func departure(in input: GlobalScheduleEvaluator.Input) -> Date? {
            guard let segment else { return nil }
            return segment.query?.timing.date ?? input.date(segment.from)
        }
    }

    struct Stage: Identifiable {
        let id: String
        let connection: Connection
        let stops: [RoutePlanningSnapshot.Location]
        let visits: [RouteItinerary.Visit]
    }

    struct Timeline {
        let stages: [Stage]
        let finish: Connection

        init(snapshot: RoutePlanningSnapshot, schedule: TransitSchedulePipeline.Output) {
            var previous = snapshot.start
            var segmentIndex = 0
            let segments = schedule.evaluation.segments
            let evaluated = schedule.evaluation.clusters
            stages = schedule.input.clusters.enumerated().map { index, cluster in
                let stops = cluster.spotIDs.map { snapshot.locationsByID[$0]! }
                let connection = Connection(origin: previous, destination: stops[0], walking: index == 0,
                                            segment: segments.indices.contains(segmentIndex) ? segments[segmentIndex] : nil)
                previous = stops[stops.count - 1]
                segmentIndex += stops.count
                return Stage(id: cluster.id, connection: connection, stops: stops,
                             visits: evaluated.indices.contains(index) ? evaluated[index].visits : [])
            }
            finish = Connection(origin: previous, destination: snapshot.finish, walking: true,
                                segment: segments.indices.contains(segmentIndex) ? segments[segmentIndex] : nil)
        }
    }

    typealias Map = RouteMapLink
}

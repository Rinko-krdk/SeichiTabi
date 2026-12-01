import Foundation

nonisolated struct RoutePlanningSnapshot: Sendable {
    struct Location: Sendable {
        let id: String
        let name: String
        let coordinate: SpotCoordinate
    }

    struct ValidationError: Error, Equatable, Sendable {
        enum Issue: Equatable, Sendable {
            case missingDeparture
            case missingLatestArrival
            case invalidTripWindow
            case invalidStart
            case invalidFinish
            case tooManyCandidates
            case invalidCoordinate(UUID)
            case invalidDuration(UUID)
            case incompleteVisitWindow(UUID)
            case invalidVisitWindow(UUID)
        }

        let issues: [Issue]
    }

    static let maxCandidates = 5

    let tripDate: Date
    let dateDisplayTimeZone: TimeZone
    let timeZone: TimeZone
    let start: Location
    let finish: Location
    let stops: [RoutePlanningProblem.Stop]
    let window: RoutePlanningProblem.TimeWindow
    let locationsByID: [String: Location]

    var legs: [RoutePlanningProblem.Leg] {
        RoutePlanningProblem.requiredLegs(startID: start.id, endID: finish.id, stopIDs: Set(stops.map(\.id)))
    }

    init(draft: RoutePlanningDraft) throws {
        var issues: [ValidationError.Issue] = []
        if draft.hours.opensAt == nil { issues.append(.missingDeparture) }
        if draft.hours.closesAt == nil { issues.append(.missingLatestArrival) }
        if draft.hours.hasInvalidOrder { issues.append(.invalidTripWindow) }

        let start = Self.location(for: draft.start, customID: "start", candidates: draft.candidates)
        if start == nil { issues.append(.invalidStart) }
        let finish = draft.finish.choice == .returnToStart
            ? start
            : Self.location(for: draft.finish, customID: "finish", candidates: draft.candidates)
        if finish == nil, draft.finish.choice != .returnToStart { issues.append(.invalidFinish) }

        let candidates = draft.candidates.filter(\.participates)
        if candidates.count > Self.maxCandidates { issues.append(.tooManyCandidates) }

        var locations: [String: Location] = [:]
        var stops: [RoutePlanningProblem.Stop] = []
        for candidate in candidates {
            let location = Self.location(for: candidate)
            if !location.coordinate.isValid { issues.append(.invalidCoordinate(candidate.id)) }

            let duration = candidate.duration
            if duration == nil { issues.append(.invalidDuration(candidate.id)) }

            var visitWindow: RoutePlanningProblem.TimeWindow?
            if candidate.hasVisitWindow {
                if let opensAt = candidate.visitHours.opensAt, let closesAt = candidate.visitHours.closesAt {
                    if candidate.visitHours.hasInvalidOrder {
                        issues.append(.invalidVisitWindow(candidate.id))
                    } else {
                        visitWindow = .init(opensAt: opensAt, closesAt: closesAt)
                    }
                } else {
                    issues.append(.incompleteVisitWindow(candidate.id))
                }
            }

            if let duration {
                locations[location.id] = location
                stops.append(.init(id: location.id, window: visitWindow, duration: duration,
                                   isRequired: candidate.isRequired, priority: candidate.priority))
            }
        }

        guard issues.isEmpty, let start, let finish, let departure = draft.hours.opensAt,
              let latestArrival = draft.hours.closesAt else {
            throw ValidationError(issues: issues)
        }

        locations[start.id] = start
        locations[finish.id] = finish
        tripDate = draft.tripDate
        dateDisplayTimeZone = draft.dateDisplayTimeZone
        timeZone = draft.timeZone
        self.start = start
        self.finish = finish
        self.stops = stops
        window = .init(opensAt: departure, closesAt: latestArrival)
        locationsByID = locations
    }

    func problem(travelTimes: [String: [String: RoutePlanningProblem.TravelTime]]) throws -> RoutePlanningProblem {
        try .init(startID: start.id, endID: finish.id, window: window, stops: stops, travelTimes: travelTimes)
    }

    private static func location(for candidate: RoutePlanningDraft.Candidate) -> Location {
        Location(id: candidate.id.uuidString, name: candidate.name, coordinate: candidate.coordinate)
    }

    private static func location(for endpoint: RoutePlanningDraft.Endpoint, customID: String,
                                 candidates: [RoutePlanningDraft.Candidate]) -> Location? {
        switch endpoint.choice {
        case .unselected, .returnToStart:
            return nil
        case .spot(let id):
            return candidates.first { $0.id == id && $0.coordinate.isValid }.map { location(for: $0) }
        case .custom:
            guard !endpoint.trimmedName.isEmpty, let coordinate = endpoint.customCoordinate else { return nil }
            return Location(id: customID, name: endpoint.trimmedName, coordinate: coordinate)
        }
    }
}

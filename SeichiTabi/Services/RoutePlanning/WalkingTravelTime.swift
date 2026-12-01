import Foundation

nonisolated enum WalkingTravelTime {
    struct Leg: Hashable, Sendable {
        let from: SpotCoordinate
        let to: SpotCoordinate
    }

    enum Failure: Error, Equatable {
        case configurationUnavailable
        case invalidCoordinates
        case invalidTravelTime
        case serviceUnavailable
    }

    static func rounded(seconds: TimeInterval) throws -> RoutePlanningProblem.TravelTime {
        guard seconds.isFinite, seconds >= 0,
              let minutes = Int(exactly: (seconds / 60).rounded(.up)) else {
            throw Failure.invalidTravelTime
        }
        return .minutes(seconds == 0 ? 0 : max(1, minutes))
    }
}

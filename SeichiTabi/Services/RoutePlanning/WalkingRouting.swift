import Foundation

/// Temporary, provider-independent walking data. Never written to SwiftData.
nonisolated enum WalkingRouting {
    typealias Leg = WalkingTravelTime.Leg

    struct Cost: Equatable, Sendable {
        let seconds: Double
        let metres: Double
        var minutes: Int { Int(ceil(seconds / 60)) }
        var isValid: Bool {
            seconds.isFinite && (0...6_000_000).contains(seconds)
                && metres.isFinite && (0...40_000_000).contains(metres)
        }
    }
    enum Failure: Error, Equatable, Sendable {
        case configuration, invalidInput, malformedResponse, timeout, network
        case rateLimited, http(Int)
    }
    enum State: Equatable, Sendable {
        case known(Cost), unknown, unreachable, temporaryFailure(Failure)
        var cost: Cost? { if case .known(let cost) = self { return cost }; return nil }
        var needsData: Bool {
            switch self { case .unknown, .temporaryFailure: return true; default: return false }
        }
    }
    struct Metrics: Sendable {
        var httpRequests = 0
        var matrixElements = 0 // Includes rectangular overhead and retried requests.
        var networkSeconds = 0.0
        mutating func add(_ other: Metrics) {
            httpRequests += other.httpRequests
            matrixElements += other.matrixElements
            networkSeconds += other.networkSeconds
        }
    }
    struct MatrixReply: Sendable {
        var states: [Leg: State]
        var metrics = Metrics()
    }
    struct Geometry: Equatable, Sendable {
        let leg: Leg
        let cost: Cost
        let coordinates: [SpotCoordinate]
    }
    struct GeometryReply: Sendable {
        let geometry: Geometry?
        let failure: Failure?
        var metrics = Metrics()
    }
    struct Location: Sendable {
        let id: String
        let coordinate: SpotCoordinate
    }
    struct Spot: Sendable {
        let stop: RoutePlanningProblem.Stop
        let coordinate: SpotCoordinate
    }
    static func distance(_ a: SpotCoordinate, _ b: SpotCoordinate) -> Double {
        let lat = (a.latitude + b.latitude) * .pi / 360
        return hypot((a.longitude-b.longitude) * cos(lat), a.latitude-b.latitude) * 111_195
    }
}

nonisolated protocol WalkingRoutingProvider: Sendable {
    func matrix(_ legs: [WalkingRouting.Leg]) async throws -> WalkingRouting.MatrixReply
    func geometry(_ leg: WalkingRouting.Leg) async throws -> WalkingRouting.GeometryReply
}

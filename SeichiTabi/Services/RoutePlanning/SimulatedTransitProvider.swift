import Foundation

/// Explicit synthetic timetable for deterministic experiments. Never a native fallback.
nonisolated struct SimulatedTransitProvider: TransitCostProvider {
    struct Service: Sendable {
        let departure: Date
        let rideSeconds: Double
    }
    let providerID = "simulation"
    let allowsDepartureSampling = true
    let services: [TransitRouting.Leg: [Service]]

    func estimate(_ query: TransitRouting.Query) async throws -> TransitRouting.Reply {
        try Task.checkCancellation()
        guard query.isValid, let schedule = services[query.leg] else { return .init(state:.unavailable(.noService)) }
        guard schedule.allSatisfy({ $0.departure.timeIntervalSince1970.isFinite
            && $0.rideSeconds.isFinite && (1...86_400).contains($0.rideSeconds) }) else {
            return .init(state:.temporaryFailure(.malformedResponse))
        }
        let chosen: Service?
        switch query.timing {
        case .depart(let date): chosen = schedule.filter { $0.departure >= date }.min { $0.departure < $1.departure }
        case .arrive(let date): chosen = schedule.filter { $0.departure.addingTimeInterval($0.rideSeconds) <= date }.max { $0.departure < $1.departure }
        }
        guard let chosen else { return .init(state:.unavailable(.noService)) }
        let arrival = chosen.departure.addingTimeInterval(chosen.rideSeconds)
        let departure: Date
        if case .depart(let date) = query.timing { departure = date } else { departure = chosen.departure }
        return .init(state:.known(.init(query:query,departure:departure,arrival:arrival,
            travelSeconds:arrival.timeIntervalSince(departure),providerID:providerID,source:.simulated,
            reliability:.simulated,observedAt:query.timing.date)))
    }
}

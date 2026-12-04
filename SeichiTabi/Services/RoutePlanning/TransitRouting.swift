import Foundation

/// Provider-independent, operation-scoped estimates. No timetable is inferred.
nonisolated enum TransitRouting {
    struct Leg: Hashable, Sendable {
        let origin: SpotCoordinate
        let destination: SpotCoordinate
        var isValid: Bool { origin.isValid && destination.isValid }
    }
    enum Timing: Hashable, Sendable {
        case depart(Date), arrive(Date)
        var date: Date { switch self { case .depart(let date), .arrive(let date): return date } }
    }
    struct Query: Hashable, Sendable {
        let leg: Leg
        let timing: Timing
        var isValid: Bool { leg.isValid && timing.date.timeIntervalSince1970.isFinite }
    }
    enum Source: String, Sendable { case provider, user, simulated, identity }
    enum Reliability: String, Sendable { case validated, unvalidated, needsConfirmation, simulated, unreliable }
    struct Estimate: Equatable, Sendable {
        let query: Query
        /// Door-to-door estimates, never interpreted as vehicle boarding times.
        let departure: Date
        let arrival: Date
        let travelSeconds: Double
        let providerID: String
        let source: Source
        let reliability: Reliability
        let observedAt: Date
        var isValid: Bool {
            query.isValid && !providerID.isEmpty && departure.timeIntervalSince1970.isFinite
                && arrival.timeIntervalSince1970.isFinite && observedAt.timeIntervalSince1970.isFinite
                && travelSeconds.isFinite && (0...604_800).contains(travelSeconds)
                && arrival >= departure && arrival.timeIntervalSince(departure) <= 604_800
                && (query.leg.origin == query.leg.destination || (travelSeconds > 0 && arrival > departure))
        }
        func applies(to query: Query) -> Bool {
            guard self.query == query, isValid else { return false }
            switch query.timing {
            case .depart(let time): return departure >= time && arrival >= time
            case .arrive(let time): return arrival <= time
            }
        }
    }
    enum Failure: String, Error, Sendable { case timeout, rateLimited, network, malformedResponse, service }
    enum Unavailable: String, Sendable { case noService, unsupported, coverageUnverified, unreliableResponse }
    enum Missing: String, Sendable { case notRequested, budgetExhausted }
    enum State: Equatable, Sendable {
        case known(Estimate), unavailable(Unavailable), temporaryFailure(Failure), missing(Missing)
        var estimate: Estimate? { if case .known(let value) = self { return value }; return nil }
    }
    struct Reply: Sendable {
        let state: State
        var attempts = 1 // Framework/provider invocations, not underlying HTTP counts.
    }
    struct ManualCost: Sendable {
        let seconds: Double
        let confirmedTiming: Timing
        let confirmedAt: Date
        func estimate(for query: Query) -> Estimate? {
            guard seconds.isFinite, (0...86_400).contains(seconds),
                  query.leg.origin == query.leg.destination || seconds > 0 else { return nil }
            let departure: Date
            let arrival: Date
            switch query.timing {
            case .depart(let date): departure = date; arrival = date.addingTimeInterval(seconds)
            case .arrive(let date): arrival = date; departure = date.addingTimeInterval(-seconds)
            }
            return .init(query: query, departure: departure, arrival: arrival, travelSeconds: seconds,
                         providerID: "manual", source: .user,
                         reliability: confirmedTiming == query.timing ? .validated : .needsConfirmation,
                         observedAt: confirmedAt)
        }
    }
}

nonisolated protocol TransitCostProvider: Sendable {
    var providerID: String { get }
    var allowsDepartureSampling: Bool { get }
    func estimate(_ query: TransitRouting.Query) async throws -> TransitRouting.Reply
}

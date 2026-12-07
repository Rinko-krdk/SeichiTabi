import Foundation
import Observation

@MainActor @Observable
final class GroupedRoutePreviewModel {
    enum Failure {
        case localTime, dayLength, duration, configuration, generation
    }

    let snapshot: RoutePlanningSnapshot
    private(set) var schedule: TransitSchedulePipeline.Output?
    private(set) var failure: Failure?
    private(set) var isWorking = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var operationID: UUID?
    @ObservationIgnored private var failedOperation: (@Sendable () async throws -> TransitSchedulePipeline.Output)?
    @ObservationIgnored private var broker: TransitCostBroker
    private let transitProvider: any TransitCostProvider
    private let walkingProvider: any WalkingRoutingProvider
    private let hasWalkingConfiguration: Bool

    init(snapshot: RoutePlanningSnapshot,
         matrixURL: String? = Bundle.main.object(forInfoDictionaryKey: "ValhallaMatrixURL") as? String) {
        let walking = ValhallaWalkingProvider(matrixURL: matrixURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                                              routeURL: nil)
        self.snapshot = snapshot
        self.walkingProvider = walking
        hasWalkingConfiguration = walking.matrixURL != nil
        let transit = MapKitTransitProvider()
        transitProvider = transit
        broker = TransitCostBroker(provider: transit)
    }

    func generate() {
        let broker = broker
        let walkingProvider = walkingProvider
        let snapshot = snapshot
        let hasWalkingConfiguration = hasWalkingConfiguration
        run {
            let input = try GroupedRoutePreview.Input(snapshot: snapshot)
            let coordinates = Set(input.request.spots.map(\.coordinate) +
                                  [input.request.start.coordinate, input.request.end.coordinate])
            guard hasWalkingConfiguration || coordinates.count == 1 else {
                throw WalkingRouting.Failure.configuration
            }
            return try await HierarchicalJourneyPlanner.generate(
                input.request, referenceDate: input.referenceDate, timeZoneIdentifier: snapshot.timeZone.identifier,
                walkingProvider: walkingProvider, broker: broker
            ).schedule
        }
    }

    func retryWalking() {
        guard let schedule else { return }
        let locations = snapshot.locationsByID
        let legs = schedule.evaluation.segments.compactMap { segment -> WalkingRouting.Leg? in
            guard segment.walking, segment.to == nil,
                  let from = locations[segment.originID], let to = locations[segment.destinationID] else { return nil }
            return .init(from: from.coordinate, to: to.coordinate)
        }
        guard !legs.isEmpty else { return }
        let walker = walkingProvider
        let broker = broker
        run {
            let reply = try await walker.matrix(legs)
            var input = schedule.input
            input.walking.merge(reply.states) { _, refreshed in refreshed }
            return try await TransitSchedulePipeline.evaluate(input, broker: broker, reusing: schedule)
        }
    }

    func retryTransit() {
        guard let schedule else { return }
        if schedule.estimates.values.contains(.temporaryFailure(.rateLimited)) {
            broker = TransitCostBroker(provider: transitProvider)
        }
        let broker = broker
        run { try await TransitSchedulePipeline.evaluate(schedule.input, broker: broker, reusing: schedule) }
    }

    func setDuration(_ minutes: Int, for query: TransitRouting.Query) {
        guard (1...1440).contains(minutes), let schedule,
              schedule.evaluation.segments.contains(where: { $0.query == query }) else { return }
        var input = schedule.input
        input.manualCosts[query.leg] = .init(seconds: Double(minutes) * 60, confirmedTiming: query.timing,
                                             confirmedAt: Date())
        let updated = input
        let broker = broker
        run { try await TransitSchedulePipeline.evaluate(updated, broker: broker, reusing: schedule) }
    }

    func retryFailedOperation() {
        if let failedOperation { run(failedOperation) }
    }

    func cancel() {
        operationID = nil
        task?.cancel()
        task = nil
        isWorking = false
    }

    private func run(_ work: @escaping @Sendable () async throws -> TransitSchedulePipeline.Output) {
        guard !isWorking else { return }
        let id = UUID()
        operationID = id
        failure = nil
        failedOperation = nil
        isWorking = true
        task = Task { [weak self] in
            let result: Result<TransitSchedulePipeline.Output, Error>
            do { result = .success(try await work()) }
            catch { result = .failure(error) }
            guard let self, operationID == id else { return }
            task = nil
            operationID = nil
            isWorking = false
            switch result {
            case .success(let output): schedule = output
            case .failure(is CancellationError): break
            case .failure(GroupedRoutePreview.TimeError.unavailableLocalTime): failure = .localTime
            case .failure(GroupedRoutePreview.TimeError.unsupportedDayLength): failure = .dayLength
            case .failure(GroupedRoutePreview.TimeError.invalidDuration): failure = .duration
            case .failure(WalkingRouting.Failure.configuration): failure = .configuration
            case .failure:
                failure = .generation
                failedOperation = work
            }
        }
    }
}

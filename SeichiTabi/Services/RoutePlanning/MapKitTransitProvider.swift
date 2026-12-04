import Foundation
import MapKit

nonisolated struct MapKitTransitProvider: TransitCostProvider {
    let providerID = "mapkit-transit"
    /// These flags require route-category/device evidence, not SDK compilation.
    var departureValidated = false
    var arrivalValidated = false
    var allowsDepartureSampling = false

    func estimate(_ query: TransitRouting.Query) async throws -> TransitRouting.Reply {
        guard query.isValid else { return .init(state:.temporaryFailure(.malformedResponse),attempts:0) }
        let job = await Job(query)
        let validated: Bool
        switch query.timing { case .depart: validated = departureValidated; case .arrive: validated = arrivalValidated }
        return try await withTaskCancellationHandler {
            try await job.run(validated:validated)
        } onCancel: { Task { @MainActor in job.cancel() } }
    }

    @MainActor
    private final class Job {
        let query: TransitRouting.Query
        let directions: MKDirections
        init(_ query: TransitRouting.Query) {
            self.query = query
            let request = MKDirections.Request()
            func item(_ point: SpotCoordinate) -> MKMapItem {
                #if os(macOS)
                if #available(macOS 26,*) {
                    return MKMapItem(location:CLLocation(latitude:point.latitude,longitude:point.longitude),address:nil)
                }
                return MKMapItem(placemark:MKPlacemark(coordinate:.init(latitude:point.latitude,longitude:point.longitude)))
                #else
                return MKMapItem(location:CLLocation(latitude:point.latitude,longitude:point.longitude),address:nil)
                #endif
            }
            request.source = item(query.leg.origin)
            request.destination = item(query.leg.destination)
            request.transportType = .transit
            switch query.timing {
            case .depart(let time): request.departureDate = time
            case .arrive(let time): request.arrivalDate = time
            }
            directions = MKDirections(request:request)
        }
        func cancel() { directions.cancel() }
        func run(validated: Bool) async throws -> TransitRouting.Reply {
            try Task.checkCancellation()
            do {
                let response = try await directions.calculateETA()
                try Task.checkCancellation()
                guard response.transportType == .transit else { return .init(state:.unavailable(.unreliableResponse)) }
                let estimate = TransitRouting.Estimate(query:query,departure:response.expectedDepartureDate,
                    arrival:response.expectedArrivalDate,travelSeconds:response.expectedTravelTime,
                    providerID:"mapkit-transit",source:.provider,reliability:validated ? .validated : .unvalidated,
                    observedAt:Date())
                guard estimate.applies(to:query) else { return .init(state:.unavailable(.unreliableResponse)) }
                return .init(state:.known(estimate))
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                let failure = error as NSError
                if failure.domain == MKErrorDomain {
                    switch UInt(exactly:failure.code).flatMap(MKError.Code.init(rawValue:)) {
                    case .loadingThrottled: return .init(state:.temporaryFailure(.rateLimited))
                    case .directionsNotFound: return .init(state:.unavailable(validated ? .noService : .coverageUnverified))
                    default: return .init(state:.temporaryFailure(.service))
                    }
                }
                if (error as? URLError)?.code == .timedOut { return .init(state:.temporaryFailure(.timeout)) }
                return .init(state:.temporaryFailure(.network))
            }
        }
    }
}

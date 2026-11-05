import Foundation
import MapKit
import OSLog

struct MapPlace: Identifiable {
    let id = UUID()
    let coordinate: SpotCoordinate
    let name: String?
    let address: String?
}

@MainActor
protocol MapLocationProviding {
    func search(_ query: String, region: MKCoordinateRegion?) async throws -> [MapPlace]
    func addresses(at coordinate: SpotCoordinate) async throws -> [String]
    func cancelSearch()
    func cancelAddresses()
}

@MainActor
final class MapLocationService: MapLocationProviding {
    private var searchRequest: MKLocalSearch?
    private var cancelReverse: (() -> Void)?
    private let logger = Logger(subsystem: "SeichiTabi", category: "MapLocation")

    func search(_ query: String, region: MKCoordinateRegion?) async throws -> [MapPlace] {
        cancelSearch()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region { request.region = region }
        let search = MKLocalSearch(request: request)
        searchRequest = search
        do {
            let response = try await search.start()
            return response.mapItems.compactMap { item in
                let location: CLLocationCoordinate2D
                let address: String?
                if #available(iOS 26, macOS 26, *) {
                    location = item.location.coordinate
                    address = item.address?.fullAddress
                } else {
                    location = item.placemark.coordinate
                    address = item.placemark.title
                }
                let coordinate = SpotCoordinate(latitude: location.latitude, longitude: location.longitude)
                guard coordinate.isValid else { return nil }
                return MapPlace(coordinate: coordinate, name: item.name, address: address)
            }
        } catch {
            if Self.isNoResult(error) { return [] }
            if !(error is CancellationError) { log(error, operation: "search") }
            throw error
        }
    }

    func addresses(at coordinate: SpotCoordinate) async throws -> [String] {
        guard coordinate.isValid else { return [] }
        cancelAddresses()
        if #available(iOS 26, macOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) else { return [] }
            cancelReverse = { request.cancel() }
            do {
                let items = try await request.mapItems
                return items.compactMap { $0.address?.fullAddress }
            } catch {
                if Self.isNoResult(error) { return [] }
                if !request.isCancelled { log(error, operation: "reverseGeocode") }
                throw error
            }
        } else {
            return []
        }
    }

    // MapKit reports no matching placemark as an error rather than an empty list.
    // Keep network, throttling and other domains on the failure path.
    static func isNoResult(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == MKErrorDomain && error.code == Int(MKError.Code.placemarkNotFound.rawValue)
    }

    func cancelSearch() { searchRequest?.cancel(); searchRequest = nil }
    func cancelAddresses() { cancelReverse?(); cancelReverse = nil }

    // Log only diagnostic identifiers, never localized descriptions or userInfo
    // (which may contain the search text or location).
    private func log(_ error: Error, operation: String) {
        var current: NSError? = error as NSError
        for depth in 0..<5 {
            guard let error = current else { break }
            logger.error("\(operation, privacy: .public) error depth=\(depth) domain=\(error.domain, privacy: .public) code=\(error.code)")
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
    }
}

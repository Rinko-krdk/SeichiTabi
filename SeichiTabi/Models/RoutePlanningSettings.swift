import Foundation

nonisolated struct RoutePlanningSettings: Codable, Equatable {
    enum Location: Codable, Equatable {
        case spot(UUID)
        case custom(name: String, latitude: Double, longitude: Double)
        case returnToStart

        var spotID: UUID? {
            if case .spot(let id) = self { return id }
            return nil
        }

        var isValid: Bool {
            if case .custom(let name, let latitude, let longitude) = self {
                return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && SpotCoordinate(latitude: latitude, longitude: longitude).isValid
            }
            return true
        }
    }

    var start: Location?
    var finish: Location?
    var departure: Int?
    var latestArrival: Int?
    var spatial: SpatialRouteArrangement?

    var isValid: Bool {
        guard spatial?.isValid != false, start != .returnToStart, start?.isValid != false, finish?.isValid != false,
              [departure, latestArrival].compactMap({ $0 }).allSatisfy({ (0..<1_440).contains($0) }) else {
            return false
        }
        if let departure, let latestArrival { return departure < latestArrival }
        return true
    }

    var isEmpty: Bool { self == Self() }
}

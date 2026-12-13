import Foundation
import Observation

@Observable
final class AtlasFavorites {
    nonisolated struct SavedLocation: Codable, Identifiable {
        let workID: Int
        let pointID: String
        let latitude: Double
        let longitude: Double
        let title: String
        let workTitle: String

        var id: AnitabiSourceKey { AnitabiSourceKey(bangumiID: workID, pointID: pointID)! }
        var point: AtlasPoint {
            AtlasPoint(id: id, coordinate: SpotCoordinate(latitude: latitude, longitude: longitude), priority: 0)
        }
    }

    private let defaults: UserDefaults
    private static let storageKey = "atlasFavoriteLocations.v1"
    private(set) var locations: [SavedLocation] = []
    private(set) var readError: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        do { locations = try read() }
        catch { readError = String(localized: "Your Atlas favorites could not be read.") }
    }

    func contains(_ id: AnitabiSourceKey) -> Bool { locations.contains { $0.id == id } }

    func toggle(_ point: AtlasPoint, title: String, workTitle: String) throws {
        var updated = try read()
        if let offset = updated.firstIndex(where: { $0.id == point.id }) {
            updated.remove(at: offset)
        } else {
            guard point.coordinate.isValid else { throw CocoaError(.coderInvalidValue) }
            updated.insert(SavedLocation(
                workID: point.id.bangumiID, pointID: point.id.pointID,
                latitude: point.coordinate.latitude, longitude: point.coordinate.longitude,
                title: title, workTitle: workTitle
            ), at: 0)
        }
        let data = try JSONEncoder().encode(updated)
        defaults.set(data, forKey: Self.storageKey)
        locations = updated
        readError = nil
    }

    private func read() throws -> [SavedLocation] {
        guard let data = defaults.data(forKey: Self.storageKey) else { return [] }
        let saved = try JSONDecoder().decode([SavedLocation].self, from: data)
        guard saved.allSatisfy({
            AnitabiSourceKey(bangumiID: $0.workID, pointID: $0.pointID) != nil
                && SpotCoordinate(latitude: $0.latitude, longitude: $0.longitude).isValid
        }) else { throw CocoaError(.coderReadCorrupt) }
        return saved
    }
}

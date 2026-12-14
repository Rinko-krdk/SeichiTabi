import Foundation
import OSLog
import SwiftData

/// One-time, idempotent import of the retired UserDefaults Atlas favorites into SavedPlace.
@MainActor
enum AtlasFavoritesImporter {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SeichiTabi",
                                       category: "AtlasFavoritesImport")
    static let favoritesKey = "atlasFavoriteLocations.v1"
    static let markerKey = "atlasFavoritesImported.v2"

    static func importIfNeeded(in container: ModelContainer, defaults: UserDefaults = .standard) throws {
        guard !defaults.bool(forKey: markerKey) else { return }

        guard let data = defaults.data(forKey: favoritesKey) else {
            defaults.set(true, forKey: markerKey)
            return
        }
        let favorites = try JSONDecoder().decode([LegacyFavorite].self, from: data)

        let context = ModelContext(container)
        context.autosaveEnabled = false
        let existing = try context.fetch(FetchDescriptor<SavedPlace>())
        var byKey: [AnitabiSourceKey: SavedPlace] = [:]
        for place in existing {
            if let key = place.atlasKey, byKey[key] == nil { byKey[key] = place }
        }

        var imported = 0
        var reused = 0
        var skipped = 0
        for favorite in favorites {
            guard let key = AnitabiSourceKey(bangumiID: favorite.workID, pointID: favorite.pointID),
                  SpotCoordinate(latitude: favorite.latitude, longitude: favorite.longitude).isValid else {
                skipped += 1
                continue
            }
            if let existing = byKey[key] {
                reused += 1
                existing.isFavorite = true
                if existing.sourceAnimeTitle == nil { existing.sourceAnimeTitle = favorite.workTitle }
                continue
            }
            let place = SavedPlace(
                name: favorite.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? String(localized: "Saved Place") : favorite.title,
                latitude: favorite.latitude,
                longitude: favorite.longitude,
                isFavorite: true,
                anitabiBangumiID: favorite.workID,
                anitabiPointID: favorite.pointID,
                sourceAnimeTitle: favorite.workTitle
            )
            context.insert(place)
            byKey[key] = place
            imported += 1
        }
        try context.save()
        defaults.set(true, forKey: markerKey)
        logger.debug("Atlas favorites import completed: \(imported) added, \(reused) reused, \(skipped) skipped")
    }

    private struct LegacyFavorite: Decodable {
        let workID: Int
        let pointID: String
        let latitude: Double
        let longitude: Double
        let title: String
        let workTitle: String
    }
}

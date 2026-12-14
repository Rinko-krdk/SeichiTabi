import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct AtlasFavoritesImportTests {
    private let schema = Schema([Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self])
    private let favoriteJSON = """
    [{"workID":22759,"pointID":"p1","latitude":35.7,"longitude":139.7,
      "title":"Station","workTitle":"Work"},
     {"workID":22759,"pointID":"p2","latitude":36.1,"longitude":137.1,
      "title":"School","workTitle":"Work"}]
    """

    private func container() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func importIsIdempotentAndKeepsExistingPlaceIdentity() throws {
        let suite = "AtlasFavoritesImportTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(favoriteJSON.utf8), forKey: AtlasFavoritesImporter.favoritesKey)

        let container = try container()
        let context = ModelContext(container)
        let existing = SavedPlace(name: "Existing", latitude: 35.7, longitude: 139.7,
                                  anitabiBangumiID: 22759, anitabiPointID: "p1")
        context.insert(existing)
        try context.save()

        try AtlasFavoritesImporter.importIfNeeded(in: container, defaults: defaults)
        #expect(try context.fetchCount(FetchDescriptor<SavedPlace>()) == 2)
        let places = try context.fetch(FetchDescriptor<SavedPlace>())
        #expect(places.first { $0.anitabiPointID == "p1" }?.id == existing.id)
        #expect(places.allSatisfy { $0.isFavorite })

        try AtlasFavoritesImporter.importIfNeeded(in: container, defaults: defaults)
        #expect(try context.fetchCount(FetchDescriptor<SavedPlace>()) == 2)

        let imported = try #require(places.first { $0.anitabiPointID == "p2" })
        imported.isFavorite = false
        try context.save()
        try AtlasFavoritesImporter.importIfNeeded(in: container, defaults: defaults)
        #expect(imported.isFavorite == false)
    }

    @Test func corruptFavoritesDoNotBlockOrMutateLibrary() throws {
        let suite = "AtlasFavoritesImportTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("broken".utf8), forKey: AtlasFavoritesImporter.favoritesKey)

        let container = try container()
        #expect(throws: (any Error).self) {
            try AtlasFavoritesImporter.importIfNeeded(in: container, defaults: defaults)
        }
        #expect(defaults.bool(forKey: AtlasFavoritesImporter.markerKey) == false)
        let context = ModelContext(container)
        #expect(try context.fetchCount(FetchDescriptor<SavedPlace>()) == 0)
    }

    @Test func invalidRowsAreSkippedWithoutBlockingValidFavorites() throws {
        let suite = "AtlasFavoritesImportTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let rows = """
        [{"workID":22759,"pointID":"p1","latitude":35.7,"longitude":139.7,"title":"Station","workTitle":"Work"},
         {"workID":22759,"pointID":"bad","latitude":91,"longitude":139.7,"title":"Bad","workTitle":"Work"}]
        """
        defaults.set(Data(rows.utf8), forKey: AtlasFavoritesImporter.favoritesKey)
        let container = try container()
        try AtlasFavoritesImporter.importIfNeeded(in: container, defaults: defaults)
        #expect(defaults.bool(forKey: AtlasFavoritesImporter.markerKey))
        let context = ModelContext(container)
        #expect(try context.fetchCount(FetchDescriptor<SavedPlace>()) == 1)
    }
}

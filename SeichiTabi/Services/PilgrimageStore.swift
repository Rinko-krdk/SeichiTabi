import Foundation
import SwiftData

// A store-local marker keeps cleanup atomic with the deletions and survives reinstall/restore
// of the store independently of app preferences and exported plan backups.
@Model
final class VisitDataCleanupMarker {
    var completedAt: Date

    init() {
        completedAt = .now
    }
}

@MainActor
enum PilgrimageStore {
    static var schema: Schema {
        Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self, VisitDataCleanupMarker.self])
    }

    static func open(at url: URL? = nil) throws -> ModelContainer {
        let schema = Self.schema
        let configuration = if let url {
            ModelConfiguration(schema: schema, url: url)
        } else {
            ModelConfiguration(schema: schema)
        }
        let container = try ModelContainer(for: schema, configurations: configuration)
        try removeLegacyVisitData(in: container)
        return container
    }

    static func removeLegacyVisitData(
        in container: ModelContainer, persist: (ModelContext) throws -> Void = { try $0.save() }
    ) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        guard try context.fetchCount(FetchDescriptor<VisitDataCleanupMarker>()) == 0 else { return }

        for spot in try context.fetch(FetchDescriptor<PilgrimageSpot>()) {
            spot.note = nil
            spot.referencePhotoData = nil
        }
        for visit in try context.fetch(FetchDescriptor<VisitLog>()) {
            context.delete(visit)
        }
        context.insert(VisitDataCleanupMarker())
        try persist(context)
    }
}

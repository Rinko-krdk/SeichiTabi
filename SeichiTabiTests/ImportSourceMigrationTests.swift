import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

// Snapshot of the committed schema before optional Anitabi source fields were added.
enum BeforeImportSourceSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 3, 0) }
    static var models: [any PersistentModel.Type] { [PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self] }

    @Model
    class PilgrimagePlan {
        // SwiftData will automatically handle UUID generation if we don't specify,
        // but explicitly declaring it is a great practice.
        @Relationship(deleteRule: .cascade) // If a plan is deleted, its spots should be deleted too
        var spots: [PilgrimageSpot]
        var id: UUID
        var animeTitle: String
        var destination: String
        var date: Date // Using real Date object instead of String for powerful scheduling
        var note: String?
        var isCompleted: Bool // The powerhouse for SwiftData queries
        var hasStarted: Bool = false
        var coverImageURL: String?

        // 3. Elegant Mapping: Convert the backend Bool to your frontend PlanStatus tag
        var status: PlanStatus {
            get { isCompleted ? .completed : (hasStarted ? .ongoing : .pending) }
            set {
                isCompleted = newValue == .completed
                hasStarted = newValue != .pending
            }
        }

        // Designated initializer for SwiftData
        init(animeTitle: String, destination: String, date: Date, note: String? = nil, isCompleted: Bool = false, coverImageURL: String? = nil) {
            self.id = UUID()
            self.animeTitle = animeTitle
            self.destination = destination
            self.date = date
            self.isCompleted = isCompleted
            self.note = note
            self.spots = [] // Initialize an empty array for spots
            self.coverImageURL = coverImageURL
        }
    }

    @Model
    final class PilgrimageSpot {
        var name: String
        var address: String
        var latitude: Double
        var longitude: Double
        var isFavorite: Bool
        var isVisited: Bool
        var imageURL: String?
        @Relationship(deleteRule: .cascade, inverse: \VisitLog.spot)
        var visitLogs: [VisitLog]

        init(name: String, address: String, latitude: Double, longitude: Double, isFavorite: Bool = false, isVisited: Bool = false, imageURL: String? = nil) {
            self.name = name
            self.address = address
            self.latitude = latitude
            self.longitude = longitude
            self.isFavorite = isFavorite
            self.isVisited = isVisited
            self.imageURL = imageURL
            self.visitLogs = []
        }
    }

    @Model
    final class VisitLog {
        var id: UUID
        var date: Date
        var notes: String?
        var spot: PilgrimageSpot

        init(date: Date, notes: String? = nil, spot: PilgrimageSpot) {
            self.id = UUID()
            self.date = date
            self.notes = notes
            self.spot = spot
        }
    }

}

@MainActor
struct ImportSourceMigrationTests {
    @Test func addingSourceFieldsPreservesLegacyRecordsAndSupportsImportAndDeletion() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "BeforeSources.store")
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        func writeLegacy() throws -> (UUID, UUID) {
            let schema = Schema(versionedSchema: BeforeImportSourceSchema.self)
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(store)
            let plan = BeforeImportSourceSchema.PilgrimagePlan(animeTitle: "Original work title", destination: "Tokyo", date: date, note: "Preserve note", coverImageURL: "Original cover")
            plan.hasStarted = true
            let spot = BeforeImportSourceSchema.PilgrimageSpot(name: "Station", address: "Tokyo", latitude: 100, longitude: 139, isFavorite: true, isVisited: true)
            plan.spots = [spot]
            context.insert(plan)
            let log = BeforeImportSourceSchema.VisitLog(date: date, notes: "Legacy memory", spot: spot)
            context.insert(log)
            if !spot.visitLogs.contains(where: { $0 === log }) { spot.visitLogs.append(log) }
            try context.save()
            return (plan.id, log.id)
        }
        let (planID, logID) = try writeLegacy()
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let migrated = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(migrated)
        let plan = try #require(context.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        let legacy = try #require(plan.spots.first)
        #expect(plan.id == planID && plan.animeTitle == "Original work title" && plan.status == .ongoing)
        #expect(plan.date == date && plan.note == "Preserve note" && plan.coverImageURL == "Original cover")
        #expect(legacy.latitude == 100 && legacy.isVisited && legacy.isFavorite)
        #expect(legacy.anitabiBangumiID == nil && legacy.anitabiPointID == nil && legacy.sourceAnimeTitle == nil)
        #expect(legacy.visitLogs.first?.id == logID && legacy.visitLogs.first?.notes == "Legacy memory")
        let source = AnitabiSpotSource(key: try #require(AnitabiSourceKey(bangumiID: 2, pointID: "station")),
            workTitle: "Another work", imageURL: nil, origin: nil, originURL: nil)
        let draft = SpotDraft(name: "Station", address: "Tokyo",
            coordinate: SpotCoordinate(latitude: 35, longitude: 139), isFavorite: false, isVisited: false,
            anitabiSource: source)
        try SpotSaveService().add(draft, to: plan, in: context)
        #expect(plan.spots.count == 2)
        let newSpot = try #require(plan.spots.first { $0.anitabiSourceKey != nil })
        try VisitLogSaveService().save(for: newSpot, date: date, in: context)
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let reader = ModelContext(reopened)
        let reloaded = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(reloaded.id == planID && reloaded.status == .ongoing && reloaded.spots.count == 2)
        let sourced = try #require(reloaded.spots.first { $0.anitabiSourceKey != nil })
        #expect(sourced.anitabiBangumiID == 2 && sourced.anitabiPointID == "station" && sourced.sourceAnimeTitle == "Another work")
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 2)
        try PilgrimageDeleteService().delete(sourced, from: reloaded, in: reader)
        #expect(reloaded.spots.count == 1)
        try PilgrimageDeleteService().delete(reloaded, in: reader)
        let afterDeletion = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let finalReader = ModelContext(afterDeletion)
        #expect(try finalReader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 0)
        #expect(try finalReader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
        #expect(try finalReader.fetchCount(FetchDescriptor<VisitLog>()) == 0)
    }
}

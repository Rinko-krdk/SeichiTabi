import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

// Historical snapshot: rating must remain here to verify removal from existing stores.
enum BeforeRatingRemovalSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 1, 0) }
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
        var hasStarted: Bool = false
        var isCompleted: Bool // The powerhouse for SwiftData queries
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
        var rating: Int?
        var spot: PilgrimageSpot


        init(date: Date, notes: String? = nil, rating: Int? = nil, spot: PilgrimageSpot) {
            self.id = UUID()
            self.date = date
            self.notes = notes
            self.rating = rating
            self.spot = spot
        }
    }
}

@MainActor
struct VisitLogMigrationTests {
    @Test(arguments: [5, nil] as [Int?])
    func removingRatingPreservesDataAndSupportsFurtherVisits(rating: Int?) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "BeforeRatingRemoval.store")
        let visitDate = Date(timeIntervalSince1970: 1_780_000_000)
        func writeLegacyStore() throws -> [UUID] {
            let schema = Schema(versionedSchema: BeforeRatingRemovalSchema.self)
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(store)
            let pending = BeforeRatingRemovalSchema.PilgrimagePlan(
                animeTitle: "Pending", destination: "Tokyo", date: visitDate, note: "Original note"
            )
            let completed = BeforeRatingRemovalSchema.PilgrimagePlan(
                animeTitle: "Completed", destination: "Kyoto", date: visitDate, isCompleted: true
            )
            let spot = BeforeRatingRemovalSchema.PilgrimageSpot(
                name: "Station", address: "Tokyo", latitude: 35.7, longitude: 139.7,
                isFavorite: true, isVisited: true, imageURL: "https://example.com/spot.jpg"
            )
            pending.spots = [spot]
            context.insert(pending)
            context.insert(completed)
            let log = BeforeRatingRemovalSchema.VisitLog(date: visitDate, notes: "A memory", rating: rating, spot: spot)
            context.insert(log)
            if !spot.visitLogs.contains(where: { $0 === log }) { spot.visitLogs.append(log) }
            try context.save()
            return [pending.id, completed.id, log.id]
        }
        let ids = try writeLegacyStore()
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let migrated = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(migrated)
        let plans = try context.fetch(FetchDescriptor<PilgrimagePlan>())
        #expect(plans.count == 2)
        let pending = try #require(plans.first { $0.id == ids[0] })
        let completed = try #require(plans.first { $0.id == ids[1] })
        #expect(!pending.hasStarted && pending.status == .pending && pending.note == "Original note")
        #expect(!completed.hasStarted && completed.status == .completed)
        #expect(pending.date == visitDate && pending.destination == "Tokyo")
        let spot = try #require(pending.spots.first)
        #expect(pending.spots.count == 1 && spot.name == "Station" && spot.isVisited && spot.isFavorite)
        #expect(spot.latitude == 35.7 && spot.longitude == 139.7)
        #expect(spot.imageURL == "https://example.com/spot.jpg")
        let log = try #require(context.fetch(FetchDescriptor<VisitLog>()).first)
        #expect(log.id == ids[2] && log.date == visitDate && log.notes == "A memory")
        #expect(log.spot === spot && spot.visitLogs.count == 1)
        #expect(spot.visitLogs.first?.id == log.id)
        try PlanStatusSaveService().save(.ongoing, for: pending, in: context)
        #expect(pending.status == .ongoing)
        // Save another visit using the new API, then reopen the migrated store.
        try VisitLogSaveService().save(for: spot, date: visitDate, notes: "After migration", in: context)
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let reader = ModelContext(reopened)
        let reloadedLogs = try reader.fetch(FetchDescriptor<VisitLog>())
        #expect(reloadedLogs.count == 2)
        let original = try #require(reloadedLogs.first { $0.id == ids[2] })
        #expect(original.date == visitDate && original.notes == "A memory")
        #expect(original.spot.visitLogs.count == 2 && original.spot.isVisited)
        #expect(reloadedLogs.contains { $0.notes == "After migration" })
        let reloadedPlan = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.id == ids[0] })
        #expect(reloadedPlan.status == .ongoing && reloadedPlan.spots.count == 1)
        #expect(reloadedPlan.spots.first === original.spot)
        try PilgrimageDeleteService().delete(reloadedPlan, in: reader)
        let afterDeletion = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let finalReader = ModelContext(afterDeletion)
        #expect(try finalReader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 1)
        #expect(try finalReader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
        #expect(try finalReader.fetchCount(FetchDescriptor<VisitLog>()) == 0)
    }
}

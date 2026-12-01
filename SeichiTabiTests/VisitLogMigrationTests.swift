import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

// Exact model declarations from e6ed564, before VisitLog and spot.visitLogs existed.
// Keep this historical schema unchanged when evolving the production models.
enum BeforeVisitLogSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(0, 9, 0) }
    static var models: [any PersistentModel.Type] { [PilgrimagePlan.self, PilgrimageSpot.self] }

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
        var coverImageURL: String?

        // 3. Elegant Mapping: Convert the backend Bool to your frontend PlanStatus tag
        var status: PlanStatus {
            get { isCompleted ? .completed : .pending }
            set { isCompleted = (newValue == .completed) }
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

        init(name: String, address: String, latitude: Double, longitude: Double, isFavorite: Bool = false, isVisited: Bool = false, imageURL: String? = nil) {
            self.name = name
            self.address = address
            self.latitude = latitude
            self.longitude = longitude
            self.isFavorite = isFavorite
            self.isVisited = isVisited
            self.imageURL = imageURL
        }
    }
}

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
    @Test(arguments: [false, true])
    func preVisitLogStoreUpgradesAndSupportsNewWritesAndDeletion(deletePlan: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "PreVisitLog.store")
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        func writeLegacyStore() throws -> [UUID] {
            let schema = Schema(versionedSchema: BeforeVisitLogSchema.self)
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(store)
            let pending = BeforeVisitLogSchema.PilgrimagePlan(animeTitle: "Old trip", destination: "Tokyo", date: date,
                note: "Original note", coverImageURL: "https://example.com/cover.jpg")
            let visited = BeforeVisitLogSchema.PilgrimageSpot(name: "Visited", address: "Old address", latitude: 35.7,
                longitude: 139.7, isFavorite: true, isVisited: true, imageURL: "https://example.com/spot.jpg")
            let invalid = BeforeVisitLogSchema.PilgrimageSpot(name: "Needs correction", address: "", latitude: 91, longitude: 0)
            pending.spots = [visited, invalid]
            let completed = BeforeVisitLogSchema.PilgrimagePlan(animeTitle: "Completed", destination: "Kyoto", date: date, isCompleted: true)
            completed.spots = [BeforeVisitLogSchema.PilgrimageSpot(name: "Survivor", address: "Kyoto", latitude: 35, longitude: 135)]
            let empty = BeforeVisitLogSchema.PilgrimagePlan(animeTitle: "Empty", destination: "Osaka", date: date)
            context.insert(pending); context.insert(completed); context.insert(empty)
            try context.save()
            return [pending.id, completed.id, empty.id]
        }
        let ids = try writeLegacyStore()
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        func openStore() throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        }
        func upgradeAndWrite() throws -> UUID {
            let context = ModelContext(try openStore())
            let plans = try context.fetch(FetchDescriptor<PilgrimagePlan>())
            #expect(plans.count == 3)
            let pending = try #require(plans.first { $0.id == ids[0] })
            let completed = try #require(plans.first { $0.id == ids[1] })
            let empty = try #require(plans.first { $0.id == ids[2] })
            #expect(pending.status == .pending && !pending.hasStarted && pending.date == date)
            #expect(pending.animeTitle == "Old trip" && pending.destination == "Tokyo" && pending.note == "Original note")
            #expect(pending.coverImageURL == "https://example.com/cover.jpg" && pending.spots.count == 2)
            #expect(completed.status == .completed && !completed.hasStarted && completed.spots.count == 1)
            #expect(empty.status == .pending && empty.spots.isEmpty)
            #expect(try context.fetchCount(FetchDescriptor<VisitLog>()) == 0)
            let visited = try #require(pending.spots.first { $0.name == "Visited" })
            #expect(visited.address == "Old address" && visited.latitude == 35.7 && visited.longitude == 139.7)
            #expect(visited.isVisited && visited.isFavorite && visited.imageURL == "https://example.com/spot.jpg")
            #expect(visited.visitLogs.isEmpty && visited.note == nil && visited.photoData == nil)
            #expect(visited.anitabiBangumiID == nil && visited.anitabiPointID == nil && visited.sourceAnimeTitle == nil)
            #expect(visited.anitabiOrigin == nil && visited.anitabiOriginURL == nil)
            let corrected = try #require(pending.spots.first { $0.name == "Needs correction" })
            #expect(corrected.latitude == 91 && corrected.longitude == 0 && !corrected.isVisited && corrected.visitLogs.isEmpty)
            try SpotSaveService().update(corrected, with: SpotDraft(name: "Corrected", address: "Tokyo",
                coordinate: SpotCoordinate(latitude: 0, longitude: 0), isFavorite: false, isVisited: false,
                photoData: Data([1, 2, 3])), in: context)
            try VisitLogSaveService().save(for: corrected, date: date, in: context)
            let log = try #require(corrected.visitLogs.first)
            try PlanSaveService().update(pending, with: PlanDraft(name: "Renamed", destination: "Tokyo", date: date, note: "Updated"), in: context)
            return log.id
        }
        let logID = try upgradeAndWrite()
        func reopenAndDelete() throws {
            let context = ModelContext(try openStore())
            let plans = try context.fetch(FetchDescriptor<PilgrimagePlan>())
            let target = try #require(plans.first { $0.id == ids[0] })
            #expect(target.animeTitle == "Renamed" && target.note == "Updated" && target.status == .pending)
            let corrected = try #require(target.spots.first { $0.name == "Corrected" })
            #expect(corrected.latitude == 0 && corrected.longitude == 0 && corrected.isVisited)
            #expect(corrected.note == nil && corrected.photoData == Data([1, 2, 3]))
            let log = try #require(corrected.visitLogs.first)
            #expect(corrected.visitLogs.count == 1 && log.id == logID && log.spot === corrected)
            #expect(log.date == date && log.notes == nil)
            if deletePlan { try PilgrimageDeleteService().delete(target, in: context) }
            else { try PilgrimageDeleteService().delete(corrected, from: target, in: context) }
        }
        try reopenAndDelete()
        let reader = ModelContext(try openStore())
        let remaining = try reader.fetch(FetchDescriptor<PilgrimagePlan>())
        #expect(remaining.count == (deletePlan ? 2 : 3))
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == (deletePlan ? 1 : 2))
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 0)
        #expect(remaining.first { $0.id == ids[1] }?.spots.first?.name == "Survivor")
        #expect(remaining.first { $0.id == ids[2] }?.spots.isEmpty == true)
        if !deletePlan {
            let retained = try #require(remaining.first { $0.id == ids[0] }?.spots.first)
            #expect(retained.name == "Visited" && retained.isVisited && retained.visitLogs.isEmpty)
        }
    }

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
        spot.isVisited = false
        let newVisitDate = visitDate.addingTimeInterval(60)
        try VisitLogSaveService().save(for: spot, date: newVisitDate, in: context)
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let reader = ModelContext(reopened)
        let reloadedLogs = try reader.fetch(FetchDescriptor<VisitLog>())
        #expect(reloadedLogs.count == 2)
        let original = try #require(reloadedLogs.first { $0.id == ids[2] })
        #expect(original.date == visitDate && original.notes == "A memory")
        #expect(original.spot.visitLogs.count == 2 && original.spot.isVisited)
        #expect(reloadedLogs.contains { $0.date == newVisitDate && $0.notes == nil })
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

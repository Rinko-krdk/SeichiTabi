import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

// Snapshot of the committed schema before optional Anitabi source fields were added.
enum BeforeSpotNoteSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 5, 0) }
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
        var anitabiBangumiID: Int?
        var anitabiPointID: String?
        var sourceAnimeTitle: String?
        var anitabiOrigin: String?
        var anitabiOriginURL: String?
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
struct SpotNoteMigrationTests {
    @Test func priorSpotsAndVisitLogsSurviveAddingNoteAndDeletion() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "store")
        do {
            let schema = Schema(versionedSchema: BeforeSpotNoteSchema.self)
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(store)
            let plan = BeforeSpotNoteSchema.PilgrimagePlan(animeTitle: "Work", destination: "Tokyo", date: Date())
            let spot = BeforeSpotNoteSchema.PilgrimageSpot(name: "Station", address: "Tokyo", latitude: 35, longitude: 139)
            spot.anitabiBangumiID = 7; spot.anitabiPointID = "a"; spot.anitabiOrigin = "Source"
            let log = BeforeSpotNoteSchema.VisitLog(date: Date(), notes: "Visit", spot: spot)
            spot.visitLogs = [log]; plan.spots = [spot]; context.insert(plan); try context.save()
        }
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(store)
        let plan = try #require(context.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        let spot = try #require(plan.spots.first)
        #expect(spot.note == nil && spot.anitabiOrigin == "Source" && spot.visitLogs.count == 1)
        spot.note = "Meet at the entrance"
        try context.save()
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reader = ModelContext(reopened)
        let loaded = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(loaded.spots.first?.note == "Meet at the entrance")
        try PilgrimageDeleteService().delete(loaded, in: reader)
        #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<VisitLog>()) == 0)
    }
}

@MainActor
struct SpotNoteSaveTests {
    private enum Failure: Error { case simulated }
    @Test func noteSaveFailureRestoresExistingValueAndRetryPersists() throws {
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        let plan = PilgrimagePlan(animeTitle: "Trip", destination: "Tokyo", date: Date())
        context.insert(plan)
        try context.save()
        let draft = SpotDraft(name: "Place", address: "Tokyo", coordinate: SpotCoordinate(latitude: 35, longitude: 139), isFavorite: false, isVisited: false, note: "First note")
        try SpotSaveService().add(draft, to: plan, in: context)
        let spot = try #require(plan.spots.first)
        var revised = draft
        revised.note = "New note"
        #expect(throws: Failure.self) { try SpotSaveService(persist: { _ in throw Failure.simulated }).update(spot, with: revised, in: context) }
        #expect(spot.note == "First note")
        try SpotSaveService().update(spot, with: revised, in: context)
        #expect(try ModelContext(store).fetch(FetchDescriptor<PilgrimageSpot>()).first?.note == "New note")
    }
}

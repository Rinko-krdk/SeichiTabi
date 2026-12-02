import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct VisitDataCleanupTests {
    private let ordinaryPhoto = Data(repeating: 1, count: 300_000)
    private let referencePhoto = Data(repeating: 2, count: 300_000)
    private let visitPhoto = Data(repeating: 3, count: 300_000)

    @Test func existingStoreCleansOnceAndPreservesPlansAndNewCheckIns() throws {
        enum Failure: Error { case simulated }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Visits.store")
        let ids = try writeLegacyStore(at: url)

        // Simulate failure after staging all the changes but before the cleanup commits.
        do {
            let schema = PilgrimageStore.schema
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            #expect(throws: Failure.self) {
                try PilgrimageStore.removeLegacyVisitData(in: container) { context in
                    context.processPendingChanges()
                    throw Failure.simulated
                }
            }
            let reader = ModelContext(container)
            #expect(try reader.fetchCount(FetchDescriptor<VisitDataCleanupMarker>()) == 0)
            #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 4)
            let spots = try reader.fetch(FetchDescriptor<PilgrimageSpot>())
            #expect(spots.count == 3 && spots.allSatisfy { $0.note == "Legacy spot" && $0.referencePhotoData == referencePhoto })
        }

        let savedDate = Date(timeIntervalSince1970: 1_800_000_000)
        do {
            let container = try PilgrimageStore.open(at: url)
            let context = ModelContext(container)
            #expect(try context.fetchCount(FetchDescriptor<VisitDataCleanupMarker>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<VisitLog>()) == 0)
            let plans = try context.fetch(FetchDescriptor<PilgrimagePlan>())
            #expect(Set(plans.map(\.id)) == Set(ids))
            for (index, status) in [PlanStatus.pending, .ongoing, .completed].enumerated() {
                let plan = try #require(plans.first { $0.id == ids[index] })
                #expect(plan.status == status && plan.note == "Plan note")
                let spot = try #require(plan.spots.first)
                #expect(spot.isVisited == (status != .ongoing) && spot.isFavorite)
                #expect(spot.note == nil && spot.referencePhotoData == nil && spot.visitLogs.isEmpty)
                #expect(spot.photoData == ordinaryPhoto && spot.anitabiPointID == "spot")
                if status == .ongoing {
                    try VisitLogSaveService().save(for: spot, date: savedDate, in: context)
                }
            }
        }

        let reopened = try PilgrimageStore.open(at: url)
        let reader = ModelContext(reopened)
        let logs = try reader.fetch(FetchDescriptor<VisitLog>())
        let log = try #require(logs.first)
        #expect(logs.count == 1 && log.date == savedDate && log.spot.isVisited)
        #expect(try reader.fetchCount(FetchDescriptor<VisitDataCleanupMarker>()) == 1)
        let ongoing = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.status == .ongoing })
        try PilgrimageDeleteService().delete(ongoing, in: reader)
        #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<VisitLog>()) == 0)
    }

    @Test func storeFromBeforeVisitLogsOpensThroughProductionPath() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "PreVisitLogs.store")
        let planID: UUID
        do {
            let schema = Schema(versionedSchema: BeforeVisitLogSchema.self)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            let plan = BeforeVisitLogSchema.PilgrimagePlan(animeTitle: "Earlier plan", destination: "Tokyo",
                                                          date: .now, note: "Keep", isCompleted: true)
            plan.spots = [.init(name: "First", address: "", latitude: 35, longitude: 139, isVisited: true)]
            context.insert(plan)
            try context.save()
            planID = plan.id
        }

        let opened = try PilgrimageStore.open(at: url)
        let reader = ModelContext(opened)
        let plan = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(plan.id == planID && plan.status == .completed && plan.note == "Keep")
        let spot = try #require(plan.spots.first)
        #expect(spot.isVisited && spot.visitLogs.isEmpty)
        #expect(try reader.fetchCount(FetchDescriptor<VisitDataCleanupMarker>()) == 1)
    }

    @Test func priorStoreAddsEmptyRouteSettingsAndPreservesCheckIn() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "BeforeRouteSettings.store")
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let planID: UUID
        do {
            let schema = Schema(BeforeRouteSettingsSchema.models + [VisitDataCleanupMarker.self])
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            let plan = BeforeRouteSettingsSchema.PilgrimagePlan(animeTitle: "Trip", destination: "Tokyo", date: date)
            plan.status = .ongoing
            let spot = BeforeRouteSettingsSchema.PilgrimageSpot(
                name: "Station", address: "Tokyo", latitude: 35, longitude: 139, isVisited: true)
            spot.photoData = ordinaryPhoto
            spot.visitLogs = [.init(date: date, spot: spot)]
            plan.spots = [spot]
            planID = plan.id
            context.insert(plan)
            context.insert(VisitDataCleanupMarker())
            try context.save()
        }
        let container = try PilgrimageStore.open(at: url)
        let context = ModelContext(container)
        let plan = try #require(context.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        let spot = try #require(plan.spots.first)
        #expect(plan.id == planID && plan.status == .ongoing)
        #expect(plan.routePlanningData == nil && spot.routePlanningID == nil)
        #expect(spot.isVisited && spot.photoData == ordinaryPhoto)
        #expect(spot.visitLogs.map(\.date) == [date])
        #expect(try context.fetchCount(FetchDescriptor<VisitDataCleanupMarker>()) == 1)
    }

    private func writeLegacyStore(at url: URL) throws -> [UUID] {
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        var ids: [UUID] = []
        for status in [PlanStatus.pending, .ongoing, .completed] {
            let plan = PilgrimagePlan(animeTitle: "Trip", destination: "Tokyo", date: .now, note: "Plan note")
            plan.status = status
            let spot = PilgrimageSpot(name: "Station", address: "Tokyo", latitude: 35, longitude: 139,
                                      isFavorite: true, isVisited: status != .ongoing,
                                      anitabiBangumiID: 42, anitabiPointID: "spot")
            spot.note = "Legacy spot"
            spot.photoData = ordinaryPhoto
            spot.referencePhotoData = referencePhoto
            let visit = VisitLog(date: .now, notes: "Legacy visit", spot: spot)
            visit.photoData = visitPhoto
            visit.referencePhotoData = referencePhoto
            visit.sourceAnimeTitleSnapshot = "Legacy title"
            spot.visitLogs = [visit]
            if status == .ongoing {
                spot.visitLogs.append(VisitLog(date: .now, spot: spot))
            }
            plan.spots = [spot]
            ids.append(plan.id)
            context.insert(plan)
        }
        try context.save()
        return ids
    }
}

// Store schema at bad5701, before the optional route fields were introduced.
private enum BeforeRouteSettingsSchema {
    static var models: [any PersistentModel.Type] { [PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self] }

    @Model
    class PilgrimagePlan {
        @Relationship(deleteRule: .cascade)
        var spots: [PilgrimageSpot]
        var id: UUID
        var animeTitle: String
        var destination: String
        var date: Date
        var note: String?
        var isCompleted: Bool
        var hasStarted: Bool = false
        var coverImageURL: String?

        var status: PlanStatus {
            get { isCompleted ? .completed : (hasStarted ? .ongoing : .pending) }
            set {
                isCompleted = newValue == .completed
                hasStarted = newValue != .pending
            }
        }

        init(animeTitle: String, destination: String, date: Date, note: String? = nil, isCompleted: Bool = false, coverImageURL: String? = nil) {
            self.id = UUID()
            self.animeTitle = animeTitle
            self.destination = destination
            self.date = date
            self.isCompleted = isCompleted
            self.note = note
            self.spots = []
            self.coverImageURL = coverImageURL
        }
    }

    @Model
    final class PilgrimageSpot {
        var name: String
        var address: String
        var note: String?
        var latitude: Double
        var longitude: Double
        var isFavorite: Bool
        var isVisited: Bool
        var imageURL: String?
        @Attribute(.externalStorage) var photoData: Data?
        @Attribute(.externalStorage) var referencePhotoData: Data?
        var anitabiBangumiID: Int?
        var anitabiPointID: String?
        var sourceAnimeTitle: String?
        var anitabiOrigin: String?
        var anitabiOriginURL: String?

        @Relationship(deleteRule: .cascade, inverse: \VisitLog.spot)
        var visitLogs: [VisitLog]

        init(name: String, address: String, latitude: Double, longitude: Double, isFavorite: Bool = false, isVisited: Bool = false, imageURL: String? = nil, anitabiBangumiID: Int? = nil, anitabiPointID: String? = nil, sourceAnimeTitle: String? = nil) {
            self.name = name
            self.address = address
            self.latitude = latitude
            self.longitude = longitude
            self.isFavorite = isFavorite
            self.isVisited = isVisited
            self.imageURL = imageURL
            self.anitabiBangumiID = anitabiBangumiID
            self.anitabiPointID = anitabiPointID
            self.sourceAnimeTitle = sourceAnimeTitle
            self.visitLogs = []
        }
    }

    @Model
    final class VisitLog {
        var id: UUID
        var date: Date
        var notes: String?
        var spot: PilgrimageSpot
        @Attribute(.externalStorage) var photoData: Data?
        @Attribute(.externalStorage) var referencePhotoData: Data?
        var sourceAnimeTitleSnapshot: String?

        init(date: Date, notes: String? = nil, spot: PilgrimageSpot) {
            self.id = UUID()
            self.date = date
            self.notes = notes
            self.spot = spot
        }
    }
}

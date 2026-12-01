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

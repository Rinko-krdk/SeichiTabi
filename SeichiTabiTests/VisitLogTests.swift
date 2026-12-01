import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct VisitLogTests {
    private func container() throws -> ModelContainer {
        try ModelContainer(
            for: PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func spot(_ name: String = "Station") -> PilgrimageSpot {
        PilgrimageSpot(name: name, address: "Tokyo", latitude: 35.7, longitude: 139.7)
    }

    @Test func repeatedCheckInOnlyWritesOneRecord() throws {
        let store = try container()
        let context = store.mainContext
        let first = spot("First")
        let second = spot("Second")
        context.insert(first)
        context.insert(second)
        try context.save()
        let saver = VisitLogSaveService()
        try saver.save(for: first, in: context)
        try saver.save(for: first, in: context)
        #expect(first.isVisited && first.visitLogs.count == 1)
        #expect(!second.isVisited && second.visitLogs.isEmpty)
        #expect(try context.fetchCount(FetchDescriptor<VisitLog>()) == 1)
    }

    @Test func savePersistsFieldsAndUpdatesPlanProgress() throws {
        let store = try container()
        let context = store.mainContext
        let plan = PilgrimagePlan(animeTitle: "Anime", destination: "Tokyo", date: .now)
        let first = spot()
        let second = spot("Other")
        plan.spots = [first, second]
        context.insert(plan)
        try context.save()
        let date = Date(timeIntervalSince1970: 1_780_000_000)

        try VisitLogSaveService().save(for: first, date: date, in: context)
        #expect(plan.spots.filter(\.isVisited).count == 1)
        #expect(first.visitLogs.count == 1)
        #expect(!second.isVisited && second.visitLogs.isEmpty)

        let reader = ModelContext(store)
        let log = try #require(reader.fetch(FetchDescriptor<VisitLog>()).first)
        #expect(log.date == date)
        #expect(log.notes == nil)
        #expect(log.photoData == nil && log.referencePhotoData == nil && log.sourceAnimeTitleSnapshot == nil)
        #expect(log.spot.isVisited)
        #expect(log.spot.visitLogs.count == 1)
        #expect(log.spot.visitLogs.first?.id == log.id)
    }

    @Test(arguments: [false, true])
    func failureRestoresOnlyThisVisitAndRetryDoesNotDuplicate(hasExistingLog: Bool) throws {
        enum SaveFailure: Error { case simulated }
        let store = try container()
        let context = store.mainContext
        context.autosaveEnabled = false
        let target = spot()
        let other = spot("Other")
        context.insert(target)
        context.insert(other)
        if hasExistingLog {
            try VisitLogSaveService().save(for: target, date: .now, in: context)
        }
        target.isVisited = false
        try context.save()
        let existingIDs = target.visitLogs.map(\.id)
        other.name = "Pending edit"
        let failing = VisitLogSaveService(persist: { _ in throw SaveFailure.simulated })
        #expect(throws: SaveFailure.self) {
            try failing.save(for: target, in: context)
        }
        #expect(!target.isVisited)
        #expect(target.visitLogs.map(\.id) == existingIDs)
        #expect(other.name == "Pending edit")
        #expect(context.hasChanges)
        // A later save/autosave must not persist the failed attempt.
        try context.save()
        let reader = ModelContext(store)
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == existingIDs.count)
        let reloaded = try #require(reader.fetch(FetchDescriptor<PilgrimageSpot>()).first { $0.name == "Station" })
        #expect(!reloaded.isVisited)
        #expect(reloaded.visitLogs.map(\.id) == existingIDs)
        #expect(try reader.fetch(FetchDescriptor<PilgrimageSpot>()).contains { $0.name == "Pending edit" })

        let retryDate = Date(timeIntervalSince1970: 1_780_000_000)
        try VisitLogSaveService().save(for: target, date: retryDate, in: context)
        try VisitLogSaveService().save(for: target, date: retryDate, in: context)
        let retryReader = ModelContext(store)
        let logs = try retryReader.fetch(FetchDescriptor<VisitLog>())
        #expect(logs.count == existingIDs.count + 1)
        #expect(logs.filter { $0.date == retryDate }.count == 1)
        #expect(target.isVisited && target.visitLogs.count == existingIDs.count + 1)
    }

    @Test func diskStoreSurvivesReopening() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Visits.store")
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        func write() throws -> UUID {
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
            let context = ModelContext(store)
            let target = spot()
            context.insert(target)
            try VisitLogSaveService().save(for: target, date: date, in: context)
            return try #require(target.visitLogs.first?.id)
        }
        let savedID = try write()
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reader = ModelContext(reopened)
        let logs = try reader.fetch(FetchDescriptor<VisitLog>())
        let log = try #require(logs.first)
        #expect(logs.count == 1 && log.id == savedID)
        #expect(log.date == date && log.notes == nil)
        #expect(log.spot.name == "Station" && log.spot.isVisited)
        #expect(log.spot.visitLogs.count == 1)
    }
}

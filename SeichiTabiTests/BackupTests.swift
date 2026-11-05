import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct BackupTests {
    private let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])

    private func memoryStore() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func fixture(in context: ModelContext) throws -> PilgrimagePlan {
        let date = Date(timeIntervalSince1970: 123456)
        let plan = PilgrimagePlan(animeTitle: "巡礼", destination: "Tokyo", date: date,
            note: " Plan note ", isCompleted: true, coverImageURL: "https://example.com/cover")
        plan.hasStarted = false // Preserve the exact flags, even for historical combinations.
        let spot = PilgrimageSpot(name: "Station", address: "Address", latitude: 35.5, longitude: 139.5,
            isFavorite: true, isVisited: false, imageURL: "https://example.com/image",
            anitabiBangumiID: 7, anitabiPointID: "point", sourceAnimeTitle: "Work")
        spot.note = ""
        spot.photoData = Data(repeating: 11, count: 300_000)
        spot.referencePhotoData = Data(repeating: 22, count: 300_001)
        spot.anitabiOrigin = "Origin"
        spot.anitabiOriginURL = "https://example.com/source"
        let log = VisitLog(date: date, notes: "Memory", spot: spot)
        log.photoData = Data(repeating: 33, count: 300_002)
        log.referencePhotoData = Data(repeating: 44, count: 300_003)
        log.sourceAnimeTitleSnapshot = "Original Work"
        let textLog = VisitLog(date: date.addingTimeInterval(1), spot: spot)
        spot.visitLogs = [log, textLog]
        let legacy = PilgrimageSpot(name: "Legacy", address: "", latitude: 100, longitude: 200, isVisited: true)
        plan.spots = [spot, legacy]
        context.insert(plan)
        let ongoing = PilgrimagePlan(animeTitle: "Ongoing", destination: "Kyoto", date: date)
        ongoing.hasStarted = true
        context.insert(ongoing)
        context.insert(PilgrimagePlan(animeTitle: "Pending", destination: "Osaka", date: date))
        try context.save()
        return plan
    }

    @Test(arguments: [false, true])
    func backupRestoresAllFieldsReopensAndCascades(deletePlan: Bool) throws {
        let source = try memoryStore()
        let sourceContext = ModelContext(source)
        let original = try fixture(in: sourceContext)
        let service = BackupService()
        let backup = try service.decode(service.export(from: sourceContext))
        #expect(backup.plans.count == 3 && backup.spotCount == 2 && backup.logCount == 2)
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Restored.store")
        do {
            let target = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
            let result = try service.restore(backup, into: target)
            #expect(result.added == 3 && result.skipped == 0)
            let duplicate = try service.restore(backup, into: target)
            #expect(duplicate.added == 0 && duplicate.skipped == 3)
        }
        do {
            let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
            let reader = ModelContext(reopened)
            let plans = try reader.fetch(FetchDescriptor<PilgrimagePlan>())
            let plan = try #require(plans.first { $0.id == original.id })
            #expect(plan.animeTitle == original.animeTitle && plan.destination == original.destination)
            #expect(plan.date == original.date && plan.note == original.note && plan.coverImageURL == original.coverImageURL)
            #expect(plan.isCompleted && !plan.hasStarted)
            #expect(plans.first { $0.animeTitle == "Ongoing" }?.status == .ongoing)
            #expect(plans.first { $0.animeTitle == "Pending" }?.status == .pending)
            let spot = try #require(plan.spots.first { $0.name == "Station" })
            let sourceSpot = try #require(original.spots.first { $0.name == "Station" })
            #expect(spot.address == sourceSpot.address && spot.note == "")
            #expect(spot.latitude == 35.5 && spot.longitude == 139.5 && spot.isFavorite && !spot.isVisited)
            #expect(spot.imageURL == sourceSpot.imageURL && spot.photoData == sourceSpot.photoData)
            #expect(spot.referencePhotoData == sourceSpot.referencePhotoData)
            #expect(spot.anitabiBangumiID == 7 && spot.anitabiPointID == "point" && spot.sourceAnimeTitle == "Work")
            #expect(spot.anitabiOrigin == "Origin" && spot.anitabiOriginURL == "https://example.com/source")
            #expect(spot.visitLogs.count == 2 && spot.visitLogs.allSatisfy { $0.spot === spot })
            let log = try #require(spot.visitLogs.first { $0.notes == "Memory" })
            let sourceLog = try #require(sourceSpot.visitLogs.first { $0.notes == "Memory" })
            #expect(log.id == sourceLog.id && log.date == sourceLog.date)
            #expect(log.photoData == sourceLog.photoData && log.referencePhotoData == sourceLog.referencePhotoData)
            #expect(log.sourceAnimeTitleSnapshot == "Original Work")
            let textLog = try #require(spot.visitLogs.first { $0.notes == nil })
            #expect(textLog.photoData == nil && textLog.referencePhotoData == nil && textLog.sourceAnimeTitleSnapshot == nil)
            let legacy = try #require(plan.spots.first { $0.name == "Legacy" })
            #expect(legacy.latitude == 100 && legacy.longitude == 200 && legacy.isVisited && legacy.visitLogs.isEmpty)
            #expect(legacy.note == nil && legacy.photoData == nil && legacy.referencePhotoData == nil)
            // Existing plans must never be reverted or merged by a repeated restore.
            plan.note = "Local edit"
            try reader.save()
            _ = try service.restore(backup, into: reopened)
            #expect(plan.note == "Local edit")
            if deletePlan { try PilgrimageDeleteService().delete(plan, in: reader) }
            else { try PilgrimageDeleteService().delete(spot, from: plan, in: reader) }
        }
        let finalStore = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let finalReader = ModelContext(finalStore)
        #expect(try finalReader.fetchCount(FetchDescriptor<VisitLog>()) == 0)
        #expect(try finalReader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == (deletePlan ? 0 : 1))
        #expect(try finalReader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == (deletePlan ? 2 : 3))
    }

    @Test func failedRestoreRollsBackOnlyImportAndRetryWorks() throws {
        enum Failure: Error { case simulated }
        let source = try memoryStore()
        let sourceContext = ModelContext(source)
        _ = try fixture(in: sourceContext)
        let service = BackupService()
        let backup = try service.decode(service.export(from: sourceContext))
        let target = try memoryStore()
        let editor = ModelContext(target)
        editor.autosaveEnabled = false
        let existing = PilgrimagePlan(animeTitle: "Keep", destination: "Kyoto", date: .now)
        editor.insert(existing)
        try editor.save()
        existing.note = "Unsaved edit"
        let failing = BackupService(persist: { $0.processPendingChanges(); throw Failure.simulated })
        #expect(throws: Failure.self) { try failing.restore(backup, into: target) }
        let reader = ModelContext(target)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 1)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 0)
        #expect(existing.note == "Unsaved edit" && editor.hasChanges)
        let result = try service.restore(backup, into: target)
        #expect(result.added == 3 && result.skipped == 0)
        #expect(existing.note == "Unsaved edit" && editor.hasChanges)
        try editor.save()
        #expect(try ModelContext(target).fetchCount(FetchDescriptor<PilgrimagePlan>()) == 4)
    }

    @Test func rejectsMalformedUnsupportedDuplicateAndConflictingBackups() throws {
        let source = try memoryStore()
        let context = ModelContext(source)
        _ = try fixture(in: context)
        let service = BackupService()
        let archive = try service.decode(service.export(from: context))
        let target = try memoryStore()
        #expect(throws: (any Error).self) { try service.decode(Data("invalid".utf8)) }
        var invalid = archive
        invalid.version = 2
        #expect(throws: BackupError.unsupportedFormat) { try service.restore(invalid, into: target) }
        invalid = archive
        invalid.format = "Other App"
        #expect(throws: BackupError.unsupportedFormat) { try service.restore(invalid, into: target) }
        invalid = archive
        invalid.plans.append(archive.plans[0])
        #expect(throws: BackupError.invalidContents) { try service.restore(invalid, into: target) }
        invalid = archive
        let index = try #require(invalid.plans.firstIndex { !$0.spots.isEmpty })
        let spotIndex = try #require(invalid.plans[index].spots.firstIndex { !$0.logs.isEmpty })
        let record = invalid.plans[index].spots[spotIndex].logs[0]
        invalid.plans[index].spots[spotIndex].logs.append(record)
        #expect(throws: BackupError.invalidContents) { try service.restore(invalid, into: target) }
        invalid = archive
        invalid.plans[0].date = Date(timeIntervalSinceReferenceDate: .infinity)
        #expect(throws: BackupError.invalidContents) { try service.restore(invalid, into: target) }
        invalid = archive
        invalid.plans[index].spots[spotIndex].latitude = .nan
        #expect(throws: BackupError.nonfiniteCoordinates) { try service.restore(invalid, into: target) }
        #expect(try ModelContext(target).fetchCount(FetchDescriptor<PilgrimagePlan>()) == 0)

        let otherContext = ModelContext(target)
        let other = PilgrimagePlan(animeTitle: "Other", destination: "Tokyo", date: .now)
        let spot = PilgrimageSpot(name: "Other", address: "", latitude: 0, longitude: 0)
        let log = VisitLog(date: .now, spot: spot)
        log.id = record.id
        spot.visitLogs = [log]
        other.spots = [spot]
        otherContext.insert(other)
        try otherContext.save()
        #expect(throws: BackupError.conflictingLog) { try service.restore(archive, into: target) }
        #expect(try ModelContext(target).fetchCount(FetchDescriptor<PilgrimagePlan>()) == 1)
    }

    @Test func emptyBackupIsValidAndDoesNotSaveUnrelatedChanges() throws {
        let store = try memoryStore()
        let context = ModelContext(store)
        let service = BackupService()
        let archive = try service.decode(service.export(from: context))
        #expect(archive.plans.isEmpty && archive.spotCount == 0 && archive.logCount == 0)
        let noSave = BackupService(persist: { _ in Issue.record("An empty restore shouldn't save") })
        let result = try noSave.restore(archive, into: store)
        #expect(result.added == 0 && result.skipped == 0)
    }
}

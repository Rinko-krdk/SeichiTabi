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
        spot.photoData = Data(repeating: 11, count: 300_000)
        spot.anitabiOrigin = "Origin"
        spot.anitabiOriginURL = "https://example.com/source"
        spot.visitLogs = [
            VisitLog(date: date, spot: spot),
            VisitLog(date: date.addingTimeInterval(1), spot: spot)
        ]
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
        let routeSpot = try #require(original.spots.first { $0.name == "Station" })
        let routeSpotID = UUID()
        routeSpot.routePlanningID = routeSpotID
        let settings = RoutePlanningSettings(start: .spot(routeSpotID), finish: .returnToStart,
                                             departure: 540, latestArrival: 1020)
        original.routePlanningData = try JSONEncoder().encode(settings)
        try sourceContext.save()
        let service = BackupService()
        let backup = try service.decode(service.export(from: sourceContext))
        #expect(backup.version == 2)
        #expect(backup.plans.first { $0.id == original.id }?.routePlanningSettings == settings)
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
            #expect(try plan.readRoutePlanningSettings() == settings)
            #expect(plan.animeTitle == original.animeTitle && plan.destination == original.destination)
            #expect(plan.date == original.date && plan.note == original.note && plan.coverImageURL == original.coverImageURL)
            #expect(plan.isCompleted && !plan.hasStarted)
            #expect(plans.first { $0.animeTitle == "Ongoing" }?.status == .ongoing)
            #expect(plans.first { $0.animeTitle == "Pending" }?.status == .pending)
            let spot = try #require(plan.spots.first { $0.name == "Station" })
            #expect(spot.routePlanningID == routeSpotID)
            let candidate = RoutePlanningDraft.Candidate(id: routeSpotID, name: spot.name,
                coordinate: .init(latitude: spot.latitude, longitude: spot.longitude))
            let draft = RoutePlanningDraft(tripDate: plan.date, candidates: [candidate],
                                           settings: try plan.readRoutePlanningSettings())
            #expect(draft.finish.choice == .returnToStart && draft.resolvedFinish.choice == .spot(routeSpotID))
            let sourceSpot = try #require(original.spots.first { $0.name == "Station" })
            #expect(spot.address == sourceSpot.address && spot.note == nil)
            #expect(spot.latitude == 35.5 && spot.longitude == 139.5 && spot.isFavorite && !spot.isVisited)
            #expect(spot.imageURL == sourceSpot.imageURL && spot.photoData == sourceSpot.photoData)
            #expect(spot.referencePhotoData == nil)
            #expect(spot.anitabiBangumiID == 7 && spot.anitabiPointID == "point" && spot.sourceAnimeTitle == "Work")
            #expect(spot.anitabiOrigin == "Origin" && spot.anitabiOriginURL == "https://example.com/source")
            #expect(spot.visitLogs.count == 2 && spot.visitLogs.allSatisfy { $0.spot === spot })
            for sourceLog in sourceSpot.visitLogs {
                let log = try #require(spot.visitLogs.first { $0.id == sourceLog.id })
                #expect(log.date == sourceLog.date && log.notes == nil)
                #expect(log.photoData == nil && log.referencePhotoData == nil && log.sourceAnimeTitleSnapshot == nil)
            }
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

    @Test func legacyArchiveRestoresPlansWithoutRetiredData() throws {
        let source = try memoryStore()
        let context = ModelContext(source)
        let original = try fixture(in: context)
        let service = BackupService()
        // The previous format used the same plan keys and these extra spot and visit fields.
        var json = try #require(JSONSerialization.jsonObject(with: service.export(from: context)) as? [String: Any])
        var plans = try #require(json["plans"] as? [[String: Any]])
        let index = try #require(plans.firstIndex { ($0["animeTitle"] as? String) == original.animeTitle })
        var spots = try #require(plans[index]["spots"] as? [[String: Any]])
        let stationIndex = try #require(spots.firstIndex { ($0["name"] as? String) == "Station" })
        var visits = try #require(spots[stationIndex]["logs"] as? [[String: Any]])
        visits[0]["notes"] = "Retired visit note"
        visits[0]["photoData"] = Data([1]).base64EncodedString()
        visits[0]["referencePhotoData"] = Data([2]).base64EncodedString()
        visits[0]["sourceAnimeTitleSnapshot"] = "Retired snapshot title"
        spots[stationIndex]["logs"] = visits
        spots[stationIndex]["note"] = "Retired spot note"
        spots[stationIndex]["referencePhotoData"] = Data([3]).base64EncodedString()
        plans[index]["spots"] = spots
        json["plans"] = plans
        json["version"] = 1

        let archive = try service.decode(JSONSerialization.data(withJSONObject: json))
        #expect(archive.version == 1 && archive.logCount == 0)
        let destination = try memoryStore()
        let result = try service.restore(archive, into: destination)
        #expect(result.added == 3 && result.skipped == 0)
        let reader = ModelContext(destination)
        let restored = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.id == original.id })
        #expect(restored.note == original.note && restored.isCompleted)
        let station = try #require(restored.spots.first { $0.name == "Station" })
        #expect(station.note == nil && station.referencePhotoData == nil)
        #expect(station.photoData == Data(repeating: 11, count: 300_000) && station.anitabiPointID == "point")
        #expect(restored.spots.first { $0.name == "Legacy" }?.isVisited == true)
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 0)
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
        invalid.version = PilgrimageBackup.currentVersion + 1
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

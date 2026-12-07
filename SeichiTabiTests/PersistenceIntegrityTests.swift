import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct PersistenceIntegrityTests {
    private enum Failure: Error { case simulated }
    private let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])

    @Test func routeSettingsRetryReopenAndClearDeletedSpotReference() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Routes.store")
        let candidate = RoutePlanningDraft.Candidate(name: "Start", coordinate: .init(latitude: 35, longitude: 139))
        var draft = RoutePlanningDraft(tripDate: .now, candidates: [candidate])
        draft.start.choice = .spot(candidate.id)
        draft.finish = .init(choice: .custom, name: " Museum ", latitude: "35.01", longitude: "139.01")
        draft.hours.opensAt = 9 * 60 + 5
        let expected = RoutePlanningSettings(start: .spot(candidate.id),
            finish: .custom(name: "Museum", latitude: 35.01, longitude: 139.01), departure: 545, latestArrival: 660)

        do {
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let target = plan("Target", logs: 0)
            let other = plan("Other", logs: 0)
            let endpoint = try #require(target.spots.first)
            context.insert(target)
            context.insert(other)
            try context.save()
            other.note = "Pending"
            let mapping = [candidate.id: endpoint]
            let failing = PlanSaveService(persist: { context in
                context.processPendingChanges()
                throw Failure.simulated
            })
            #expect(throws: Failure.self) {
                try failing.saveRouteSettings(draft, for: target, spotsByID: mapping, in: context)
            }
            #expect(target.routePlanningData == nil && endpoint.routePlanningID == nil && other.note == "Pending")
            let service = PlanSaveService()
            try service.saveRouteSettings(draft, for: target, spotsByID: mapping, in: context)
            #expect(try target.readRoutePlanningSettings()?.departure == 545)
            draft.hours.closesAt = 660
            try service.saveRouteSettings(draft, for: target, spotsByID: mapping, in: context)

            draft.hours.opensAt = 700
            draft.finish.latitude = "-"
            try service.saveRouteSettings(draft, for: target, spotsByID: mapping, in: context)
            #expect(try target.readRoutePlanningSettings() == expected)
            endpoint.name = "Renamed"
            endpoint.latitude = 36
            try context.save()
        }
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(reopened)
        let plans = try context.fetch(FetchDescriptor<PilgrimagePlan>())
        let target = try #require(plans.first { $0.animeTitle == "Target" })
        let endpoint = try #require(target.spots.first)
        let id = try #require(endpoint.routePlanningID)
        let current = RoutePlanningDraft.Candidate(id: id, name: endpoint.name,
            coordinate: .init(latitude: endpoint.latitude, longitude: endpoint.longitude))
        let saved = try target.readRoutePlanningSettings()
        let restored = RoutePlanningDraft(tripDate: target.date, candidates: [current], settings: saved)
        #expect(saved == expected)
        #expect(restored.start.choice == .spot(candidate.id) && restored.name(for: restored.start) == "Renamed")
        #expect(restored.candidates.first?.coordinate.latitude == 36)
        #expect(restored.finish.customCoordinate == .init(latitude: 35.01, longitude: 139.01))
        #expect(restored.hours == .init(opensAt: 545, closesAt: 660))
        #expect(plans.first { $0.animeTitle == "Other" }?.routePlanningData == nil)
        let failedDelete = PilgrimageDeleteService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try failedDelete.delete(endpoint, from: target, in: context) }
        #expect(try target.readRoutePlanningSettings() == expected)
        try PilgrimageDeleteService().delete(endpoint, from: target, in: context)
        let finalStore = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reader = ModelContext(finalStore)
        let loaded = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.id == target.id })
        var afterDeletion = expected
        afterDeletion.start = nil
        #expect(try loaded.readRoutePlanningSettings() == afterDeletion)
        #expect(loaded.spots.isEmpty)
    }

    @Test func spatialSaveFailureBackupAndDeletePreserveLegacySettings() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Spatial.store")
        let configuration = ModelConfiguration(url: url)
        let firstID = UUID(), secondID = UUID()
        let legacy = RoutePlanningSettings(start: .spot(firstID), finish: .returnToStart, departure: 500, latestArrival: 840)
        let arrangement = SpatialRouteArrangement(groups: [.init(spotIDs: [secondID, firstID], locked: true)])
        let backupService = BackupService()
        let identifier: UUID
        do {
            let container = try ModelContainer(for: schema, configurations: configuration)
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let target = plan("Spatial", logs: 0)
            identifier = target.id
            let first = try #require(target.spots.first)
            first.routePlanningID = firstID
            let second = spot("Second")
            target.spots.append(second)
            target.routePlanningData = try JSONEncoder().encode(legacy)
            context.insert(target)
            try context.save()
            let mapping = [firstID: first, secondID: second]
            let failing = PlanSaveService(persist: { _ in throw Failure.simulated })
            #expect(throws: Failure.self) {
                try failing.saveSpatialRoute(arrangement, start: legacy.start, finish: legacy.finish, for: target,
                                             spotsByID: mapping, in: context)
            }
            #expect(try target.readRoutePlanningSettings() == legacy)
            #expect(second.routePlanningID == nil)
            try PlanSaveService().saveSpatialRoute(arrangement, start: legacy.start, finish: legacy.finish,
                                                   for: target, spotsByID: mapping, in: context)
        }

        let reopened = try ModelContainer(for: schema, configurations: configuration)
        let context = ModelContext(reopened)
        let target = try #require(context.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.id == identifier })
        let saved = try #require(try target.readRoutePlanningSettings())
        #expect(saved.departure == 500 && saved.latestArrival == 840 && saved.spatial == arrangement)
        let archive = try backupService.decode(backupService.export(from: context))
        #expect(archive.version == 3)
        let restored = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        _ = try backupService.restore(archive, into: restored)
        let reader = ModelContext(restored)
        let plan = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(try plan.readRoutePlanningSettings() == saved)
        let first = try #require(plan.spots.first { $0.routePlanningID == firstID })
        let failingDelete = PilgrimageDeleteService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try failingDelete.delete(first, from: plan, in: reader) }
        #expect(try plan.readRoutePlanningSettings() == saved)
        try PilgrimageDeleteService().delete(first, from: plan, in: reader)
        let remaining = try #require(try plan.readRoutePlanningSettings())
        #expect(remaining.start == nil && remaining.finish == .returnToStart)
        #expect(remaining.departure == 500 && remaining.latestArrival == 840)
        #expect(remaining.spatial?.groups.first?.spotIDs == [secondID] && remaining.spatial?.groups.first?.locked == true)
        let second = try #require(plan.spots.first)
        try PilgrimageDeleteService().delete(second, from: plan, in: reader)
        #expect(try plan.readRoutePlanningSettings()?.spatial?.groups.isEmpty == true)
    }

    @Test(arguments: [PlanStatus.pending, .ongoing, .completed])
    func planMetadataPersistsWithoutChangingOwnedData(status: PlanStatus) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Plan.store")
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(store)
        let date = Date(timeIntervalSince1970: 1000)
        let created = try PlanSaveService().create(PlanDraft(name: "  Trip\n", destination: " Tokyo ", date: date, note: " Original "), in: context)
        let reader = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(url: url)))
        let saved = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(saved.id == created.id && saved.animeTitle == "Trip" && saved.destination == "Tokyo")
        #expect(saved.date == date && saved.note == " Original " && saved.status == .pending && saved.spots.isEmpty)

        created.status = status
        created.coverImageURL = "https://example.com/cover.jpg"
        let location = spot("Place")
        location.photoData = Data([1, 2, 3])
        location.anitabiBangumiID = 7; location.anitabiPointID = "point"
        location.isVisited = true
        let log = VisitLog(date: date, notes: "Memory", spot: location)
        location.visitLogs = [log]
        created.spots = [location]
        try context.save()
        let flags = (created.hasStarted, created.isCompleted)
        var draft = PlanDraft(plan: created)
        draft.name = " Renamed "; draft.destination = " Kyoto "; draft.date = date.addingTimeInterval(86400); draft.note = ""
        #expect(created.animeTitle == "Trip" && created.note == " Original ") // Draft changes do not mutate the model.
        try PlanSaveService().update(created, with: draft, in: context)
        let reopened = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(url: url)))
        let updated = try #require(reopened.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(updated.id == created.id && updated.animeTitle == "Renamed" && updated.destination == "Kyoto")
        #expect(updated.date == draft.date && updated.note == "")
        #expect(updated.hasStarted == flags.0 && updated.isCompleted == flags.1)
        #expect(updated.coverImageURL == "https://example.com/cover.jpg")
        let retained = try #require(updated.spots.first)
        #expect(updated.spots.count == 1 && retained.isVisited && retained.photoData == Data([1, 2, 3]))
        #expect(retained.anitabiBangumiID == 7 && retained.anitabiPointID == "point")
        #expect(retained.visitLogs.count == 1 && retained.visitLogs.first?.id == log.id)
        #expect(retained.visitLogs.first?.spot === retained)
        try PilgrimageDeleteService().delete(updated, in: reopened)
        let afterDeletion = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(url: url)))
        #expect(try afterDeletion.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
        #expect(try afterDeletion.fetchCount(FetchDescriptor<VisitLog>()) == 0)
    }

    @Test func planFieldEditsValidateIndependentlyAndPreserveOtherValues() throws {
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let plan = plan("Original", logs: 1)
        plan.note = nil
        plan.destination = " "
        context.insert(plan)
        try context.save()
        var saves = 0
        let service = PlanSaveService(persist: { context in
            saves += 1
            try context.save()
        })
        try service.update(plan, change: .name("  New title "), in: context)
        try service.update(plan, change: .name("New title"), in: context)
        try service.update(plan, change: .note(""), in: context)
        #expect(saves == 1)
        #expect(plan.note == nil)
        #expect(throws: PlanSaveError.invalidFields) {
            try service.update(plan, change: .destination("\n"), in: context)
        }

        plan.date = .distantPast
        let failing = PlanSaveService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.simulated) {
            try failing.update(plan, change: .note(" draft "), in: context)
        }
        #expect(plan.note == nil && plan.date == .distantPast)
        try service.update(plan, change: .note(" draft "), in: context)
        try service.update(plan, change: .note(""), in: context)
        let read = try #require(ModelContext(store).fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(read.animeTitle == "New title" && read.destination == " ")
        #expect(read.date == .distantPast && read.note == "" && read.spots.first?.visitLogs.count == 1)
    }

    @Test(arguments: [false, true])
    func planSaveFailureRestoresOnlyTargetAndRetryDoesNotDuplicate(saveBeforeRetry: Bool) throws {
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let target = plan("Target", logs: 1)
        target.note = nil
        let other = plan("Other", logs: 0)
        context.insert(target); context.insert(other); try context.save()
        let originalDate = target.date
        other.note = "Pending edit"
        let draft = PlanDraft(name: "Changed", destination: "Kyoto", date: .distantPast, note: " Keep whitespace ")
        let failing = PlanSaveService(persist: { $0.processPendingChanges(); throw Failure.simulated })
        #expect(throws: Failure.self) { try failing.create(draft, in: context) }
        #expect(throws: Failure.self) { try failing.update(target, with: draft, in: context) }
        #expect(target.animeTitle == "Target" && target.destination == "Tokyo" && target.date == originalDate && target.note == nil)
        #expect(other.note == "Pending edit" && target.spots.first?.visitLogs.count == 1)
        if saveBeforeRetry { try context.save() }
        #expect(try ModelContext(store).fetchCount(FetchDescriptor<PilgrimagePlan>()) == 2)
        try PlanSaveService().create(draft, in: context)
        try PlanSaveService().update(target, with: draft, in: context)
        let reader = ModelContext(store)
        let plans = try reader.fetch(FetchDescriptor<PilgrimagePlan>())
        #expect(plans.count == 3 && plans.filter { $0.animeTitle == "Changed" }.count == 2)
        #expect(plans.first { $0.id == target.id }?.note == " Keep whitespace ")
        #expect(plans.first { $0.id == other.id }?.note == "Pending edit")
    }

    @Test func planMetadataSaveRejectsDeletionInAnotherContext() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "DeletedPlan.store")
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let editor = ModelContext(store)
        editor.autosaveEnabled = false
        let target = try PlanSaveService().create(PlanDraft(name: "Original", destination: "Tokyo"), in: editor)
        let remover = ModelContext(store)
        let removed = try #require(remover.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        try PilgrimageDeleteService().delete(removed, in: remover)
        #expect(throws: PlanSaveError.targetUnavailable) {
            try PlanSaveService().update(target, with: PlanDraft(name: "Changed", destination: "Kyoto"), in: editor)
        }
        #expect(throws: PlanSaveError.targetUnavailable) {
            try PlanSaveService().update(target, change: .name("Changed"), in: editor)
        }
        #expect(target.animeTitle == "Original" && !editor.hasChanges)
        let reader = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(url: url)))
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 0)
    }

    @Test func invalidPlanDraftsAndUnavailableTargetsCannotBeSaved() throws {
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        let target = plan("Target", logs: 0)
        context.insert(target); try context.save()
        for draft in [PlanDraft(name: " \n", destination: "Tokyo"), PlanDraft(name: "Trip", destination: "\t ")] {
            #expect(throws: PlanSaveError.invalidFields) { try PlanSaveService().create(draft, in: context) }
            #expect(throws: PlanSaveError.invalidFields) { try PlanSaveService().update(target, with: draft, in: context) }
        }
        #expect(!context.hasChanges)
        let draft = PlanDraft(name: "Changed", destination: "Kyoto")
        let otherContext = ModelContext(store)
        #expect(throws: PlanSaveError.targetUnavailable) { try PlanSaveService().update(target, with: draft, in: otherContext) }
        context.delete(target)
        #expect(throws: PlanSaveError.targetUnavailable) { try PlanSaveService().update(target, with: draft, in: context) }
        try context.save()
        #expect(throws: PlanSaveError.targetUnavailable) { try PlanSaveService().update(target, with: draft, in: context) }
        #expect(try context.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 0)
    }

    private func spot(_ name: String) -> PilgrimageSpot {
        PilgrimageSpot(name: name, address: "Tokyo", latitude: 35.7, longitude: 139.7)
    }

    private func plan(_ name: String, logs: Int) -> PilgrimagePlan {
        let plan = PilgrimagePlan(animeTitle: name, destination: "Tokyo", date: .now)
        let target = spot(name)
        plan.spots = [target]
        for index in 0..<logs {
            let log = VisitLog(date: .now, notes: "Memory \(index)", spot: target)
            if !target.visitLogs.contains(where: { $0 === log }) { target.visitLogs.append(log) }
        }
        target.isVisited = logs > 0
        return plan
    }

    @Test(arguments: [false, true], [0, 2])
    func deletingGraphSurvivesReopening(deletePlan: Bool, logCount: Int) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Deletion.store")
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(store)
        let target = plan("Target", logs: logCount)
        let sibling = spot("Sibling")
        target.spots.append(sibling)
        let survivor = plan("Survivor", logs: 1)
        context.insert(target)
        context.insert(survivor)
        try context.save()
        let targetSpot = try #require(target.spots.first { $0.name == "Target" })
        if deletePlan {
            try PilgrimageDeleteService().delete(target, in: context)
        } else {
            try PilgrimageDeleteService().delete(targetSpot, from: target, in: context)
        }
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reader = ModelContext(reopened)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == (deletePlan ? 1 : 2))
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == (deletePlan ? 1 : 2))
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 1)
        let remaining = try #require(reader.fetch(FetchDescriptor<VisitLog>()).first)
        #expect(remaining.spot.name == "Survivor" && remaining.spot.visitLogs.count == 1)
        if !deletePlan {
            let parent = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.id == target.id })
            #expect(parent.spots.map(\.name) == ["Sibling"])
        }
    }

    @Test(arguments: [false, true], [false, true])
    func failedDeletionRestoresGraphAndPreservesOtherEdits(deletePlan: Bool, saveBeforeRetry: Bool) throws {
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let target = plan("Target", logs: 2)
        let survivor = plan("Survivor", logs: 1)
        for log in target.spots.flatMap(\.visitLogs) {
            log.photoData = Data([1, 2, 3])
            log.referencePhotoData = Data([4, 5, 6])
            log.sourceAnimeTitleSnapshot = "Original Anime"
        }
        context.insert(target)
        context.insert(survivor)
        try context.save()
        let targetSpot = try #require(target.spots.first)
        let originalIDs = Set(targetSpot.visitLogs.map(\.id))
        survivor.note = "Pending unrelated edit"
        let service = PilgrimageDeleteService(persist: {
            $0.processPendingChanges()
            throw Failure.simulated
        })
        #expect(throws: Failure.self) {
            if deletePlan { try service.delete(target, in: context) }
            else { try service.delete(targetSpot, from: target, in: context) }
        }
        #expect(target.spots.first === targetSpot)
        #expect(Set(targetSpot.visitLogs.map(\.id)) == originalIDs)
        #expect(targetSpot.visitLogs.allSatisfy { $0.spot === targetSpot })
        #expect(targetSpot.visitLogs.allSatisfy {
            $0.photoData == Data([1, 2, 3]) && $0.referencePhotoData == Data([4, 5, 6]) && $0.sourceAnimeTitleSnapshot == "Original Anime"
        })
        #expect(survivor.note == "Pending unrelated edit")
        if saveBeforeRetry {
            try context.save() // A later autosave must not enact the failed deletion.
            let reader = ModelContext(store)
            #expect(try reader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 2)
            #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 2)
            #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 3)
            let restored = try reader.fetch(FetchDescriptor<VisitLog>()).filter { originalIDs.contains($0.id) }
            #expect(restored.count == 2 && restored.allSatisfy {
                $0.photoData == Data([1, 2, 3]) && $0.referencePhotoData == Data([4, 5, 6]) && $0.sourceAnimeTitleSnapshot == "Original Anime"
            })
            #expect(try reader.fetch(FetchDescriptor<PilgrimagePlan>()).contains { $0.note == "Pending unrelated edit" })
        }
        if deletePlan { try PilgrimageDeleteService().delete(target, in: context) }
        else { try PilgrimageDeleteService().delete(targetSpot, from: target, in: context) }
        let afterRetry = ModelContext(store)
        #expect(try afterRetry.fetchCount(FetchDescriptor<VisitLog>()) == 1)
    }

    @Test func spotSaveFailurePreservesDraftTargetAndUnrelatedChanges() throws {
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let target = plan("Target", logs: 1)
        let original = try #require(target.spots.first)
        original.latitude = 100 // Existing bad data can be corrected, never silently clamped.
        context.insert(target)
        let other = plan("Other", logs: 0)
        context.insert(other)
        try context.save()
        other.note = "Pending edit"
        let draft = SpotDraft(name: "Corrected", address: "New address",
                              coordinate: SpotCoordinate(latitude: -35, longitude: 0), isFavorite: true, isVisited: false)
        let failing = SpotSaveService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try failing.update(original, with: draft, in: context) }
        #expect(original.name == "Target" && original.latitude == 100 && original.longitude == 139.7)
        #expect(original.address == "Tokyo" && !original.isFavorite && original.isVisited)
        #expect(original.visitLogs.count == 1 && other.note == "Pending edit")
        #expect(throws: Failure.self) { try failing.add(draft, to: target, in: context) }
        #expect(target.spots.count == 1)
        try context.save()
        let reader = ModelContext(store)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 2)
        #expect(try reader.fetch(FetchDescriptor<PilgrimageSpot>()).contains { $0.latitude == 100 && $0.name == "Target" })
        try SpotSaveService().update(original, with: draft, in: context)
        try SpotSaveService().add(draft, to: target, in: context)
        let afterRetry = ModelContext(store)
        #expect(try afterRetry.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 3)
        #expect(try afterRetry.fetch(FetchDescriptor<PilgrimageSpot>()).filter { $0.name == "Corrected" && $0.latitude == -35 }.count == 2)
    }

    @Test func spotFieldEditsSaveIndependentlyAndCoordinatePairRecoversTogether() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "SpotEdits.store")
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let plan = plan("Target", logs: 1)
        let spot = try #require(plan.spots.first)
        spot.latitude = 100
        spot.photoData = Data([1, 2])
        spot.imageURL = "https://example.com/photo.jpg"
        context.insert(plan)
        try context.save()

        let service = SpotSaveService()
        try service.update(spot, change: .favorite(true), in: context)
        try service.update(spot, change: .visited(false), in: context)
        try service.update(spot, change: .photo(nil), in: context)
        #expect(throws: SpotSaveError.invalidFields) {
            try service.update(spot, change: .coordinate(.init(latitude: 35, longitude: 181)), in: context)
        }
        #expect(spot.latitude == 100 && spot.longitude == 139.7 && spot.isFavorite)
        let corrected = SpotCoordinate(latitude: -35, longitude: 180)
        let failing = SpotSaveService(persist: { context in
            #expect(spot.latitude == -35 && spot.longitude == 180)
            context.processPendingChanges()
            throw Failure.simulated
        })
        #expect(throws: Failure.simulated) {
            try failing.update(spot, change: .coordinate(corrected), in: context)
        }
        #expect(spot.latitude == 100 && spot.longitude == 139.7)
        try context.save()
        let oldSpot = try #require(ModelContext(store).fetch(FetchDescriptor<PilgrimageSpot>()).first)
        #expect(oldSpot.latitude == 100 && oldSpot.longitude == 139.7)
        try service.update(spot, change: .coordinate(corrected), in: context)
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reloaded = try #require(ModelContext(reopened).fetch(FetchDescriptor<PilgrimageSpot>()).first)
        #expect(reloaded.latitude == -35 && reloaded.longitude == 180 && reloaded.isFavorite)
        #expect(!reloaded.isVisited && reloaded.visitLogs.count == 1)
        #expect(reloaded.photoData == nil && reloaded.imageURL == "https://example.com/photo.jpg")
    }

    @Test func spotFieldEditRejectsDeletionInAnotherContext() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "DeletedSpot.store")
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(store)
        let plan = plan("Target", logs: 1)
        let spot = try #require(plan.spots.first)
        context.insert(plan)
        try context.save()
        let remover = ModelContext(store)
        let removalPlan = try #require(remover.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        let removalSpot = try #require(removalPlan.spots.first)
        try PilgrimageDeleteService().delete(removalSpot, from: removalPlan, in: remover)

        #expect(throws: SpotSaveError.spotUnavailable) {
            try SpotSaveService().update(spot, change: .favorite(true), in: context)
        }
        #expect(!context.hasChanges)
        #expect(try ModelContext(store).fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
    }

    @Test func invalidSpotDraftCannotMutateModels() throws {
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        let target = plan("Target", logs: 0)
        context.insert(target)
        try context.save()
        let original = try #require(target.spots.first)
        for draft in [
            SpotDraft(name: " ", address: "", coordinate: SpotCoordinate(latitude: 0, longitude: 0), isFavorite: false, isVisited: false),
            SpotDraft(name: "Bad", address: "", coordinate: SpotCoordinate(latitude: 91, longitude: 0), isFavorite: false, isVisited: false)
        ] {
            #expect(throws: SpotSaveError.self) { try SpotSaveService().add(draft, to: target, in: context) }
            #expect(throws: SpotSaveError.self) { try SpotSaveService().update(original, with: draft, in: context) }
        }
        #expect(!context.hasChanges && target.spots.count == 1 && original.name == "Target")
    }

    @Test func validCoordinatesPersistAcrossDiskReopening() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Coordinates.store")
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(store)
        let target = plan("Target", logs: 0)
        context.insert(target)
        let draft = SpotDraft(name: "Boundary", address: "", coordinate: SpotCoordinate(latitude: -90, longitude: 180), isFavorite: true, isVisited: false)
        try SpotSaveService().add(draft, to: target, in: context)
        let existing = try #require(target.spots.first { $0.name == "Target" })
        try SpotSaveService().update(existing, with: SpotDraft(name: "Zero", address: "", coordinate: SpotCoordinate(latitude: 0, longitude: 0), isFavorite: false, isVisited: false), in: context)
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reader = ModelContext(reopened)
        let spots = try reader.fetch(FetchDescriptor<PilgrimageSpot>())
        #expect(spots.contains { $0.name == "Boundary" && $0.latitude == -90 && $0.longitude == 180 })
        #expect(spots.contains { $0.name == "Zero" && $0.latitude == 0 && $0.longitude == 0 })
    }

    @Test func importedSaveRevalidatesCoordinatesBeforeInsertion() throws {
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        let draft = plan("Invalid import", logs: 0)
        let target = try #require(draft.spots.first)
        for invalid in [91.0, Double.nan, Double.infinity] {
            target.latitude = invalid
            #expect(throws: PilgrimageImportError.self) { try ImportedPlanSaveService().save(draft, in: context) }
            #expect(!context.hasChanges)
        }
        draft.spots = []
        #expect(throws: PilgrimageImportError.self) { try ImportedPlanSaveService().save(draft, in: context) }
        #expect(try context.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 0)
    }

    @Test(arguments: [false, true])
    func importedPlanFailureDoesNotPersistAndCanRetry(saveBeforeRetry: Bool) throws {
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let imported = plan("Import", logs: 0)
        imported.spots.first?.anitabiBangumiID = 1
        imported.spots.first?.anitabiPointID = "import-point"
        imported.spots.first?.sourceAnimeTitle = "Source work"
        let other = plan("Other", logs: 0)
        context.insert(other)
        try context.save()
        other.note = "Pending"
        #expect(throws: Failure.self) {
            try ImportedPlanSaveService(persist: { _ in throw Failure.simulated }).save(imported, in: context)
        }
        if saveBeforeRetry { try context.save() }
        #expect(try ModelContext(store).fetchCount(FetchDescriptor<PilgrimagePlan>()) == 1)
        #expect(other.note == "Pending" && imported.spots.count == 1)
        try ImportedPlanSaveService().save(imported, in: context)
        let reader = ModelContext(store)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 2)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 2)
        let saved = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.id == imported.id })
        #expect(saved.spots.count == 1 && saved.spots.first?.name == "Import")
    }
}

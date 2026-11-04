import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct PersistenceIntegrityTests {
    private enum Failure: Error { case simulated }
    private let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])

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
        #expect(survivor.note == "Pending unrelated edit")
        if saveBeforeRetry {
            try context.save() // A later autosave must not enact the failed deletion.
            let reader = ModelContext(store)
            #expect(try reader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 2)
            #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 2)
            #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 3)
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

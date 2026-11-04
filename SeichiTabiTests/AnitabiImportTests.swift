import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct AnitabiImportTests {
    private enum Failure: Error { case simulated }
    private let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])

    private func store() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func spot(_ point: String = "point", work: Int = 1) -> PilgrimageSpot {
        PilgrimageSpot(name: "Station", address: "Tokyo", latitude: 35.7, longitude: 139.7,
            imageURL: "https://example.com/\(point).jpg", anitabiBangumiID: work,
            anitabiPointID: point, sourceAnimeTitle: "Work \(work)")
    }

    private func plan(_ title: String = "Tokyo trip") -> PilgrimagePlan {
        PilgrimagePlan(animeTitle: title, destination: "Tokyo", date: Date(timeIntervalSince1970: 1_780_000_000), note: "Keep note")
    }

    private func response() -> AnitabiBangumiResponse {
        AnitabiBangumiResponse(id: 7, cn: "Source work", title: "Fallback", city: "Tokyo", cover: nil, geo: [], litePoints: [
            AnitabiLitePoint(id: "a", cn: nil, name: "A", image: nil, ep: nil, s: nil, geo: [35, 139]),
            AnitabiLitePoint(id: "a", cn: nil, name: "A repeated", image: nil, ep: nil, s: nil, geo: [35, 139]),
            AnitabiLitePoint(id: "b", cn: nil, name: "B", image: nil, ep: nil, s: nil, geo: [36, 140]),
            AnitabiLitePoint(id: " ", cn: nil, name: "No ID", image: nil, ep: nil, s: nil, geo: [35, 139])
        ])
    }

    @Test func mapperRetainsSourceAndSeparatesInvalidAndDuplicateCounts() throws {
        let result = try PilgrimageImportRepository().makePlan(from: response())
        #expect(result.plan.spots.count == 2 && result.skippedSpotCount == 1 && result.duplicateSpotCount == 1)
        let first = try #require(result.plan.spots.first)
        #expect(first.anitabiBangumiID == 7 && first.anitabiPointID == "a" && first.sourceAnimeTitle == "Source work")
        #expect(AnitabiSourceKey(bangumiID: 0, pointID: "a") == nil)
        #expect(AnitabiSourceKey(bangumiID: 7, pointID: " ") == nil)
    }

    @Test func selectionDefaultsToNewSpotsAndClearOrCancelWritesNothing() async throws {
        let response = response()
        let model = ImportPlanViewModel(fetch: { _ in response })
        model.subjectIDText = "7"
        let existing = Set([try #require(AnitabiSourceKey(bangumiID: 7, pointID: "a"))])
        await model.importBangumi(excluding: existing)
        #expect(model.selectedSpots().map(\.anitabiPointID) == ["b"])
        let existingKey = try #require(existing.first)
        model.toggle(existingKey, excluding: existing)
        #expect(!model.selectedSources.contains(existingKey))
        model.clearSelection()
        #expect(model.selectedSpots().isEmpty)
        model.selectAll(excluding: existing)
        #expect(model.selectedSpots().map(\.anitabiPointID) == ["b"])
        let imported = try #require(model.importedPlan)
        #expect(model.selectedSpots(excluding: Set(imported.spots.compactMap(\.anitabiSourceKey))).isEmpty)
        #expect(model.importedPlan?.modelContext == nil)
        model.cancelImport()
        #expect(model.importedPlan == nil && model.selectedSources.isEmpty && model.duplicateSpotCount == 0)
    }

    @Test func createUsesOnlySelectionAndUserPlanMetadata() throws {
        let store = try store()
        let context = ModelContext(store)
        let draft = plan("Custom multi-work trip")
        draft.coverImageURL = "https://example.com/cover.jpg"
        let first = spot("a"), second = spot("b")
        first.isVisited = true
        first.isFavorite = true
        second.isVisited = true
        second.isFavorite = true
        draft.spots = [first, second]
        let result = try ImportedPlanSaveService().save(draft, selecting: [second, second], in: context)
        #expect(result.addedSpotCount == 1 && result.skippedDuplicateCount == 1)
        let reader = ModelContext(store)
        let saved = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(saved.id == draft.id && saved.animeTitle == "Custom multi-work trip")
        #expect(saved.destination == draft.destination && saved.note == draft.note && saved.date == draft.date)
        #expect(saved.coverImageURL == draft.coverImageURL && saved.status == .pending)
        let imported = try #require(saved.spots.first)
        #expect(imported.anitabiPointID == "b" && imported.sourceAnimeTitle == "Work 1")
        #expect(!imported.isVisited && !imported.isFavorite && imported.visitLogs.isEmpty)
        #expect(draft.modelContext == nil && first.modelContext == nil && second.modelContext == nil)
    }

    @Test(arguments: [false, true])
    func repeatedAndCrossWorkImportsPreserveExistingRecords(completed: Bool) throws {
        let store = try store()
        let context = ModelContext(store)
        let target = plan()
        target.status = completed ? .completed : .ongoing
        target.coverImageURL = "Original cover"
        let original = spot("a")
        original.name = "User renamed"
        original.latitude = 34
        original.isFavorite = true
        target.spots = [original]
        context.insert(target)
        try VisitLogSaveService().save(for: original, date: target.date, notes: "Keep log", in: context)
        let logID = try #require(original.visitLogs.first?.id)
        let result = try ImportedPlanSaveService().append([spot("a"), spot("a"), spot("a", work: 2), spot("b")], to: target, in: context)
        #expect(result.addedSpotCount == 2 && result.skippedDuplicateCount == 2)
        #expect(target.spots.count == 3 && target.animeTitle == "Tokyo trip" && target.coverImageURL == "Original cover")
        #expect(target.note == "Keep note" && target.status == (completed ? .completed : .ongoing))
        #expect(original.name == "User renamed" && original.latitude == 34 && original.isVisited && original.isFavorite)
        #expect(original.visitLogs.map(\.id) == [logID] && original.imageURL == "https://example.com/a.jpg")
        let repeated = try ImportedPlanSaveService().append([spot("a"), spot("b")], to: target, in: context)
        #expect(repeated.addedSpotCount == 0 && repeated.skippedDuplicateCount == 2 && target.spots.count == 3)
        #expect(target.spots.filter { $0.sourceAnimeTitle == "Work 2" }.count == 1)
        #expect(target.spots.filter { $0 !== original }.allSatisfy { !$0.isVisited && !$0.isFavorite && $0.visitLogs.isEmpty })
    }

    @Test func deduplicationIsPerPlanAndNeverGuessesLegacyIdentity() throws {
        let store = try store()
        let context = ModelContext(store)
        let first = plan("First"), second = plan("Second")
        let legacy = PilgrimageSpot(name: "Station", address: "Tokyo", latitude: 35.7, longitude: 139.7, isVisited: true)
        first.spots = [legacy]
        context.insert(first)
        context.insert(second)
        try context.save()
        try ImportedPlanSaveService().append([spot()], to: first, in: context)
        try ImportedPlanSaveService().append([spot()], to: second, in: context)
        #expect(first.spots.count == 2 && second.spots.count == 1)
        let firstImported = try #require(first.spots.first { $0.anitabiSourceKey != nil })
        let secondImported = try #require(second.spots.first)
        #expect(firstImported !== secondImported && firstImported.anitabiSourceKey == secondImported.anitabiSourceKey)
        #expect(legacy.anitabiSourceKey == nil && legacy.isVisited)
        firstImported.isVisited = true
        #expect(!secondImported.isVisited)
    }

    @Test(arguments: [false, true])
    func appendFailurePreservesSelectionGraphAndOtherEditsThenRetries(saveBeforeRetry: Bool) throws {
        let store = try store()
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let target = plan(), other = plan("Other")
        let original = spot("original")
        target.spots = [original]
        context.insert(target)
        context.insert(other)
        try VisitLogSaveService().save(for: original, date: target.date, notes: "Existing memory", in: context)
        other.note = "Unrelated pending change"
        let selection = [spot("new"), spot("new", work: 2)]
        let service = ImportedPlanSaveService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try service.append(selection, to: target, in: context) }
        #expect(target.spots.count == 1 && target.spots.first === original && original.visitLogs.count == 1)
        #expect(other.note == "Unrelated pending change" && selection.allSatisfy { $0.modelContext == nil })
        if saveBeforeRetry {
            try context.save()
            #expect(try ModelContext(store).fetchCount(FetchDescriptor<PilgrimageSpot>()) == 1)
        }
        let result = try ImportedPlanSaveService().append(selection, to: target, in: context)
        #expect(result.addedSpotCount == 2)
        let reader = ModelContext(store)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 3)
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 1)
        #expect(try reader.fetch(FetchDescriptor<PilgrimagePlan>()).contains { $0.note == "Unrelated pending change" })
    }

    @Test func saveRechecksNewDuplicatesAndRejectsEmptyOrInvalidSelection() throws {
        let store = try store()
        let context = ModelContext(store)
        let target = plan()
        context.insert(target)
        try context.save()
        let previewSelection = [spot("a"), spot("b")]
        try ImportedPlanSaveService().append([spot("a")], to: target, in: context)
        let result = try ImportedPlanSaveService().append(previewSelection, to: target, in: context)
        #expect(result.addedSpotCount == 1 && result.skippedDuplicateCount == 1)
        #expect(throws: PilgrimageImportError.self) { try ImportedPlanSaveService().append([], to: target, in: context) }
        #expect(throws: PilgrimageImportError.self) { try ImportedPlanSaveService().save(plan(), selecting: [], in: context) }
        let invalid = spot("bad")
        invalid.longitude = .infinity
        #expect(throws: PilgrimageImportError.self) { try ImportedPlanSaveService().append([invalid], to: target, in: context) }
        invalid.longitude = 139
        invalid.anitabiPointID = nil
        #expect(throws: PilgrimageImportError.self) { try ImportedPlanSaveService().append([invalid], to: target, in: context) }
        #expect(target.spots.count == 2)
    }

    @Test func deletingTargetDuringPreviewDoesNotCreateAReplacement() throws {
        let store = try store()
        let context = ModelContext(store)
        let target = plan()
        context.insert(target)
        try context.save()
        context.delete(target)
        #expect(throws: PilgrimageImportError.self) { try ImportedPlanSaveService().append([spot()], to: target, in: context) }
        try context.save()
        #expect(try ModelContext(store).fetchCount(FetchDescriptor<PilgrimagePlan>()) == 0)
        #expect(try ModelContext(store).fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
    }

    @Test func staleTargetDeletedInAnotherContextIsRejected() throws {
        let store = try store()
        let context = ModelContext(store)
        let target = plan()
        context.insert(target)
        try context.save()
        let other = ModelContext(store)
        let otherTarget = try #require(other.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        try PilgrimageDeleteService().delete(otherTarget, in: other)
        #expect(throws: PilgrimageImportError.self) {
            try ImportedPlanSaveService().append([spot()], to: target, in: context)
        }
        #expect(try ModelContext(store).fetchCount(FetchDescriptor<PilgrimagePlan>()) == 0)
        #expect(try ModelContext(store).fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
    }

    @Test func editingSpotPreservesSourceAndRenamedSpotStillDeduplicates() throws {
        let store = try store()
        let context = ModelContext(store)
        let target = plan(), imported = spot()
        target.spots = [imported]
        context.insert(target)
        try context.save()
        try SpotSaveService().update(imported, with: SpotDraft(name: "Renamed", address: "Changed",
            coordinate: SpotCoordinate(latitude: 0, longitude: 0), isFavorite: true, isVisited: true), in: context)
        #expect(imported.anitabiBangumiID == 1 && imported.anitabiPointID == "point" && imported.sourceAnimeTitle == "Work 1")
        let result = try ImportedPlanSaveService().append([spot()], to: target, in: context)
        #expect(result.addedSpotCount == 0 && imported.name == "Renamed" && imported.latitude == 0)
    }

    @Test func sourceAndCrossWorkRecordsSurviveDiskReopening() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Sources.store")
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(store)
        let draft = plan()
        try ImportedPlanSaveService().save(draft, selecting: [spot("same", work: 1), spot("same", work: 2)], in: context)
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reader = ModelContext(reopened)
        let saved = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(Set(saved.spots.compactMap(\.anitabiBangumiID)) == [1, 2])
        #expect(Set(saved.spots.compactMap(\.sourceAnimeTitle)) == ["Work 1", "Work 2"])
        let repeated = try ImportedPlanSaveService().append([spot("same", work: 1)], to: saved, in: reader)
        #expect(repeated.addedSpotCount == 0)
        try PilgrimageDeleteService().delete(saved, in: reader)
        #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
    }
}

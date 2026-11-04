import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct OngoingTests {
    private func container(url: URL? = nil) throws -> ModelContainer {
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let config = url.map { ModelConfiguration(schema: schema, url: $0) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: config)
    }

    private func plan(_ name: String = "Trip", date: Date = .now) -> PilgrimagePlan {
        let plan = PilgrimagePlan(animeTitle: name, destination: "Tokyo", date: date)
        plan.spots = [PilgrimageSpot(name: "Station", address: "Tokyo", latitude: 35.7, longitude: 139.7)]
        return plan
    }

    @Test func startStopResumePreservesProgressAndLogs() throws {
        let store = try container()
        let context = store.mainContext
        let trip = plan()
        context.insert(trip)
        let spot = try #require(trip.spots.first)
        try VisitLogSaveService().save(for: spot, date: .now, notes: "Memory", rating: 4, in: context)
        let logID = try #require(spot.visitLogs.first?.id)
        let model = OngoingViewModel()

        #expect(model.startPilgrimage(with: trip, in: context))
        #expect(trip.status == .ongoing && !trip.isCompleted)
        #expect(model.activePlanID == trip.id)
        model.stopPilgrimage()
        #expect(!model.isPilgrimageStarted && model.checkInSpot == nil)
        #expect(trip.status == .ongoing && spot.isVisited)
        #expect(spot.visitLogs.map(\.id) == [logID])
        #expect(model.startPilgrimage(with: trip, in: context))
        #expect(trip.status == .ongoing && !trip.isCompleted) // All visited is not auto-completion.
        #expect(try context.fetchCount(FetchDescriptor<VisitLog>()) == 1)
    }

    @Test func multiplePlansCanRemainOngoingAndSelectionPrefersOngoing() throws {
        let store = try container()
        let context = store.mainContext
        let earlier = plan("Pending", date: Date(timeIntervalSince1970: 0))
        let first = plan("First", date: Date(timeIntervalSince1970: 10))
        let second = plan("Second", date: Date(timeIntervalSince1970: 20))
        for trip in [earlier, first, second] { context.insert(trip) }
        let model = OngoingViewModel()
        #expect(OngoingViewModel.preferredPlan(from: [second, first, earlier]) === earlier)
        #expect(model.startPilgrimage(with: first, in: context))
        model.stopPilgrimage()
        #expect(model.startPilgrimage(with: second, in: context))
        #expect(first.status == .ongoing && second.status == .ongoing)
        #expect(model.activePlanID == second.id)
        #expect(OngoingViewModel.preferredPlan(from: [second, earlier, first]) === first)
        first.isCompleted = true
        #expect(OngoingViewModel.preferredPlan(from: [first, second, earlier]) === second)
        #expect(OngoingViewModel.preferredPlan(from: [first]) == nil)
    }

    @Test func completionHistoryAndReopeningKeepExistingVisitData() throws {
        let store = try container()
        let context = store.mainContext
        let trip = plan()
        context.insert(trip)
        let spot = try #require(trip.spots.first)
        try VisitLogSaveService().save(for: spot, date: .now, notes: "Keep me", rating: 3, in: context)
        let model = OngoingViewModel()
        #expect(model.startPilgrimage(with: trip, in: context))
        #expect(try context.fetchCount(FetchDescriptor<PilgrimagePlan>(predicate: #Predicate { $0.isCompleted })) == 0)
        #expect(model.completePilgrimage(trip, in: context))
        #expect(!model.isPilgrimageStarted && trip.status == .completed)
        #expect(try context.fetchCount(FetchDescriptor<PilgrimagePlan>(predicate: #Predicate { $0.isCompleted })) == 1)
        try PlanStatusSaveService().save(.pending, for: trip, in: context)
        #expect(!trip.isCompleted && !trip.hasStarted && trip.status == .pending)
        #expect(spot.isVisited && spot.visitLogs.count == 1)
        #expect(spot.visitLogs.first?.notes == "Keep me")
        #expect(try context.fetchCount(FetchDescriptor<PilgrimagePlan>(predicate: #Predicate { $0.isCompleted })) == 0)
        trip.hasStarted = true
        trip.isCompleted = true
        #expect(trip.status == .completed)
    }

    @Test func emptyAndCompletedPlansCannotStart() throws {
        let store = try container()
        let context = store.mainContext
        let empty = PilgrimagePlan(animeTitle: "Empty", destination: "Tokyo", date: .now)
        let completed = plan()
        completed.isCompleted = true
        context.insert(empty)
        context.insert(completed)
        try context.save()
        let model = OngoingViewModel()
        #expect(!model.startPilgrimage(with: nil, in: context))
        #expect(!model.startPilgrimage(with: empty, in: context))
        #expect(!model.startPilgrimage(with: completed, in: context))
        #expect(!model.isPilgrimageStarted && !empty.hasStarted && completed.isCompleted)
    }

    @Test func failedStartAndCompletionPreserveCurrentSessionAndOtherEdits() throws {
        enum Failure: Error { case simulated }
        let store = try container()
        let context = store.mainContext
        context.autosaveEnabled = false
        let trip = plan()
        let other = plan("Other")
        context.insert(trip)
        context.insert(other)
        try context.save()
        other.note = "Pending edit"
        var shouldFail = true
        let model = OngoingViewModel(statusSaver: PlanStatusSaveService(persist: {
            if shouldFail { throw Failure.simulated }
            try $0.save()
        }))
        #expect(!model.startPilgrimage(with: trip, in: context))
        #expect(!trip.hasStarted && !trip.isCompleted && !model.isPilgrimageStarted)
        #expect(model.errorMessage != nil && other.note == "Pending edit")
        shouldFail = false
        #expect(model.startPilgrimage(with: trip, in: context))
        #expect(model.errorMessage == nil)
        shouldFail = true
        other.note = "Another pending edit"
        #expect(!model.completePilgrimage(trip, in: context))
        #expect(trip.status == .ongoing && model.activePlanID == trip.id)
        #expect(other.note == "Another pending edit" && context.hasChanges)
        try context.save()
        let reader = ModelContext(store)
        let savedTrip = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.id == trip.id })
        #expect(savedTrip.status == .ongoing)
    }

    @Test func failedReopenRestoresCompletedState() throws {
        enum Failure: Error { case simulated }
        let store = try container()
        let context = store.mainContext
        let trip = plan()
        trip.status = .completed
        context.insert(trip)
        try context.save()
        let saver = PlanStatusSaveService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try saver.save(.pending, for: trip, in: context) }
        #expect(trip.isCompleted && trip.hasStarted && trip.status == .completed)
    }

    @Test func reopeningStoreKeepsOngoingButOpensReady() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Trip.store")
        func write() throws -> UUID {
            let store = try container(url: url)
            let context = ModelContext(store)
            let trip = plan()
            trip.spots[0].isVisited = true
            context.insert(trip)
            let model = OngoingViewModel()
            #expect(model.startPilgrimage(with: trip, in: context))
            model.stopPilgrimage()
            return trip.id
        }
        let id = try write()
        let reopened = try container(url: url)
        let reader = ModelContext(reopened)
        let trip = try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        #expect(trip.id == id && trip.status == .ongoing && trip.spots[0].isVisited)
        #expect(!OngoingViewModel().isPilgrimageStarted)
        #expect(OngoingViewModel.preferredPlan(from: [trip]) === trip)
    }

    @Test func deletingStoppedPlanStillCascadesItsSpots() throws {
        let store = try container()
        let context = store.mainContext
        let trip = plan()
        context.insert(trip)
        let model = OngoingViewModel()
        #expect(model.startPilgrimage(with: trip, in: context))
        model.stopPilgrimage()
        context.delete(trip)
        try context.save()
        let reader = ModelContext(store)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == 0)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
    }
}

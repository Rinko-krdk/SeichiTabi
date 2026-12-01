import Foundation
import Testing
@testable import SeichiTabi

@MainActor
struct RoutePlanningViewModelTests {
    private typealias Leg = WalkingTravelTime.Leg
    private typealias Estimates = [Leg: RoutePlanningProblem.TravelTime]

    @Test func fixedSampleShowsWaitingThenReplansUsingExistingEstimates() async throws {
        let start = SpotCoordinate(latitude: 35, longitude: 139)
        let shrine = SpotCoordinate(latitude: 35.1, longitude: 139)
        let park = SpotCoordinate(latitude: 35.2, longitude: 139)
        let finish = SpotCoordinate(latitude: 35.3, longitude: 139)
        var required = RoutePlanningDraft.Candidate(name: "Shrine", coordinate: shrine)
        required.isRequired = true
        required.hasVisitWindow = true
        required.visitHours = .init(opensAt: 565, closesAt: 590)
        var optional = RoutePlanningDraft.Candidate(name: "Park", coordinate: park)
        optional.priority = .low
        optional.durationText = "10"
        optional.hasVisitWindow = true
        optional.visitHours = .init(opensAt: 540, closesAt: 575)
        var draft = walkingDraft()
        draft.candidates = [required, optional]

        let minutes = [
            start: [shrine: 10, park: 18, finish: 20],
            shrine: [park: 8, finish: 12],
            park: [shrine: 20, finish: 10]
        ]
        let model = RoutePlanningViewModel()
        var requests = 0
        let estimate: RoutePlanningViewModel.Estimate = { legs in
            requests += 1
            #expect(legs.count == 7)
            #expect(Set(legs).count == 7)
            return Dictionary(uniqueKeysWithValues: try legs.map { leg in
                (leg, .minutes(try #require(minutes[leg.from]?[leg.to])))
            })
        }

        let initialTask = try #require(model.generate(draft, estimate: estimate))
        if case .estimating(let completed, let total) = model.phase {
            #expect(completed == 0)
            #expect(total == 7)
        } else {
            Issue.record("Expected estimation to start immediately")
        }
        await initialTask.value

        let initial = try #require(model.result)
        #expect(initial.itinerary.visits.map(\.stopID) == [required.id.uuidString])
        #expect(initial.itinerary.waitingMinutes == 15)
        #expect(initial.itinerary.endArrival == 592)
        #expect(requests == 1)

        draft.candidates[1].hasVisitWindow = false
        model.draftDidChange(draft)
        #expect(model.isResultStale)
        #expect(model.result?.id == initial.id)
        let reviseTask = try #require(model.generate(draft, estimate: estimate))
        await reviseTask.value

        let revised = try #require(model.result)
        #expect(revised.id != initial.id)
        #expect(revised.itinerary.visits.map(\.stopID) == [required.id.uuidString, optional.id.uuidString])
        #expect(revised.itinerary.endArrival == 608)
        #expect(!model.isResultStale)
        #expect(requests == 1)

        draft.hours.closesAt = 591
        model.draftDidChange(draft)
        let impossibleTask = try #require(model.generate(draft, estimate: estimate))
        await impossibleTask.value
        if case .infeasible = model.phase {} else {
            Issue.record("Expected the earlier deadline to rule out all routes")
        }
        #expect(model.result?.id == revised.id)
        #expect(model.isResultStale)
        #expect(requests == 1)
    }

    @Test func missingEstimateCanBeRetriedAndUnreachableMeansNoFeasibleRoute() async throws {
        let model = RoutePlanningViewModel()
        let draft = walkingDraft()
        var requests = 0
        let estimate: RoutePlanningViewModel.Estimate = { legs in
            requests += 1
            let leg = try #require(legs.first)
            if requests == 1 { return [:] }
            return [leg: requests == 2 ? .unreachable : .minutes(20)]
        }

        let firstTask = try #require(model.generate(draft, estimate: estimate))
        await firstTask.value
        if case .missingEstimates(let legs) = model.phase {
            #expect(legs.map(\.fromName) == ["Start"])
            #expect(legs.map(\.toName) == ["Finish"])
        } else {
            Issue.record("Expected the failed estimate to be retryable")
        }
        #expect(model.result == nil)

        let retryTask = try #require(model.generate(draft, estimate: estimate))
        await retryTask.value
        if case .infeasible = model.phase {} else {
            Issue.record("Expected a known unreachable leg to rule out the route")
        }
        #expect(model.result == nil)
        #expect(requests == 2)

        let freshTask = try #require(model.generate(draft, estimate: estimate))
        await freshTask.value
        #expect(model.result?.itinerary.endArrival == 560)
        #expect(requests == 3)
    }

    @Test func retryOnlyRequestsMissingLegsAfterPartialAndFailedBatches() async throws {
        let model = RoutePlanningViewModel()
        var draft = walkingDraft()
        draft.candidates = [.init(name: "Shrine", coordinate: .init(latitude: 35.1, longitude: 139))]
        var requests: [[Leg]] = []
        let estimate: RoutePlanningViewModel.Estimate = { legs in
            requests.append(legs)
            if requests.count == 1 { return [try #require(legs.first): .minutes(10)] }
            if requests.count == 2 { throw WalkingTravelTime.Failure.serviceUnavailable }
            return Dictionary(uniqueKeysWithValues: legs.map { ($0, .minutes(10)) })
        }

        let firstTask = try #require(model.generate(draft, estimate: estimate))
        await firstTask.value
        if case .missingEstimates(let legs) = model.phase {
            #expect(legs.count == 2)
        } else {
            Issue.record("Expected the unreturned legs to remain missing")
        }
        #expect(requests.map(\.count) == [3])

        let retryTask = try #require(model.generate(draft, estimate: estimate))
        await retryTask.value
        if case .missingEstimates(let legs) = model.phase {
            #expect(legs.count == 2)
        } else {
            Issue.record("Expected only unresolved legs to remain missing after a failed request")
        }
        #expect(requests.map(\.count) == [3, 2])

        let recoveredTask = try #require(model.generate(draft, estimate: estimate))
        await recoveredTask.value
        try #require(requests.map(\.count) == [3, 2, 2])
        #expect(requests[1] == requests[2])
        let first = try #require(requests[0].first)
        #expect(!requests[2].contains(first))
        #expect(model.result?.itinerary.endArrival == 575)
    }

    @Test func unconfiguredServiceHasDedicatedPhase() async throws {
        let model = RoutePlanningViewModel()
        let task = try #require(model.generate(walkingDraft()) { _ in
            throw WalkingTravelTime.Failure.configurationUnavailable
        })
        await task.value
        if case .configurationUnavailable = model.phase {} else {
            Issue.record("Expected an unavailable service configuration to have a dedicated phase")
        }
        #expect(model.result == nil)
    }

    @Test func cancelledEstimateCannotOverwriteNewResultOrCache() async throws {
        let model = RoutePlanningViewModel()
        var draft = walkingDraft()
        let (started, signal) = AsyncStream<Void>.makeStream()
        var delayed: CheckedContinuation<Estimates, Never>?
        var oldLeg: Leg?
        defer { delayed?.resume(returning: [:]) }
        let oldTask = try #require(model.generate(draft) { legs in
            oldLeg = legs.first
            return await withCheckedContinuation {
                delayed = $0
                signal.finish()
            }
        })
        var startIterator = started.makeAsyncIterator()
        _ = await startIterator.next()
        #expect(model.isGenerating)
        #expect(model.generate(draft) { _ in [:] } == nil)

        model.cancelGeneration()
        #expect(!model.isGenerating)
        draft.hours.opensAt = 550
        model.draftDidChange(draft)
        var newRequests = 0
        let estimate: RoutePlanningViewModel.Estimate = { legs in
            newRequests += 1
            return Dictionary(uniqueKeysWithValues: legs.map { ($0, .minutes(10)) })
        }
        let newTask = try #require(model.generate(draft, estimate: estimate))
        await newTask.value

        let newResult = try #require(model.result)
        #expect(newResult.itinerary.endArrival == 560)
        let leg = try #require(oldLeg)
        try #require(delayed).resume(returning: [leg: .minutes(30)])
        delayed = nil
        await oldTask.value

        #expect(model.result?.id == newResult.id)
        #expect(!model.isResultStale)
        draft.hours.opensAt = 551
        model.draftDidChange(draft)
        let retryTask = try #require(model.generate(draft, estimate: estimate))
        await retryTask.value
        #expect(model.result?.itinerary.endArrival == 561)
        #expect(newRequests == 1)
    }

    @Test func identicalCoordinatesDoNotRequireAnEstimate() async throws {
        let model = RoutePlanningViewModel()
        var draft = walkingDraft()
        draft.finish = .init(choice: .custom, name: "Finish", latitude: draft.start.latitude,
                             longitude: draft.start.longitude)
        let task = try #require(model.generate(draft) { _ in
            Issue.record("Identical coordinates should not request a walking estimate")
            return [:]
        })
        await task.value
        #expect(model.result?.itinerary.travelMinutes == 0)
        #expect(model.result?.itinerary.endArrival == 540)
    }

    @Test func sameCoordinateStopsShareEstimatesAndRemainSeparateVisits() async throws {
        let model = RoutePlanningViewModel()
        var draft = walkingDraft()
        let sharedLocation = SpotCoordinate(latitude: 35.1, longitude: 139)
        draft.candidates = [
            .init(name: "Shrine", coordinate: sharedLocation),
            .init(name: "Garden", coordinate: sharedLocation)
        ]
        let task = try #require(model.generate(draft) { legs in
            #expect(legs.count == 3)
            #expect(Set(legs).count == 3)
            return Dictionary(uniqueKeysWithValues: legs.map { ($0, .minutes(10)) })
        })
        await task.value
        #expect(model.result?.itinerary.visits.count == 2)
        #expect(model.result?.itinerary.travelMinutes == 20)
        #expect(model.result?.itinerary.endArrival == 590)
    }

    private func walkingDraft() -> RoutePlanningDraft {
        var draft = RoutePlanningDraft(tripDate: Date(), candidates: [], deviceTimeZone: .gmt)
        draft.hours = .init(opensAt: 540, closesAt: 610)
        draft.start = .init(choice: .custom, name: "Start", latitude: "35", longitude: "139")
        draft.finish = .init(choice: .custom, name: "Finish", latitude: "35.3", longitude: "139")
        return draft
    }
}

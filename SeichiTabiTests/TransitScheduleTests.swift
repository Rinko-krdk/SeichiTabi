import Foundation
import Testing
@testable import SeichiTabi

private actor TransitFixture: TransitCostProvider {
    enum Mode { case normal, temporary, unavailable, unvalidated, unreliable, blocked, throttled }
    nonisolated let providerID = "fixture"
    nonisolated let allowsDepartureSampling = true
    let mode: Mode
    var blocked: Bool
    private(set) var queries: [TransitRouting.Query] = []
    private var waiters: [(Int,CheckedContinuation<Void,Never>)] = []
    init(_ mode: Mode) { self.mode = mode; blocked = mode == .blocked }
    func wait(_ count: Int) async {
        if queries.count >= count { return }
        await withCheckedContinuation { waiters.append((count,$0)) }
    }
    func unblock() { blocked = false }
    func estimate(_ query: TransitRouting.Query) async throws -> TransitRouting.Reply {
        queries.append(query)
        let ready = waiters.filter { $0.0 <= queries.count }; waiters.removeAll { $0.0 <= queries.count }
        for entry in ready { entry.1.resume() }
        while blocked { try await Task.sleep(for:.milliseconds(1)) }
        switch mode {
        case .temporary: return .init(state:.temporaryFailure(.network))
        case .throttled: return .init(state:.temporaryFailure(.rateLimited))
        case .unavailable: return .init(state:.unavailable(.noService))
        default:
            let date = query.timing.date
            return .init(state:.known(.init(query:query,departure:date,arrival:date.addingTimeInterval(600),travelSeconds:600,
                providerID:providerID,source:mode == .unvalidated || mode == .unreliable ? .provider : .simulated,
                reliability:mode == .unvalidated ? .unvalidated : mode == .unreliable ? .unreliable : .simulated,observedAt:date)))
        }
    }
}

private struct JourneyWalkingFixture: WalkingRoutingProvider {
    func matrix(_ legs: [WalkingRouting.Leg]) async throws -> WalkingRouting.MatrixReply {
        .init(states:Dictionary(uniqueKeysWithValues:Set(legs).map { edge in
            (edge,WalkingRouting.State.known(.init(seconds:edge.from == edge.to ? 0 : 120,metres:edge.from == edge.to ? 0 : 100)))
        }))
    }
    func geometry(_ leg: WalkingRouting.Leg) async throws -> WalkingRouting.GeometryReply {
        .init(geometry:.init(leg:leg,cost:.init(seconds:leg.from == leg.to ? 0 : 120,metres:leg.from == leg.to ? 0 : 100),
                            coordinates:[leg.from,leg.to]),failure:nil)
    }
}

@MainActor
struct TransitScheduleTests {
    static let anchor = ISO8601DateFormatter().date(from:"2026-12-05T00:00:00+09:00")!
    static let session = UUID()
    static func point(_ i: Int) -> SpotCoordinate { .init(latitude:35+Double(i)*0.001,longitude:139) }
    static func edge(_ a: Int,_ b: Int) -> TransitRouting.Leg { .init(origin:point(a),destination:point(b)) }
    static func input(duration: Int = 9, count: Int = 2, close: Int? = nil, deadline: Int = 300) -> GlobalScheduleEvaluator.Input {
        .init(sessionID:session,referenceDate:anchor,timeZoneIdentifier:"Asia/Tokyo",
            spots:(1...count).map { index in
                .init(stop:.init(id:String(index),window:index == 2 ? close.map { .init(opensAt:0,closesAt:$0) } : nil,
                                duration:index == 1 ? duration : 5,isRequired:true),coordinate:point(index))
            },clusters:(1...count).map { .init(id:"c\($0)",spotIDs:[String($0)]) },
            start:.init(id:"start",coordinate:point(1)),end:.init(id:"end",coordinate:point(count)),
            departure:0,deadline:deadline,walking:[:],bufferMinutes:0)
    }
    static func provider(lastOnly: Bool = false) -> SimulatedTransitProvider {
        .init(services:[
            edge(1,2):(lastOnly ? [10] : [10,70,130]).map { .init(departure:anchor.addingTimeInterval(Double($0)*60),rideSeconds:1200) },
            edge(2,3):[40,120,200].map { .init(departure:anchor.addingTimeInterval(Double($0)*60),rideSeconds:600) },
            edge(2,1):[20].map { .init(departure:anchor.addingTimeInterval(Double($0)*60),rideSeconds:300) }
        ])
    }
    static func broker(_ provider: any TransitCostProvider) -> TransitCostBroker {
        .init(provider:provider,minimumInterval:0,retries:0)
    }

    @Test func lowFrequencyMissAndVisitExtensionPropagateWithoutInventingBoardingTimes() async throws {
        let before = try await TransitSchedulePipeline.evaluate(Self.input(duration:9),broker:Self.broker(Self.provider()))
        let extended = try await TransitSchedulePipeline.evaluate(Self.input(duration:10),broker:Self.broker(Self.provider()))
        let missed = try await TransitSchedulePipeline.evaluate(Self.input(duration:11),broker:Self.broker(Self.provider()))
        #expect(before.evaluation.finish == 35 && extended.evaluation.finish == 35)
        #expect(missed.evaluation.finish == 95)
        #expect(before.evaluation.status == .simulated && missed.evaluation.status == .simulated)
        #expect(before.evaluation.transitMinutes == 21 && extended.evaluation.transitMinutes == 20)
        #expect(before.estimates.keys.first?.timing == .depart(Self.anchor.addingTimeInterval(9*60)))
        #expect(missed.evaluation.clusters.last?.visits.first?.arrival == 90)
    }

    @Test func buffersDeadlinesWindowsAndLastServiceAreGlobalConstraints() async throws {
        var buffered = Self.input()
        buffered.bufferMinutes = 2
        let output = try await TransitSchedulePipeline.evaluate(buffered,broker:Self.broker(Self.provider()))
        #expect(output.evaluation.finish == 95 && output.evaluation.bufferMinutes == 2)
        let window = try await TransitSchedulePipeline.evaluate(Self.input(duration:11,close:50),broker:Self.broker(Self.provider()))
        #expect(window.evaluation.status == .conflicts && window.evaluation.issues.contains { $0.contains("time window") })
        let late = try await TransitSchedulePipeline.evaluate(Self.input(duration:11,deadline:80),broker:Self.broker(Self.provider()))
        #expect(late.evaluation.issues.contains("overall deadline"))
        let last = try await TransitSchedulePipeline.evaluate(Self.input(duration:11),broker:Self.broker(Self.provider(lastOnly:true)))
        #expect(!last.evaluation.isComplete && last.evaluation.finish == nil)
        #expect(last.evaluation.segments.last?.state == .unavailable(.noService))
        #expect(last.evaluation.clusters.last?.visits.isEmpty == true)
    }

    @Test func explicitWalkingAndTransitEndpointsAreIncludedInDailyDeadline() async throws {
        let basic = Self.input()
        let walking = GlobalScheduleEvaluator.Input(sessionID:basic.sessionID,referenceDate:basic.referenceDate,
            timeZoneIdentifier:basic.timeZoneIdentifier,spots:basic.spots,clusters:basic.clusters,
            start:.init(id:"hotel",coordinate:Self.point(0)),end:.init(id:"finish",coordinate:Self.point(3)),
            departure:0,deadline:300,walking:[
                .init(from:Self.point(0),to:Self.point(1)):.known(.init(seconds:120,metres:100)),
                .init(from:Self.point(2),to:Self.point(3)):.known(.init(seconds:180,metres:200))],bufferMinutes:0)
        let output = try await TransitSchedulePipeline.evaluate(walking,broker:Self.broker(Self.provider()))
        #expect(output.evaluation.finish == 98 && output.evaluation.walkingMinutes == 5)
        #expect(output.evaluation.segments.first?.originID == "hotel")
        #expect(output.evaluation.segments.last?.destinationID == "finish")
        var transitInput = walking
        transitInput.startConnection = .transit; transitInput.endConnection = .transit
        var services = Self.provider().services
        services[Self.edge(0,1)] = [.init(departure:Self.anchor.addingTimeInterval(5*60),rideSeconds:120)]
        let connected = try await TransitSchedulePipeline.evaluate(transitInput,broker:Self.broker(SimulatedTransitProvider(services:services)))
        #expect(connected.logicalQueries == 3 && connected.evaluation.finish == 130)
    }

    @Test func walkingFailureAndChangedGeometryRemainExplicit() async throws {
        let basic = Self.input()
        let edge = WalkingRouting.Leg(from:Self.point(0),to:Self.point(1))
        var request = GlobalScheduleEvaluator.Input(sessionID:basic.sessionID,referenceDate:basic.referenceDate,
            timeZoneIdentifier:basic.timeZoneIdentifier,spots:basic.spots,clusters:basic.clusters,
            start:.init(id:"hotel",coordinate:Self.point(0)),end:basic.end,departure:0,deadline:300,
            walking:[edge:.temporaryFailure(.network)],bufferMinutes:0)
        let failed = try GlobalScheduleEvaluator.evaluate(request,estimates:[:])
        #expect(failed.status == .partial && failed.finish == nil)
        #expect(failed.segments.first?.walkingState == .temporaryFailure(.network))
        request = .init(sessionID:basic.sessionID,referenceDate:basic.referenceDate,timeZoneIdentifier:basic.timeZoneIdentifier,
            spots:basic.spots,clusters:basic.clusters,start:request.start,end:basic.end,departure:0,deadline:300,
            walking:[edge:.known(.init(seconds:60,metres:100))],bufferMinutes:0,changedGeometry:[edge])
        let changed = try await TransitSchedulePipeline.evaluate(request,broker:Self.broker(Self.provider()))
        #expect(changed.evaluation.status == .partial && changed.evaluation.isComplete)
        #expect(changed.evaluation.notes.contains { $0.contains("walking cost requires refresh") })
    }

    @Test func exactDirectionAndArriveByQueriesRemainDistinct() async throws {
        let provider = Self.provider()
        let forward = try await provider.estimate(.init(leg:Self.edge(1,2),timing:.depart(Self.anchor.addingTimeInterval(5*60))))
        let reverse = try await provider.estimate(.init(leg:Self.edge(2,1),timing:.depart(Self.anchor.addingTimeInterval(5*60))))
        let arrive = try await provider.estimate(.init(leg:Self.edge(1,2),timing:.arrive(Self.anchor.addingTimeInterval(35*60))))
        #expect(forward.state.estimate?.arrival == Self.anchor.addingTimeInterval(30*60))
        #expect(reverse.state.estimate?.arrival == Self.anchor.addingTimeInterval(25*60))
        #expect(arrive.state.estimate?.departure == Self.anchor.addingTimeInterval(10*60))
        #expect(arrive.state.estimate?.source == .simulated)
    }

    @Test func manualOverridesAvoidProviderAndRequireReconfirmationAfterTimeChange() async throws {
        let fixture = TransitFixture(.unavailable)
        var input = Self.input()
        input.manualCosts[Self.edge(1,2)] = .init(seconds:600,confirmedTiming:.depart(input.date(9)),confirmedAt:Self.anchor)
        let manual = try await TransitSchedulePipeline.evaluate(input,broker:Self.broker(fixture))
        #expect(manual.evaluation.finish == 24 && manual.evaluation.status == .validatedWithManualCosts)
        #expect(manual.logicalQueries == 0)
        #expect(await fixture.queries.isEmpty)
        var changed = Self.input(duration:10)
        changed.manualCosts = input.manualCosts
        let stale = try await TransitSchedulePipeline.evaluate(changed,broker:Self.broker(fixture))
        #expect(stale.evaluation.finish == 25 && stale.evaluation.status == .partial)
        #expect(stale.evaluation.notes.contains { $0.contains("reconfirmation") })
    }

    @Test func failuresAndUnvalidatedCoverageNeverBecomeZeroOrVerifiedCosts() async throws {
        for mode in [TransitFixture.Mode.temporary,.unavailable,.unvalidated,.unreliable] {
            let output = try await TransitSchedulePipeline.evaluate(Self.input(),broker:Self.broker(TransitFixture(mode)))
            #expect(output.evaluation.status != .validated)
            if mode == .unvalidated { #expect(output.evaluation.isComplete && output.evaluation.finish == 24) }
            else { #expect(output.evaluation.finish == nil) }
        }
        let untouched = try GlobalScheduleEvaluator.evaluate(Self.input(),estimates:[:])
        #expect(untouched.status == .partial && untouched.nextQuery != nil && untouched.finish == nil)
    }

    @Test func downstreamQueriesUseUpdatedTimesAndUnchangedPrefixCanBeReused() async throws {
        let broker = Self.broker(Self.provider())
        let first = try await TransitSchedulePipeline.evaluate(Self.input(count:3),broker:broker)
        let extended = try await TransitSchedulePipeline.evaluate(Self.input(duration:10,count:3),broker:broker,reusing:first)
        #expect(extended.reusedQueries == 1 && extended.logicalQueries == 1)
        #expect(extended.evaluation.finish == first.evaluation.finish)
        let delayed = try await TransitSchedulePipeline.evaluate(Self.input(duration:11,count:3),broker:broker,reusing:first)
        #expect(delayed.reusedQueries == 0 && delayed.logicalQueries == 2)
        #expect(delayed.estimates.keys.contains { $0.leg == Self.edge(2,3) && $0.timing == .depart(Self.anchor.addingTimeInterval(95*60)) })
        #expect(delayed.evaluation.finish == 135)
    }

    @Test func queryBudgetPrioritisesRequiredConnectionsAndBoundsSampling() async throws {
        var settings = TransitSchedulePipeline.Settings()
        settings.maximumQueries = 1
        let partial = try await TransitSchedulePipeline.evaluate(Self.input(count:3),broker:Self.broker(Self.provider()),settings:settings)
        #expect(partial.logicalQueries == 1 && partial.budgetExhausted)
        #expect(partial.evaluation.finish == nil && partial.evaluation.status == .partial)
        #expect(partial.evaluation.segments.last?.state == .missing(.budgetExhausted))
        settings.maximumQueries = 3
        settings.sensitiveLegs = [Self.edge(1,2)]
        let samples = try await TransitSchedulePipeline.evaluate(Self.input(duration:10),broker:Self.broker(Self.provider()),settings:settings)
        #expect(samples.logicalQueries == 3 && samples.samples.first?.samples.count == 2)
        #expect(samples.samples.first?.observedArrivalSpreadSeconds == 3600)
        #expect(samples.evaluation.finish == 35) // Never replace actual departure with an earlier diagnostic.
        settings.maximumQueries = 2
        let necessary = try await TransitSchedulePipeline.evaluate(Self.input(count:3),broker:Self.broker(Self.provider()),settings:settings)
        #expect(necessary.evaluation.isComplete && necessary.logicalQueries == 2 && necessary.budgetExhausted)
    }

    @Test func locksAndFixedMembershipArePreservedDuringOrdinaryRecalculation() async throws {
        let basic = Self.input()
        var clusters = basic.clusters
        clusters[0].locked = true
        let input = GlobalScheduleEvaluator.Input(sessionID:basic.sessionID,referenceDate:basic.referenceDate,
            timeZoneIdentifier:basic.timeZoneIdentifier,spots:basic.spots,clusters:clusters,start:basic.start,end:basic.end,
            departure:basic.departure,deadline:basic.deadline,walking:basic.walking,bufferMinutes:0)
        let broker = Self.broker(Self.provider())
        let first = try await TransitSchedulePipeline.evaluate(input,broker:broker)
        let repeated = try await TransitSchedulePipeline.evaluate(input,broker:broker,reusing:first)
        #expect(repeated.input.clusters == clusters && repeated.reusedQueries == 1)
        let changed = GlobalScheduleEvaluator.Input(sessionID:basic.sessionID,referenceDate:basic.referenceDate,
            timeZoneIdentifier:basic.timeZoneIdentifier,spots:basic.spots,clusters:clusters.reversed(),start:basic.start,end:basic.end,
            departure:basic.departure,deadline:basic.deadline,walking:basic.walking,bufferMinutes:0)
        let rejected = try await TransitSchedulePipeline.evaluate(changed,broker:Self.broker(Self.provider()),reusing:first)
        #expect(rejected.evaluation.status == .conflicts)
        #expect(rejected.evaluation.issues.contains { $0.contains("locked arrangement changed") })
        #expect(rejected.input.clusters == changed.clusters) // Keep manual edit for review, never silently overwrite it.
    }

    @Test func brokerDedupCancellationTimeoutRetryAndThrottlingAreBounded() async throws {
        let fixture = TransitFixture(.blocked)
        let broker = Self.broker(fixture)
        let query = TransitRouting.Query(leg:Self.edge(1,2),timing:.depart(Self.anchor))
        let first = Task { try await broker.estimate(query) }
        await fixture.wait(1)
        let second = Task { try await broker.estimate(query) }
        while await broker.subscriberCount < 2 { await Task.yield() }
        first.cancel()
        do { _ = try await first.value; Issue.record("Expected cancellation") } catch is CancellationError {} catch { throw error }
        await fixture.unblock()
        let reply = try await second.value
        #expect(reply.state.estimate != nil)
        #expect(await fixture.queries.count == 1)
        let timeout = TransitCostBroker(provider:TransitFixture(.blocked),minimumInterval:0,timeout:0.01,retries:1)
        let expired = try await timeout.estimate(query)
        #expect(expired.state == .temporaryFailure(.timeout) && expired.attempts == 2)
        let throttleFixture = TransitFixture(.throttled)
        let throttled = Self.broker(throttleFixture)
        let limited = try await throttled.estimate(query)
        let again = try await throttled.estimate(.init(leg:Self.edge(2,1),timing:query.timing))
        #expect(limited.attempts == 1 && again.attempts == 0)
        #expect(await throttleFixture.queries.count == 1)
    }

    @Test func firstGenerationIntegratesM2AndExplicitReoptimisationRetainsLockedClusters() async throws {
        let basic = Self.input()
        var request = WalkingClusterPipeline.Request(spots:basic.spots,start:basic.start,end:basic.end,
            departure:basic.departure,deadline:basic.deadline,transfer:{ _,_,_ in (5,0) })
        request.settings.maximumLeg = 1
        let broker = Self.broker(Self.provider())
        let generated = try await HierarchicalJourneyPlanner.generate(request,referenceDate:Self.anchor,timeZoneIdentifier:"Asia/Tokyo",
            walkingProvider:JourneyWalkingFixture(),broker:broker,bufferMinutes:0)
        #expect(generated.schedule.evaluation.finish == 35)
        #expect(generated.schedule.input.clusters.map(\.spotIDs) == [["1"],["2"]])
        var clusters = generated.schedule.input.clusters
        clusters[0].locked = true
        let lockedInput = GlobalScheduleEvaluator.Input(sessionID:generated.schedule.input.sessionID,referenceDate:Self.anchor,
            timeZoneIdentifier:"Asia/Tokyo",spots:basic.spots,clusters:clusters,start:basic.start,end:basic.end,
            departure:0,deadline:300,walking:generated.walking.states,bufferMinutes:0)
        let locked = try await TransitSchedulePipeline.evaluate(lockedInput,broker:broker)
        request.settings.maximumLeg = 30; request.settings.transferPenalty = 100
        let preview = try await HierarchicalJourneyPlanner.generate(request,referenceDate:Self.anchor,timeZoneIdentifier:"Asia/Tokyo",
            walkingProvider:JourneyWalkingFixture(),broker:broker,bufferMinutes:0,reoptimising:locked)
        #expect(!preview.reoptimisationAccepted)
        #expect(preview.schedule.input.clusters == clusters)
        #expect(preview.schedule.evaluation.finish == 35)
    }

    @Test func openingWaitAndExplicitOptionalOmissionArePreserved() throws {
        let basic = Self.input()
        let optional = WalkingRouting.Spot(stop:.init(id:"2",duration:5,isRequired:false),coordinate:Self.point(2))
        let input = GlobalScheduleEvaluator.Input(sessionID:basic.sessionID,referenceDate:Self.anchor,timeZoneIdentifier:"Asia/Tokyo",
            spots:[basic.spots[0],optional],clusters:[.init(id:"one",spotIDs:["1"])],start:basic.start,
            end:.init(id:"end",coordinate:Self.point(1)),departure:0,deadline:300,walking:[:])
        let omitted = try GlobalScheduleEvaluator.evaluate(input,estimates:[:])
        #expect(omitted.omittedOptionalIDs == ["2"] && omitted.finish == 9)
        let opens = WalkingRouting.Spot(stop:.init(id:"1",window:.init(opensAt:20,closesAt:40),duration:5,isRequired:true),coordinate:Self.point(1))
        let waiting = GlobalScheduleEvaluator.Input(sessionID:basic.sessionID,referenceDate:Self.anchor,timeZoneIdentifier:"Asia/Tokyo",
            spots:[opens],clusters:[.init(id:"one",spotIDs:["1"])],start:basic.start,end:input.end,departure:0,deadline:300,walking:[:])
        let result = try GlobalScheduleEvaluator.evaluate(waiting,estimates:[:])
        #expect(result.finish == 25 && result.waitingMinutes == 20 && result.visitingMinutes == 5)
    }

    @Test func staleScheduleGenerationCannotReturnAsCurrentResult() async throws {
        let fixture = TransitFixture(.blocked)
        let coordinator = TransitScheduleCoordinator(), input = Self.input()
        let old = Task { try await coordinator.evaluate(input,broker:Self.broker(fixture)) }
        await fixture.wait(1)
        let current = try await coordinator.evaluate(input,broker:Self.broker(Self.provider()))
        #expect(current.evaluation.finish == 35)
        do { _ = try await old.value; Issue.record("Expected stale generation cancellation") } catch is CancellationError {} catch { throw error }
    }
}

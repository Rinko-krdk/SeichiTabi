import Foundation
import Testing
@testable import SeichiTabi

private actor RoutingHTTPFixture {
    enum Mode: Sendable { case normal, partial, unreachable, forwardOnly, timeout, retry, limited, geometryMismatch, geometryFailure }
    let mode: Mode
    var blocked: Bool
    private(set) var calls = 0
    private(set) var active = 0
    private(set) var peakActive = 0
    private var notifications: [(Int, CheckedContinuation<Void, Never>)] = []
    init(_ mode: Mode = .normal, blocked: Bool = false) { self.mode = mode; self.blocked = blocked }
    func unblock() { blocked = false }
    func waitForCalls(_ count: Int) async {
        if calls >= count { return }
        await withCheckedContinuation { notifications.append((count, $0)) }
    }
    func respond(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        calls += 1; active += 1; peakActive = max(peakActive, active)
        defer { active -= 1 }
        let ready = notifications.filter { $0.0 <= calls }
        notifications.removeAll { $0.0 <= calls }
        for entry in ready { entry.1.resume() }
        while blocked { try await Task.sleep(for: .milliseconds(1)) }
        if mode == .timeout { throw URLError(.timedOut) }
        let url = request.url!
        if mode == .limited || (mode == .retry && calls == 1) {
            return (Data(), HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After":mode == .limited ? "60" : "0"])!)
        }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "json" }!.value!
        let payload = try JSONSerialization.jsonObject(with: Data(query.utf8)) as! [String: Any]
        let object: [String: Any]
        if let sources = payload["sources"] as? [[String:Double]], let targets = payload["targets"] as? [[String:Double]] {
            object = ["units":"kilometers", "sources_to_targets": sources.enumerated().map { i,a in
                targets.enumerated().compactMap { j,b -> [String: Any]? in
                    if mode == .partial && j == 0 { return nil }
                    return ["from_index":i, "to_index":j,
                            "time": mode == .unreachable || (mode == .forwardOnly && a["lat"]! > b["lat"]!) ? NSNull() : NSNumber(value: Self.seconds(a,b)), "distance":0.12]
                }
            }]
        } else {
            if mode == .geometryFailure {
                return (Data(), HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!)
            }
            let locations = payload["locations"] as! [[String:Double]]
            object = ["trip":["status":0,"units":"kilometers", "legs":[[
                "summary":["time":mode == .geometryMismatch ? 600 : Self.seconds(locations[0],locations[1]),"length":0.12],
                "shape":Self.encode(locations)
            ]]]]
        }
        return (try JSONSerialization.data(withJSONObject: object), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    nonisolated static func seconds(_ a: [String:Double], _ b: [String:Double]) -> Double {
        a == b ? 0 : (a["lat"]! < b["lat"]! ? 60 : 130)
    }
    nonisolated static func encode(_ points: [[String:Double]]) -> String {
        var result = "", previous = [0,0]
        for point in points {
            for (i,key) in ["lat","lon"].enumerated() {
                let next = Int((point[key]! * 1_000_000).rounded())
                let delta = next-previous[i]
                previous[i] = next
                var value = delta < 0 ? ~(delta << 1) : delta << 1
                while value >= 32 {
                    result.unicodeScalars.append(UnicodeScalar((32 | (value & 31))+63)!)
                    value >>= 5
                }
                result.unicodeScalars.append(UnicodeScalar(value+63)!)
            }
        }
        return result
    }
}

@MainActor
struct WalkingRoutingTests {
    static func coordinate(_ i: Int) -> SpotCoordinate { .init(latitude: 35 + Double(i)*0.001, longitude: 139) }
    static func leg(_ a: Int, _ b: Int) -> WalkingRouting.Leg { .init(from: coordinate(a), to: coordinate(b)) }
    private static func provider(_ fixture: RoutingHTTPFixture, cap: Int = 64, retries: Int = 0) -> ValhallaWalkingProvider {
        .init(matrixURL: "https://example.test/sources_to_targets", routeURL: "https://example.test/route", maximumElements: cap,
              client: WalkingHTTPClient(minimumInterval: 0, retries: retries, transport: { try await fixture.respond($0) }))
    }
    static func request() -> WalkingClusterPipeline.Request {
        .init(spots: (1...3).map { .init(stop: .init(id: String($0), duration: 5, isRequired: true), coordinate: coordinate($0)) },
              start: .init(id: "start", coordinate: coordinate(0)), end: .init(id: "end", coordinate: coordinate(4)),
              departure: 0, deadline: 300, transfer: { _,_,_ in (10, 0) })
    }

    @Test func directedCostsAndRectangularBatchLimits() async throws {
        let fixture = RoutingHTTPFixture(), provider = Self.provider(fixture, cap: 2)
        let reply = try await provider.matrix([Self.leg(0,1), Self.leg(1,0), Self.leg(0,2), Self.leg(0,1)])
        #expect(reply.states[Self.leg(0,1)] == .known(.init(seconds: 60, metres: 120)))
        #expect(reply.states[Self.leg(1,0)]?.cost?.minutes == 3)
        #expect(reply.metrics.matrixElements == 3 && reply.metrics.httpRequests == 2)
        #expect(await fixture.calls == 2)
        #expect(provider.batches([Self.leg(0,1), Self.leg(0,2), Self.leg(1,2)]).allSatisfy { $0.count <= 2 })
    }

    @Test func partialUnreachableAndTemporaryFailuresRemainDifferent() async throws {
        let edge = Self.leg(0,1)
        let missing = try await Self.provider(RoutingHTTPFixture(.partial)).matrix([edge])
        let unreachable = try await Self.provider(RoutingHTTPFixture(.unreachable)).matrix([edge])
        let failure = try await Self.provider(RoutingHTTPFixture(.timeout)).matrix([edge])
        #expect(missing.states[edge] == .unknown)
        #expect(unreachable.states[edge] == .unreachable)
        #expect(failure.states[edge] == .temporaryFailure(.timeout))
        #expect(failure.metrics.httpRequests == 1)
        let matrix = WalkingTravelTimeService.Matrix(legs: [edge])
        let malformed = Data("""
        {"sources_to_targets":[[{"from_index":0,"to_index":0,"time":60,"distance":-1}]]}
        """.utf8)
        #expect(try matrix.costs(from: malformed)[edge] == .unknown)
    }

    @Test func unreachableReverseDiameterPairsDoNotInvalidateActualForwardPath() async throws {
        var request = Self.request()
        request.strategy = .dense
        let output = try await WalkingClusterPipeline.plan(request,provider:Self.provider(RoutingHTTPFixture(.forwardOnly)))
        #expect(output.validation == .walkingValidated)
        #expect(output.run?.result.groups == [[0,1,2]])
        #expect(output.run?.result.unknownPairs == 3)
        #expect(output.selectedLegs.allSatisfy { output.states[$0]?.cost != nil })
    }

    @Test func rateLimitRetryIsBoundedAndCounted() async throws {
        let fixture = RoutingHTTPFixture(.retry)
        let reply = try await Self.provider(fixture, retries: 1).matrix([Self.leg(0,1)])
        #expect(reply.states[Self.leg(0,1)]?.cost != nil)
        #expect(reply.metrics.httpRequests == 2 && reply.metrics.matrixElements == 2)
        let failing = try await Self.provider(RoutingHTTPFixture(.timeout), retries: 1).matrix([Self.leg(0,1)])
        #expect(failing.metrics.httpRequests == 2)
        let throttled = RoutingHTTPFixture(.limited)
        let limitedProvider = Self.provider(throttled,retries:1)
        let first = try await limitedProvider.matrix([Self.leg(0,1)])
        let next = try await limitedProvider.matrix([Self.leg(1,2)])
        #expect(first.states[Self.leg(0,1)] == .temporaryFailure(.rateLimited))
        #expect(next.states[Self.leg(1,2)] == .temporaryFailure(.rateLimited))
        #expect(next.metrics.httpRequests == 0)
        #expect(await throttled.calls == 1)
    }

    @Test func concurrentRequestsDeduplicateAndSubscriberCancellationIsIsolated() async throws {
        let fixture = RoutingHTTPFixture(blocked: true)
        let client = WalkingHTTPClient(concurrency: 1, minimumInterval: 0, retries: 0, transport: { try await fixture.respond($0) })
        let request = try ValhallaWalkingProvider.routeRequest(Self.leg(0,1), to: URL(string:"https://example.test/route")!)
        let first = Task { try await client.data(for: request) }
        await fixture.waitForCalls(1)
        let second = Task { try await client.data(for: request) }
        while await client.subscriberCount < 2 { await Task.yield() }
        first.cancel()
        do { _ = try await first.value; Issue.record("Cancellation must throw") } catch is CancellationError {} catch { throw error }
        #expect(await fixture.calls == 1)
        #expect(await client.subscriberCount == 1)
        second.cancel()
        do { _ = try await second.value; Issue.record("Cancellation must throw") } catch is CancellationError {} catch { throw error }
        #expect(await fixture.peakActive == 1)
    }

    @Test func successfulDeduplicationCreditsOneRequestAndConcurrencyStaysBounded() async throws {
        let fixture = RoutingHTTPFixture(blocked: true)
        let client = WalkingHTTPClient(concurrency: 2, minimumInterval: 0, retries: 0, transport: { try await fixture.respond($0) })
        let url = URL(string:"https://example.test/route")!
        let a = try ValhallaWalkingProvider.routeRequest(Self.leg(0,1), to: url)
        let b = try ValhallaWalkingProvider.routeRequest(Self.leg(1,2), to: url)
        let c = try ValhallaWalkingProvider.routeRequest(Self.leg(2,3), to: url)
        let first = Task { try await client.data(for: a) }
        let duplicate = Task { try await client.data(for: a) }
        let second = Task { try await client.data(for: b) }
        let queued = Task { try await client.data(for: c) }
        await fixture.waitForCalls(2)
        while await client.subscriberCount < 4 { await Task.yield() }
        #expect(await fixture.calls == 2)
        await fixture.unblock()
        let receipts = try await [first.value, duplicate.value, second.value, queued.value]
        #expect(receipts.reduce(0) { $0 + $1.requests } == 3)
        #expect(await fixture.calls == 3)
        #expect(await fixture.peakActive == 2)
    }

    @Test func refinementCompletesSelectedDiameterWithoutChangingM1OrderingContract() async throws {
        let fixture = RoutingHTTPFixture()
        var request = Self.request()
        request.strategy = .sparse(neighbours: 0, refinementRounds: 0, legsPerRound: 24)
        let preliminary = try await WalkingClusterPipeline.plan(request, provider: Self.provider(fixture))
        #expect(preliminary.validation == .incompleteData)
        #expect(preliminary.geometries.isEmpty)
        request.strategy = .sparse(neighbours: 0, refinementRounds: 2, legsPerRound: 24)
        let refined = try await WalkingClusterPipeline.plan(request, provider: Self.provider(fixture))
        #expect(refined.validation == .walkingValidated)
        #expect(refined.refinementRounds > 0)
        #expect(refined.solverEvaluations <= request.settings.evaluationLimit)
        #expect(refined.run?.result.groups.flatMap { $0 }.sorted() == [0,1,2])
        #expect(refined.geometries.count == Set(refined.selectedLegs).count)
        #expect(!refined.transportationVerified)
        #expect(refined.pedestrianMetres == 480)
        request.settings.evaluationLimit = 1
        let limited = try await WalkingClusterPipeline.plan(request,provider:Self.provider(RoutingHTTPFixture()))
        #expect(limited.solverEvaluations == 1 && limited.run?.exhausted == true)
        #expect(limited.refinementRounds == 0)
        #expect(refined.metrics.matrixElements < 30)
    }

    @Test func localRecalculationPreservesMembershipOrderAndEntryTime() async throws {
        var request = Self.request()
        request = .init(spots: request.spots.reversed(), start: request.start, end: request.end,
                        departure: 50, deadline: 300, transfer: request.transfer)
        let output = try await WalkingClusterPipeline.recalculate(request, provider: Self.provider(RoutingHTTPFixture()))
        #expect(output.validation == .walkingValidated)
        #expect(output.run == nil)
        #expect(output.localItinerary?.visits.first?.arrival == 51)
        #expect(output.localItinerary?.visits.map(\.stopID) == ["3","2","1"])
        #expect(output.selectedLegs == [Self.leg(0,3),Self.leg(3,2),Self.leg(2,1),Self.leg(1,4)])
        let windowed = WalkingClusterPipeline.Request(spots: [
            .init(stop: .init(id:"1",window:.init(opensAt:0,closesAt:10),duration:5,isRequired:true),coordinate:Self.coordinate(1))
        ], start: request.start, end: request.end, departure: 20, deadline: 300, transfer: request.transfer)
        #expect(try await WalkingClusterPipeline.recalculate(windowed, provider: Self.provider(RoutingHTTPFixture()))
            .validation == .constraintConflicts)
    }

    @Test func optionalSelectionLimitationRemainsExplicitRatherThanDroppingStops() async throws {
        var request = Self.request()
        request = .init(spots:[.init(stop:.init(id:"optional",window:.init(opensAt:0,closesAt:2),duration:5,isRequired:false),
                                    coordinate:Self.coordinate(1))],start:request.start,end:request.end,
                        departure:0,deadline:300,transfer:request.transfer)
        let output = try await WalkingClusterPipeline.plan(request,provider:Self.provider(RoutingHTTPFixture()))
        #expect(output.validation == .constraintConflicts)
        #expect(output.run?.result.groups == [[0]])
    }

    @Test func geometryFailureIsIndependentAndChangedCostsInvalidateValidation() async throws {
        let failed = try await WalkingClusterPipeline.plan(Self.request(), provider: Self.provider(RoutingHTTPFixture(.geometryFailure)))
        #expect(failed.validation == .walkingValidated && !failed.geometryFailures.isEmpty)
        let changed = try await WalkingClusterPipeline.plan(Self.request(), provider: Self.provider(RoutingHTTPFixture(.geometryMismatch)))
        #expect(changed.validation == .routeCostsChanged && !changed.discrepancies.isEmpty)
        #expect(changed.states.values.contains { $0.cost?.seconds == 60 })
    }

    @Test func coordinatorCancelsStaleOperation() async throws {
        let blocked = RoutingHTTPFixture(blocked: true)
        let coordinator = WalkingClusterCoordinator()
        let request = Self.request()
        let old = Task { try await coordinator.plan(request, provider: Self.provider(blocked)) }
        await blocked.waitForCalls(1)
        let current = try await coordinator.plan(request, provider: Self.provider(RoutingHTTPFixture()))
        #expect(current.validation == .walkingValidated)
        do { _ = try await old.value; Issue.record("Stale generation must throw") } catch is CancellationError {} catch { throw error }
    }

    @Test func emptyRepeatedCoordinatesAndConflictingEndpointIdentity() async throws {
        let a = Self.coordinate(0)
        var request = WalkingClusterPipeline.Request(spots: [], start:.init(id:"same",coordinate:a),
            end:.init(id:"same",coordinate:a),departure:0,deadline:10,transfer:{ _,_,_ in nil })
        let output = try await WalkingClusterPipeline.plan(request, provider: Self.provider(RoutingHTTPFixture()))
        #expect(output.validation == .walkingValidated && output.metrics.httpRequests == 0)
        request = .init(spots:[],start:request.start,end:.init(id:"same",coordinate:Self.coordinate(1)),
            departure:0,deadline:10,transfer:request.transfer)
        await #expect(throws: WalkingRouting.Failure.invalidInput) {
            try await WalkingClusterPipeline.plan(request, provider: Self.provider(RoutingHTTPFixture()))
        }
        let repeated = WalkingClusterPipeline.Request(spots: [
            .init(stop:.init(id:"a",duration:2,isRequired:true),coordinate:a),
            .init(stop:.init(id:"b",duration:2,isRequired:true),coordinate:a)
        ],start:.init(id:"start",coordinate:a),end:.init(id:"end",coordinate:a),departure:0,deadline:10,transfer:{ _,_,_ in nil })
        let colocated = try await WalkingClusterPipeline.plan(repeated,provider:Self.provider(RoutingHTTPFixture()))
        #expect(colocated.validation == .walkingValidated && colocated.metrics.httpRequests == 0)
        #expect(throws: WalkingRouting.Failure.malformedResponse) { try ValhallaWalkingProvider.decodePolyline6("_") }
    }
}

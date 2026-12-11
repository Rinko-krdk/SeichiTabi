import Foundation
import Testing
@testable import SeichiTabi

private actor RoutingHTTPFixture {
    enum Mode: Sendable { case normal, partial, unreachable, timeout, retry, limited, geometryMismatch, geometryFailure }
    let mode: Mode
    var blocked: Bool
    private(set) var calls = 0
    private(set) var active = 0
    private(set) var peakActive = 0
    init(_ mode: Mode = .normal, blocked: Bool = false) { self.mode = mode; self.blocked = blocked }
    func unblock() { blocked = false }
    func respond(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        calls += 1; active += 1; peakActive = max(peakActive, active)
        defer { active -= 1 }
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
                            "time": mode == .unreachable ? NSNull() : NSNumber(value: Self.seconds(a,b)), "distance":0.12]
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
    private func waitUntil(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !(await condition()), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        try #require(await condition(), "Timed out waiting for routing requests")
    }

    static func coordinate(_ i: Int) -> SpotCoordinate { .init(latitude: 35 + Double(i)*0.001, longitude: 139) }
    static func leg(_ a: Int, _ b: Int) -> WalkingRouting.Leg { .init(from: coordinate(a), to: coordinate(b)) }
    private static func provider(_ fixture: RoutingHTTPFixture, cap: Int = 64, retries: Int = 0) -> ValhallaWalkingProvider {
        .init(matrixURL: "https://example.test/sources_to_targets", routeURL: "https://example.test/route", maximumElements: cap,
              client: WalkingHTTPClient(minimumInterval: 0, retries: retries, transport: { try await fixture.respond($0) }))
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
        let matrix = ValhallaMatrix(legs: [edge])
        let malformed = Data("""
        {"sources_to_targets":[[{"from_index":0,"to_index":0,"time":60,"distance":-1}]]}
        """.utf8)
        #expect(try matrix.costs(from: malformed)[edge] == .unknown)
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
        defer { first.cancel() }
        try await waitUntil { await fixture.calls >= 1 }
        let second = Task { try await client.data(for: request) }
        defer { second.cancel() }
        try await waitUntil { await client.subscriberCount >= 2 }
        first.cancel()
        do { _ = try await first.value; Issue.record("Cancellation must throw") } catch is CancellationError {} catch { throw error }
        #expect(await fixture.calls == 1)
        #expect(await client.subscriberCount == 1)
        second.cancel()
        do { _ = try await second.value; Issue.record("Cancellation must throw") } catch is CancellationError {} catch { throw error }
        #expect(await fixture.peakActive == 1)
    }

    @Test func geometryRequestIdentifiesCurrentGitHubProject() throws {
        let url = try #require(URL(string: "https://example.test/route"))
        let request = try ValhallaWalkingProvider.routeRequest(Self.leg(0, 1), to: url)
        #expect(request.value(forHTTPHeaderField: "X-Client-Id") == "github.com/Rinko-krdk/SeichiTabi")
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
        defer {
            first.cancel()
            duplicate.cancel()
            second.cancel()
            queued.cancel()
        }
        try await waitUntil { await fixture.calls >= 2 }
        try await waitUntil { await client.subscriberCount >= 4 }
        #expect(await fixture.calls == 2)
        await fixture.unblock()
        let receipts = try await [first.value, duplicate.value, second.value, queued.value]
        #expect(receipts.reduce(0) { $0 + $1.requests } == 3)
        #expect(await fixture.calls == 3)
        #expect(await fixture.peakActive == 2)
    }

    @Test func geometryDecodingAndFailureLeaveMatrixCostsIndependent() async throws {
        let edge = Self.leg(0, 1)
        let failing = Self.provider(RoutingHTTPFixture(.geometryFailure))
        let costs = try await failing.matrix([edge])
        let failure = try await failing.geometry(edge)
        #expect(costs.states[edge]?.cost?.seconds == 60)
        #expect(failure.geometry == nil && failure.failure == .http(503))

        let changing = Self.provider(RoutingHTTPFixture(.geometryMismatch))
        let matrix = try await changing.matrix([edge])
        let reply = try await changing.geometry(edge)
        let route = try #require(reply.geometry)
        #expect(route.coordinates == [edge.from, edge.to])
        #expect(route.cost.seconds == 600 && matrix.states[edge]?.cost?.seconds == 60)
    }

    @Test func identicalCoordinatesAvoidNetworkAndMalformedPolylinesFail() async throws {
        let fixture = RoutingHTTPFixture()
        let provider = Self.provider(fixture)
        let edge = Self.leg(0, 0)
        let matrix = try await provider.matrix([edge])
        let route = try await provider.geometry(edge)
        #expect(matrix.states[edge] == .known(.init(seconds: 0, metres: 0)))
        #expect(route.geometry?.coordinates == [edge.from])
        #expect(await fixture.calls == 0)
        #expect(throws: WalkingRouting.Failure.malformedResponse) { try ValhallaWalkingProvider.decodePolyline6("_") }
    }
}

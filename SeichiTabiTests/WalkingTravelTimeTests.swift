import Foundation
import Testing
@testable import SeichiTabi

@MainActor
struct WalkingTravelTimeTests {
    @Test(arguments: [
        (0.0, 0), (Double.leastNonzeroMagnitude, 1), (1.0, 1), (60.0, 1), (60.1, 2), (121.0, 3)
    ])
    func roundsWalkingSecondsUp(_ seconds: TimeInterval, _ minutes: Int) throws {
        #expect(try WalkingTravelTime.rounded(seconds: seconds) == .minutes(minutes))
    }

    @Test(arguments: [-1.0, Double.nan, .infinity, .greatestFiniteMagnitude])
    func invalidTravelTimesFail(_ seconds: TimeInterval) {
        #expect(throws: WalkingTravelTime.Failure.invalidTravelTime) {
            try WalkingTravelTime.rounded(seconds: seconds)
        }
    }

    @Test func matrixRequestBatchesDistinctCoordinatesWithoutPlaceNames() throws {
        let a = SpotCoordinate(latitude: 35.68135, longitude: 139.76564)
        let b = SpotCoordinate(latitude: 35.68477, longitude: 139.75889)
        let c = SpotCoordinate(latitude: 35.68312, longitude: 139.76391)
        let matrix = WalkingTravelTimeService.Matrix(legs: [
            .init(from: a, to: b), .init(from: b, to: a), .init(from: a, to: c)
        ])

        let endpoint = try #require(URL(string: "https://example.com/sources_to_targets"))
        let request = try matrix.request(to: endpoint)
        let url = try #require(request.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let json = try #require(components.queryItems?.first(where: { $0.name == "json" })?.value)
        let payload = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let sources = try #require(payload["sources"] as? [[String: Double]])
        let targets = try #require(payload["targets"] as? [[String: Double]])

        #expect(request.httpMethod == "GET")
        #expect(request.timeoutInterval == 15)
        #expect(request.value(forHTTPHeaderField: "X-Client-Id") == "seichitabi")
        #expect(components.path == "/sources_to_targets")
        #expect(Set(payload.keys) == ["costing", "verbose", "sources", "targets"])
        #expect(payload["costing"] as? String == "pedestrian")
        #expect(payload["verbose"] as? Bool == true)
        #expect(sources == [["lat": a.latitude, "lon": a.longitude], ["lat": b.latitude, "lon": b.longitude]])
        #expect(targets == [
            ["lat": b.latitude, "lon": b.longitude],
            ["lat": a.latitude, "lon": a.longitude],
            ["lat": c.latitude, "lon": c.longitude]
        ])
    }

    @Test func parsesDirectedEstimatesAndSeparatesUnreachableFromMissingCells() throws {
        let a = SpotCoordinate(latitude: 35.68135, longitude: 139.76564)
        let b = SpotCoordinate(latitude: 35.68477, longitude: 139.75889)
        let c = SpotCoordinate(latitude: 35.68312, longitude: 139.76391)
        let d = SpotCoordinate(latitude: 35.68908, longitude: 139.76293)
        let forward = WalkingTravelTime.Leg(from: a, to: b)
        let reverse = WalkingTravelTime.Leg(from: b, to: a)
        let unreachable = WalkingTravelTime.Leg(from: b, to: c)
        let matrix = WalkingTravelTimeService.Matrix(legs: [
            forward, reverse, .init(from: a, to: c), unreachable,
            .init(from: c, to: a), .init(from: d, to: a), .init(from: d, to: b)
        ])
        let data = Data("""
        {"sources_to_targets":[
            [{"from_index":0,"to_index":0,"time":1085,"distance":1.321},
             {"from_index":0,"to_index":2},
             {"from_index":0,"to_index":1,"time":0}],
            [{"from_index":1,"to_index":1,"time":120.1},
             {"from_index":1,"to_index":2,"time":null}],
            [{"from_index":2,"to_index":1,"time":-5},
             {"from_index":2,"to_index":9,"time":90}],
            [{"from_index":3,"to_index":1,"time":"500"}],
            null
        ]}
        """.utf8)

        #expect(try matrix.estimates(from: data) == [
            forward: .minutes(19), reverse: .minutes(3), unreachable: .unreachable
        ])
    }

    @Test(arguments: ["", "http://example.com/sources_to_targets", "https://example.com/path#fragment"])
    func missingOrUnsuitableEndpointFailsWithoutNetwork(_ endpoint: String) async {
        let service = WalkingTravelTimeService(endpoint: endpoint)
        let leg = WalkingTravelTime.Leg(from: .init(latitude: 35, longitude: 139),
                                       to: .init(latitude: 35.1, longitude: 139.1))
        await #expect(throws: WalkingTravelTime.Failure.configurationUnavailable) {
            try await service.estimates(for: [leg])
        }
    }
}

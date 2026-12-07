import Foundation
import Testing
@testable import SeichiTabi

private actor SpatialWalkingFixture: WalkingRoutingProvider {
    var matrices = 0
    var geometryRequests: [WalkingRouting.Leg] = []

    func matrix(_ legs: [WalkingRouting.Leg]) async throws -> WalkingRouting.MatrixReply {
        matrices += 1
        return .init(states: Dictionary(uniqueKeysWithValues: Set(legs).map {
            ($0, .known(.init(seconds: 240, metres: 290)))
        }))
    }

    func geometry(_ leg: WalkingRouting.Leg) async throws -> WalkingRouting.GeometryReply {
        geometryRequests.append(leg)
        return .init(geometry: nil, failure: .timeout)
    }
}

private actor DelayedSpatialWalkingFixture: WalkingRoutingProvider {
    private var started: CheckedContinuation<Void, Never>?
    private var blocked: CheckedContinuation<Void, Never>?
    private var didStart = false

    func waitForRequest() async {
        if didStart { return }
        await withCheckedContinuation { started = $0 }
    }

    func release() { blocked?.resume(); blocked = nil }

    func matrix(_ legs: [WalkingRouting.Leg]) async throws -> WalkingRouting.MatrixReply {
        await withCheckedContinuation {
            blocked = $0
            didStart = true
            started?.resume()
            started = nil
        }
        return .init(states: Dictionary(uniqueKeysWithValues: legs.map {
            ($0, .known(.init(seconds: 20, metres: 30)))
        }))
    }

    func geometry(_ leg: WalkingRouting.Leg) async throws -> WalkingRouting.GeometryReply {
        .init(geometry: nil, failure: .network)
    }
}

@MainActor
struct SpatialRouteTests {
    private func stops(_ count: Int) -> [SpatialRoutePlanner.Stop] {
        (0..<count).map { index in
            .init(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012x", index))!,
                  coordinate: .init(latitude: 35 + Double(index) * 0.001, longitude: 139))
        }
    }

    @Test func directedWalkingAndAnchorsParticipateWithoutBlockingIsolatedSpot() throws {
        let places = stops(3)
        let edge = WalkingRouting.Leg(from: places[1].coordinate, to: places[0].coordinate)
        let costs: [WalkingRouting.Leg: WalkingRouting.State] = [
            edge: .known(.init(seconds: 300, metres: 250)),
            .init(from: edge.to, to: edge.from): .unreachable
        ]
        let result = try SpatialRoutePlanner.recommend(places, costs: costs, preference: .init(),
            start: places[1].coordinate, finish: places[2].coordinate)
        #expect(result.groups == [[places[1].id, places[0].id], [places[2].id]])
        let reverseAnchors = try SpatialRoutePlanner.recommend(places, costs: costs, preference: .init(),
            start: places[2].coordinate, finish: places[0].coordinate, weights: .init(connections: 1))
        #expect(reverseAnchors.groups == [[places[2].id], [places[1].id, places[0].id]])
    }

    @Test(arguments: [5, 10, 20, 50, 100])
    func coversEveryStopAndRespectsStrictDirectedBudget(count: Int) throws {
        let places = stops(count)
        let edges = SpatialRoutePlanner.legs(places.map(\.coordinate))
        let costs = Dictionary(uniqueKeysWithValues: edges.map { edge in
            let metres = SpatialRoutePlanner.distance(edge.from, edge.to)
            return (edge, WalkingRouting.State.known(.init(seconds: metres * 2, metres: metres)))
        })
        let preference = SpatialWalkingPreference(minutes: 15, maximumLeg: 7, strict: true)
        let result = try SpatialRoutePlanner.recommend(places, costs: costs, preference: preference)
        #expect(result.groups.flatMap { $0 }.count == count)
        #expect(Set(result.groups.flatMap { $0 }) == Set(places.map(\.id)))
        #expect(result.groups == (try SpatialRoutePlanner.recommend(places, costs: costs, preference: preference)).groups)
        let byID = Dictionary(uniqueKeysWithValues: places.map { ($0.id, $0.coordinate) })
        for group in result.groups {
            let seconds = zip(group, group.dropFirst()).compactMap { a, b in
                costs[.init(from: byID[a]!, to: byID[b]!)]?.cost?.seconds
            }
            #expect(seconds.count == group.count - 1)
            #expect(seconds.allSatisfy { $0 <= 7 * 60 })
            #expect(seconds.reduce(0, +) <= 15 * 60)
        }
    }

    @Test func recommendationApplyCancelAndRefreshKeepUserArrangement() async throws {
        let places = stops(5).enumerated().map { index, stop in
            SpatialRouteModel.Place(id: stop.id, name: "Stop \(index)", coordinate: stop.coordinate)
        }
        let first = SpatialRouteArrangement.Group(spotIDs: [places[1].id, places[0].id], locked: true)
        let second = SpatialRouteArrangement.Group(spotIDs: [places[3].id, places[4].id, places[2].id])
        let original = SpatialRouteArrangement(groups: [first, second])
        let provider = SpatialWalkingFixture()
        let model = SpatialRouteModel(places: places, settings: .init(spatial: original), provider: provider)
        let recommendationTask = try #require(model.recommend())
        await recommendationTask.value
        let proposed = try #require(model.proposal)
        #expect(proposed.contains(first))
        #expect(model.arrangement == original)
        #expect(await provider.geometryRequests.isEmpty)
        model.dismissProposal()
        #expect(model.arrangement == original && model.proposal == nil)
        model.moveSpot(places[3].id, in: second.id, by: 1)
        model.moveSpot(places[4].id, to: nil)
        let edited = model.arrangement
        let refreshTask = try #require(model.refresh())
        await refreshTask.value
        #expect(model.arrangement == edited && model.arrangement.groups.contains(first))
        #expect(!model.geometryFailures.isEmpty)
        #expect(await provider.geometryRequests.allSatisfy { leg in
            edited.groups.contains { model.legs(in: $0).contains(leg) }
        })
        let nextTask = try #require(model.recommend())
        await nextTask.value
        let accepted = try #require(model.proposal)
        model.applyProposal()
        #expect(model.arrangement.groups == accepted && model.arrangement.groups.contains(first))
        model.cancel()
    }

    @Test func lateMatrixCannotReplaceManualEditsOrOpenAProposal() async throws {
        let places = stops(3).map { SpatialRouteModel.Place(id: $0.id, name: "Spot", coordinate: $0.coordinate) }
        let group = SpatialRouteArrangement.Group(spotIDs: places.map(\.id))
        let provider = DelayedSpatialWalkingFixture()
        let model = SpatialRouteModel(places: places, settings: .init(spatial: .init(groups: [group])), provider: provider)
        let work = try #require(model.recommend())
        await provider.waitForRequest()
        model.moveSpot(places[0].id, in: group.id, by: 1)
        let manual = model.arrangement
        await provider.release()
        await work.value
        #expect(model.arrangement == manual && model.proposal == nil && model.costs.isEmpty)
        #expect(!model.isWorking)
    }

    @Test func previewMatrixUsesTwoBatchesAtTenDistinctStops() {
        let provider = ValhallaWalkingProvider(matrixURL: nil, routeURL: nil)
        let batches = provider.batches(SpatialRoutePlanner.legs(stops(10).map(\.coordinate)))
        #expect(batches.count == 2)
        #expect(batches.allSatisfy { $0.count <= 64 })
    }
}

import Foundation
import MapKit
import CoreLocation
import Testing
@testable import SeichiTabi

struct PlanMapLayoutTests {
    @MainActor
    @Test func visitPreferenceFiltersOnlyValidMapSpotsAndHandlesEmptyResults() {
        let visited = PilgrimageSpot(name: "Visited", address: "", latitude: 35, longitude: 139, isVisited: true)
        let pending = PilgrimageSpot(name: "Pending", address: "", latitude: 34, longitude: 135)
        let invalid = PilgrimageSpot(name: "Invalid", address: "", latitude: .nan, longitude: 135)
        let outOfRange = PilgrimageSpot(name: "Outside", address: "", latitude: 91, longitude: 135)
        let all = [visited, pending, invalid, outOfRange]
        #expect(PlanMapLayout.visibleSpots(in: all, showsVisited: true).map(\.name) == ["Visited", "Pending"])
        #expect(PlanMapLayout.visibleSpots(in: all, showsVisited: false).map(\.name) == ["Pending"])
        #expect(PlanMapLayout.visibleSpots(in: [], showsVisited: false).isEmpty)
        let hidden = PlanMapLayout.visibleSpots(in: [visited, invalid, outOfRange], showsVisited: false)
        #expect(hidden.isEmpty && PlanMapLayout.region(for: hidden.map { .init(latitude: $0.latitude, longitude: $0.longitude) }) == nil)
        #expect(all.count == 4 && visited.isVisited && !pending.isVisited)
    }

    @Test func emptyAndInvalidCoordinatesHaveNoRegion() {
        #expect(PlanMapLayout.region(for: []) == nil)
        let invalid: [PlanMapLayout.Coordinate] = [
            .init(latitude: 100, longitude: 100), .init(latitude: 35, longitude: 181),
            .init(latitude: .nan, longitude: 0), .init(latitude: 0, longitude: .infinity)
        ]
        #expect(invalid.allSatisfy { !$0.isValid })
        #expect(PlanMapLayout.region(for: invalid) == nil)
    }

    @Test func singleValidPointIgnoresInvalidNeighbors() throws {
        let point = PlanMapLayout.Coordinate(latitude: 35.7, longitude: 139.7)
        let region = try #require(PlanMapLayout.region(for: [point, .init(latitude: 100, longitude: 100)]))
        #expect(region.center.latitude == point.latitude)
        #expect(region.center.longitude == point.longitude)
        #expect(region.span.latitudeDelta == 0.08 && region.span.longitudeDelta == 0.08)
    }

    @Test func spreadAndBoundaryPointsHaveFiniteClampedRegion() throws {
        let points: [PlanMapLayout.Coordinate] = [
            .init(latitude: -90, longitude: -180), .init(latitude: 90, longitude: 180)
        ]
        #expect(points.allSatisfy { $0.isValid })
        let region = try #require(PlanMapLayout.region(for: points))
        #expect(region.center.latitude == 0 && region.center.longitude == 0)
        #expect(region.span.latitudeDelta == 180 && region.span.longitudeDelta == 360)
        #expect(region.span.latitudeDelta.isFinite && region.span.longitudeDelta.isFinite)
    }

    @Test func markerSymbolsDistinguishVisitStatus() {
        #expect(PlanMapLayout.markerSymbol(isVisited: true) == "checkmark")
        #expect(PlanMapLayout.markerSymbol(isVisited: false) == "mappin")
    }
}

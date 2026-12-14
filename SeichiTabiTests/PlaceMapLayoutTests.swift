import Foundation
import MapKit
import Testing
@testable import SeichiTabi

@MainActor
struct PlaceMapLayoutTests {
    @Test func visitPreferenceFiltersOnlyValidMapPlacesAndHandlesEmptyResults() {
        let visited = SavedPlace(name: "Visited", latitude: 35, longitude: 139)
        let pending = SavedPlace(name: "Pending", latitude: 34, longitude: 135)
        let invalid = SavedPlace(name: "Invalid", latitude: .nan, longitude: 135)
        let outOfRange = SavedPlace(name: "Outside", latitude: 91, longitude: 135)
        visited.visitLogs = [VisitLog(date: .now, place: visited)]
        let all = [visited, pending, invalid, outOfRange]

        #expect(PlaceMapLayout.visiblePlaces(in: all, showsVisited: true).map(\.name) == ["Visited", "Pending"])
        #expect(PlaceMapLayout.visiblePlaces(in: all, showsVisited: false).map(\.name) == ["Pending"])
        #expect(PlaceMapLayout.visiblePlaces(in: [], showsVisited: false).isEmpty)
        let hidden = PlaceMapLayout.visiblePlaces(in: [visited, invalid, outOfRange], showsVisited: false)
        #expect(hidden.isEmpty
            && PlaceMapLayout.region(for: hidden.map { .init(latitude: $0.latitude, longitude: $0.longitude) }) == nil)
    }

    @Test func emptyAndInvalidCoordinatesHaveNoRegion() {
        #expect(PlaceMapLayout.region(for: []) == nil)
        let invalid: [PlaceMapLayout.Coordinate] = [
            .init(latitude: .nan, longitude: 139),
            .init(latitude: 91, longitude: 0),
            .init(latitude: 0, longitude: -181)
        ]
        #expect(PlaceMapLayout.region(for: invalid) == nil)
    }

    @Test func singleValidPointIgnoresInvalidNeighbors() throws {
        let point = PlaceMapLayout.Coordinate(latitude: 35.7, longitude: 139.7)
        let region = try #require(PlaceMapLayout.region(for: [point, .init(latitude: 100, longitude: 100)]))
        #expect(abs(region.center.latitude - 35.7) < 0.000001)
        #expect(abs(region.center.longitude - 139.7) < 0.000001)
    }

    @Test func spreadAndBoundaryPointsHaveFiniteClampedRegion() throws {
        let points: [PlaceMapLayout.Coordinate] = [
            .init(latitude: -80, longitude: -170),
            .init(latitude: 80, longitude: 170)
        ]
        let region = try #require(PlaceMapLayout.region(for: points))
        #expect(region.span.latitudeDelta.isFinite && region.span.longitudeDelta.isFinite)
        #expect(region.span.latitudeDelta <= 180 && region.span.longitudeDelta <= 360)
    }

    @Test func markerSymbolsDistinguishVisitStatus() {
        #expect(PlaceMapLayout.markerSymbol(isVisited: true) == "checkmark")
        #expect(PlaceMapLayout.markerSymbol(isVisited: false) == "mappin")
    }
}

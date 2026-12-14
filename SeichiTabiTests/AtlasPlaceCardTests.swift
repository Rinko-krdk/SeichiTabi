import Foundation
import MapKit
import Testing
@testable import SeichiTabi

@MainActor
struct AtlasPlaceCardTests {
    @available(macOS 26.0, *)
    @Test func navigationUsesSelectedCoordinateAndRejectsInvalidCoordinate() throws {
        let selected = try point(work: 22759)
        let item = try #require(AtlasPlaceActions.navigationItem(for: selected, title: "Station"))
        #expect(item.name == "Station")
        #expect(abs(item.location.coordinate.latitude - selected.coordinate.latitude) < 0.000001)
        #expect(abs(item.location.coordinate.longitude - selected.coordinate.longitude) < 0.000001)
        let invalid = AtlasPoint(id: selected.id, coordinate: SpotCoordinate(latitude: .nan, longitude: 136), priority: 1)
        #expect(AtlasPlaceActions.navigationItem(for: invalid, title: "Invalid") == nil)
    }

    private func point(work: Int) throws -> AtlasPoint {
        AtlasPoint(id: try #require(AnitabiSourceKey(bangumiID: work, pointID: "shared")),
                   coordinate: SpotCoordinate(latitude: 36.5, longitude: 136.7), priority: 1)
    }
}

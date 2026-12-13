import Foundation
import MapKit
import Testing
@testable import SeichiTabi

@MainActor
struct AtlasPlaceCardTests {
    @Test func favoritesReopenCancelAndDistinguishSamePointIDAcrossWorks() throws {
        let suite = "AtlasPlaceCardTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = try point(work: 22759)
        let second = try point(work: 49892)
        let favorites = AtlasFavorites(defaults: defaults)

        try favorites.toggle(first, title: "Station", workTitle: "Work One")
        try favorites.toggle(second, title: "Museum", workTitle: "Work Two")
        let reopened = AtlasFavorites(defaults: defaults)
        #expect(reopened.locations.count == 2)
        #expect(reopened.contains(first.id) && reopened.contains(second.id))
        #expect(reopened.locations.last?.point.coordinate == first.coordinate)
        #expect(reopened.locations.last?.title == "Station")
        try reopened.toggle(first, title: "Station", workTitle: "Work One")
        let afterRemoval = AtlasFavorites(defaults: defaults)
        #expect(!afterRemoval.contains(first.id) && afterRemoval.contains(second.id))
    }

    @Test func unreadableFavoritesAreReportedAndPreserved() throws {
        let suite = "AtlasPlaceCardTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let corrupt = Data("broken".utf8)
        defaults.set(corrupt, forKey: "atlasFavoriteLocations.v1")
        let favorites = AtlasFavorites(defaults: defaults)
        #expect(favorites.readError != nil)
        #expect(throws: (any Error).self) {
            try favorites.toggle(point(work: 22759), title: "Station", workTitle: "Work")
        }
        #expect(defaults.data(forKey: "atlasFavoriteLocations.v1") == corrupt)
        #expect(favorites.locations.isEmpty)
    }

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

import Foundation
import Testing
@testable import SeichiTabi

struct MapDirectionsTests {
    private let tokyoTower = SpotCoordinate(latitude: 35.6586, longitude: 139.7454)
    private let shibuya = SpotCoordinate(latitude: 35.6580, longitude: 139.7016)

    private func queryItems(_ url: URL) -> [URLQueryItem] {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    }

    private func queryCoordinate(_ items: [URLQueryItem], _ name: String) -> SpotCoordinate? {
        guard let value = items.first(where: { $0.name == name })?.value else { return nil }
        let parts = value.split(separator: ",")
        guard parts.count == 2, let latitude = Double(parts[0]), let longitude = Double(parts[1]) else { return nil }
        return SpotCoordinate(latitude: latitude, longitude: longitude)
    }

    private func expectClose(_ actual: SpotCoordinate?, _ expected: SpotCoordinate) {
        guard let actual else {
            Issue.record("Missing coordinate")
            return
        }
        #expect(abs(actual.latitude - expected.latitude) < 0.000001)
        #expect(abs(actual.longitude - expected.longitude) < 0.000001)
    }

    @Test func appleMapsPassesBothRealCoordinatesForPlaceToPlace() throws {
        let url = try #require(MapDirections.appleMapsURL(from: tokyoTower, to: shibuya))
        #expect(url.host == "maps.apple.com")
        let items = queryItems(url)
        expectClose(queryCoordinate(items, "saddr"), tokyoTower)
        expectClose(queryCoordinate(items, "daddr"), shibuya)
        #expect(items.contains { $0.name == "dirflg" && $0.value == "w" })
    }

    @Test func appleMapsStartsFromCurrentLocationWhenFromIsNil() throws {
        let url = try #require(MapDirections.appleMapsURL(from: nil, to: shibuya))
        let items = queryItems(url)
        expectClose(queryCoordinate(items, "daddr"), shibuya)
        #expect(!items.contains { $0.name == "saddr" })
        #expect(items.contains { $0.name == "dirflg" && $0.value == "w" })
    }

    @Test func googleMapsDeepLinkUsesBothCoordinatesAndWalking() throws {
        let url = try #require(MapDirections.googleMapsDeepLink(from: tokyoTower, to: shibuya))
        #expect(url.scheme == "comgooglemaps")
        let items = queryItems(url)
        expectClose(queryCoordinate(items, "saddr"), tokyoTower)
        expectClose(queryCoordinate(items, "daddr"), shibuya)
        #expect(items.contains { $0.name == "directionsmode" && $0.value == "walking" })
    }

    @Test func googleMapsWebFallbackUsesBothCoordinatesAndWalking() throws {
        let url = try #require(MapDirections.googleMapsWebURL(from: tokyoTower, to: shibuya))
        #expect(url.host == "www.google.com")
        let items = queryItems(url)
        expectClose(queryCoordinate(items, "origin"), tokyoTower)
        expectClose(queryCoordinate(items, "destination"), shibuya)
        #expect(items.contains { $0.name == "travelmode" && $0.value == "walking" })
    }

    @Test func invalidCoordinatesProduceNoURL() {
        let invalid = SpotCoordinate(latitude: .nan, longitude: 139)
        #expect(MapDirections.appleMapsURL(from: nil, to: invalid) == nil)
        #expect(MapDirections.appleMapsURL(from: invalid, to: shibuya) == nil)
        #expect(MapDirections.googleMapsDeepLink(from: tokyoTower, to: invalid) == nil)
        #expect(MapDirections.googleMapsWebURL(from: nil, to: SpotCoordinate(latitude: 91, longitude: 0)) == nil)
    }
}

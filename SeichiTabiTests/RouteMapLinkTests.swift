import Foundation
import Testing
@testable import SeichiTabi

struct RouteMapLinkTests {
    @Test func mapsUseOrderedCoordinatesAndRequestedMode() throws {
        let origin = SpotCoordinate(latitude: 35.1, longitude: 139.2)
        let destination = SpotCoordinate(latitude: -1.25, longitude: 0.0000000001)
        let apple = try #require(RouteMapLink.apple.url(from: origin, to: destination, walking: true))
        let google = try #require(RouteMapLink.google.url(from: destination, to: origin, walking: false))
        func query(_ url: URL) throws -> [String: String] {
            let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        }
        #expect(apple.host == "maps.apple.com")
        #expect(try query(apple) == ["source": "35.1,139.2", "destination": "-1.25,0.0000000001", "mode": "walking"])
        #expect(google.scheme == "https")
        #expect(google.host == "www.google.com")
        #expect(try query(google) == ["api": "1", "origin": "-1.25,0.0000000001", "destination": "35.1,139.2", "travelmode": "transit"])
        #expect(RouteMapLink.apple.url(from: .init(latitude: 100, longitude: 0), to: destination, walking: true) == nil)
    }
}

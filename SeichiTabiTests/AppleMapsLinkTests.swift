import Foundation
import Testing
@testable import SeichiTabi

@MainActor
struct AppleMapsLinkTests {
    @Test func modernPlaceRetainsCoordinateNameAndAddress() async throws {
        let place = try await AppleMapsLinkService().resolve("https://maps.apple.com/place?coordinate=35.681324,139.76562&name=%E6%9D%B1%E4%BA%AC&address=Chiyoda%20Tokyo")
        #expect(place.coordinate == SpotCoordinate(latitude: 35.681324, longitude: 139.76562))
        #expect(place.name == "東京" && place.address == "Chiyoda Tokyo")
    }
    @Test func legacyPinIsAcceptedButViewportAndRouteAreNot() async throws {
        let service = AppleMapsLinkService()
        let pin = try await service.resolve("https://maps.apple.com/?ll=0,0&q=My%20Pin")
        #expect(pin.coordinate == SpotCoordinate(latitude: 0, longitude: 0))
        for text in ["https://maps.apple.com/?ll=35,139", "https://maps.apple.com/frame?center=35,139", "https://maps.apple.com/directions?coordinate=35,139", "https://maps.apple.com/?q=Place&ll=35,139&daddr=Tokyo"] {
            await #expect(throws: AppleMapsLinkError.self) { try await service.resolve(text) }
        }
    }
    @Test func missingAndInvalidCoordinatesCannotCreateSpot() async {
        for text in ["https://maps.apple.com/place?place-id=EXAMPLE", "https://maps.apple.com/place?coordinate=91,139", "https://maps.apple.com/place?coordinate=NaN,139", "https://maps.apple.com/place?coordinate=35,139,0"] {
            await #expect(throws: AppleMapsLinkError.self) { try await AppleMapsLinkService().resolve(text) }
        }
    }
    @Test func shortLinkResolvesWithoutQueryingPlaceService() async throws {
        var calls = 0
        let service = AppleMapsLinkService(redirect: { _ in
            calls += 1
            return URL(string: "https://maps.apple.com/place?coordinate=35,139&name=Place")!
        })
        let place = try await service.resolve(" https://maps.apple/p/example \n")
        #expect(calls == 1 && place.coordinate.latitude == 35)
    }
    @Test func externalRedirectsAndImpersonatedHostsAreRejected() async {
        let service = AppleMapsLinkService(redirect: { _ in URL(string: "https://example.com/location")! })
        for text in ["https://maps.apple/p/example", "https://maps.apple.com.example.com/place?coordinate=35,139", "https://maps.apple.com@localhost/place?coordinate=35,139", "file:///tmp/place"] {
            await #expect(throws: AppleMapsLinkError.self) { try await service.resolve(text) }
        }
    }
    @Test func redirectLoopIsBounded() async {
        var count = 0
        let service = AppleMapsLinkService(redirect: { url in count += 1; return url })
        await #expect(throws: AppleMapsLinkError.self) { try await service.resolve("https://maps.apple/p/loop") }
        #expect(count == 5)
    }
}

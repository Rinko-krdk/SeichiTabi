import Foundation

/// Builds Apple Maps and Google Maps directions URLs. Pure URL construction so
/// it can be verified without a device; opening lives in the SwiftUI menu.
nonisolated enum MapDirections {
    enum Provider: String, CaseIterable, Identifiable {
        case appleMaps
        case googleMaps

        var id: String { rawValue }
    }

    enum TransportMode: String {
        case walking
        case driving

        var appleMapsFlag: String { self == .walking ? "w" : "d" }
        var googleMapsValue: String { rawValue }
    }

    /// Apple Maps directions. A nil `from` starts from the user's current location.
    static func appleMapsURL(from: SpotCoordinate?, to: SpotCoordinate,
                             mode: TransportMode = .walking) -> URL? {
        guard to.isValid, from?.isValid ?? true else { return nil }
        var items: [String] = []
        if let from { items.append("saddr=\(coordinate(from))") }
        items.append("daddr=\(coordinate(to))")
        items.append("dirflg=\(mode.appleMapsFlag)")
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.query = items.joined(separator: "&")
        return components?.url
    }

    /// Google Maps app deep link. A nil `from` starts from the current location.
    static func googleMapsDeepLink(from: SpotCoordinate?, to: SpotCoordinate,
                                   mode: TransportMode = .walking) -> URL? {
        guard to.isValid, from?.isValid ?? true else { return nil }
        var items: [String] = []
        if let from { items.append("saddr=\(coordinate(from))") }
        items.append("daddr=\(coordinate(to))")
        items.append("directionsmode=\(mode.googleMapsValue)")
        return URL(string: "comgooglemaps://?\(items.joined(separator: "&"))")
    }

    /// Google Maps web fallback, used when the Google Maps app is not installed.
    static func googleMapsWebURL(from: SpotCoordinate?, to: SpotCoordinate,
                                 mode: TransportMode = .walking) -> URL? {
        guard to.isValid, from?.isValid ?? true else { return nil }
        var items = ["api=1"]
        if let from { items.append("origin=\(coordinate(from))") }
        items.append("destination=\(coordinate(to))")
        items.append("travelmode=\(mode.googleMapsValue)")
        var components = URLComponents(string: "https://www.google.com/maps/dir/")
        components?.query = items.joined(separator: "&")
        return components?.url
    }

    private static func coordinate(_ coordinate: SpotCoordinate) -> String {
        "\(SpotCoordinate.text(for: coordinate.latitude)),\(SpotCoordinate.text(for: coordinate.longitude))"
    }
}

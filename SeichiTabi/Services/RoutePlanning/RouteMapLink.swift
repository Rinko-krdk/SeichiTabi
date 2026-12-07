import Foundation

nonisolated enum RouteMapLink: CaseIterable {
    case apple, google

    func url(from origin: SpotCoordinate, to destination: SpotCoordinate, walking: Bool) -> URL? {
        guard origin.isValid, destination.isValid else { return nil }
        func coordinate(_ point: SpotCoordinate) -> String {
            "\(SpotCoordinate.text(for: point.latitude)),\(SpotCoordinate.text(for: point.longitude))"
        }
        let from = coordinate(origin)
        let to = coordinate(destination)
        let mode = walking ? "walking" : "transit"
        var components = URLComponents()
        components.scheme = "https"
        switch self {
        case .apple:
            components.host = "maps.apple.com"
            components.path = "/directions"
            components.queryItems = [.init(name: "source", value: from), .init(name: "destination", value: to),
                                     .init(name: "mode", value: mode)]
        case .google:
            components.host = "www.google.com"
            components.path = "/maps/dir/"
            components.queryItems = [.init(name: "api", value: "1"), .init(name: "origin", value: from),
                                     .init(name: "destination", value: to), .init(name: "travelmode", value: mode)]
        }
        return components.url
    }
}

import MapKit

nonisolated enum PlanMapLayout {
    struct Coordinate: Equatable {
        let latitude: Double
        let longitude: Double

        var isValid: Bool {
            SpotCoordinate(latitude: latitude, longitude: longitude).isValid
        }

        var location: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
    }

    static func region(for coordinates: [Coordinate]) -> MKCoordinateRegion? {
        let valid = coordinates.filter(\.isValid)
        guard let first = valid.first else { return nil }
        let minLat = valid.map(\.latitude).min() ?? first.latitude
        let maxLat = valid.map(\.latitude).max() ?? first.latitude
        let minLon = valid.map(\.longitude).min() ?? first.longitude
        let maxLon = valid.map(\.longitude).max() ?? first.longitude
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: min(180, max(0.08, (maxLat - minLat) * 1.4)),
                longitudeDelta: min(360, max(0.08, (maxLon - minLon) * 1.4))
            )
        )
    }

    static func markerSymbol(isVisited: Bool) -> String {
        isVisited ? "checkmark" : "mappin"
    }

    @MainActor
    static func visibleSpots(in spots: [PilgrimageSpot], showsVisited: Bool) -> [PilgrimageSpot] {
        spots.filter {
            (showsVisited || !$0.isVisited)
                && SpotCoordinate(latitude: $0.latitude, longitude: $0.longitude).isValid
        }
    }
}

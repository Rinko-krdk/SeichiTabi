import CoreLocation

nonisolated struct AtlasNearbyLocation: Identifiable, Sendable {
    let point: AtlasPoint
    let distance: CLLocationDistance

    var id: AnitabiSourceKey { point.id }

    static func nearest(to current: AtlasPoint, in work: AtlasWork) -> [Self] {
        guard current.id.bangumiID == work.id, current.coordinate.isValid else { return [] }
        let origin = location(current.coordinate)
        let candidates = work.points.compactMap { point -> Self? in
            guard point.id != current.id, point.id.bangumiID == work.id, point.coordinate.isValid else { return nil }
            let distance = origin.distance(from: location(point.coordinate))
            guard distance <= 5_000 else { return nil }
            return Self(point: point, distance: distance)
        }
        return Array(candidates.sorted {
            if $0.distance == $1.distance { return $0.id.pointID < $1.id.pointID }
            return $0.distance < $1.distance
        }.prefix(5))
    }

    private static func location(_ coordinate: SpotCoordinate) -> CLLocation {
        CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

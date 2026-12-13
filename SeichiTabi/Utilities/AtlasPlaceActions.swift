import MapKit

nonisolated enum AtlasPlaceActions {
    @available(macOS 26.0, *)
    static func navigationItem(for point: AtlasPoint, title: String) -> MKMapItem? {
        guard point.coordinate.isValid else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
        let item = MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude),
                             address: nil)
        item.name = title
        return item
    }
}

import SwiftUI
import MapKit

struct SpotMapView: View {
    let name: String
    let latitude: Double
    let longitude: Double
    @State private var position: MapCameraPosition = .automatic

    private var coordinate: SpotCoordinate {
        SpotCoordinate(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        Group {
            if coordinate.isValid {
                Map(position: $position) {
                    Marker(name, coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
                }
                .onAppear { updateCamera() }
                .onChange(of: coordinate) { updateCamera() }
            } else {
                ContentUnavailableView("Map Unavailable", systemImage: "mappin.slash",
                                       description: Text("Enter valid coordinates to show this spot."))
            }
        }
    }

    private func updateCamera() {
        guard coordinate.isValid else { return }
        position = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
        ))
    }
}

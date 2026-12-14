import SwiftUI
import MapKit

struct PlaceMapView: View {
    let name: String
    let latitude: Double
    let longitude: Double
    var workID: Int? = nil

    @State private var position: MapCameraPosition = .automatic
    @AppStorage(AppPreferences.mapStyleKey) private var preferredMapStyle: PreferredMapStyle = .standard

    private var coordinate: SpotCoordinate {
        SpotCoordinate(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        Group {
            if coordinate.isValid {
                Map(position: $position) {
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), anchor: .center) {
                        WorkMapAnnotation(workID: workID, title: name)
                    }
                }
                .mapStyle(preferredMapStyle.mapStyle)
                .onAppear { updateCamera() }
                .onChange(of: coordinate) { updateCamera() }
            } else {
                ContentUnavailableView("Map Unavailable", systemImage: "mappin.slash",
                                       description: Text("Enter valid coordinates to show this place."))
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

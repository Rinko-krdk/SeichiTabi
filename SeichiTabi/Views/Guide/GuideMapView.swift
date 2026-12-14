import SwiftUI
import MapKit

struct GuideMapView: View {
    let places: [SavedPlace]
    var showsVisitStatus = false
    var interactionModes: MapInteractionModes = .all
    var isCompact = false
    @AppStorage(AppPreferences.mapStyleKey) private var preferredMapStyle: PreferredMapStyle = .standard
    @AppStorage(AppPreferences.showsVisitedKey) private var showsVisited = true

    @State private var position: MapCameraPosition = .automatic
    @State private var framedCoordinates: [PlaceMapLayout.Coordinate]?

    private var visiblePlaces: [SavedPlace] {
        PlaceMapLayout.visiblePlaces(in: places, showsVisited: showsVisited)
    }

    var body: some View {
        Group {
            if visiblePlaces.isEmpty {
                if isCompact {
                    Label("No visible map locations", systemImage: "map")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.secondarySystemBackground))
                } else {
                    ContentUnavailableView(
                        "No Map Locations", systemImage: "map",
                        description: Text(showsVisited
                            ? "Add valid coordinates to see places on the map."
                            : "Add unvisited places with valid coordinates, or show visited places in Settings.")
                    )
                    .background(Color(.secondarySystemBackground))
                }
            } else {
                Map(position: $position, interactionModes: interactionModes) {
                    ForEach(visiblePlaces) { place in
                        Marker(
                            showsVisitStatus
                                ? "\(place.name) · \(place.isVisited ? "Visited" : "Not visited")"
                                : place.name,
                            systemImage: showsVisitStatus
                                ? PlaceMapLayout.markerSymbol(isVisited: place.isVisited)
                                : "mappin",
                            coordinate: coordinate(for: place).location
                        )
                        .tint(showsVisitStatus && place.isVisited ? .green : .blue)
                    }
                }
                .mapStyle(preferredMapStyle.mapStyle)
                .mapControls { MapCompass() }
            }
        }
        .onAppear { updateCamera() }
        .onChange(of: cameraCoordinates) { updateCamera() }
    }

    private func coordinate(for place: SavedPlace) -> PlaceMapLayout.Coordinate {
        PlaceMapLayout.Coordinate(latitude: place.latitude, longitude: place.longitude)
    }

    private var cameraCoordinates: [PlaceMapLayout.Coordinate] {
        visiblePlaces.map { coordinate(for: $0) }.sorted {
            if $0.latitude != $1.latitude { return $0.latitude < $1.latitude }
            return $0.longitude < $1.longitude
        }
    }

    private func updateCamera() {
        let coordinates = cameraCoordinates
        guard framedCoordinates != coordinates else { return }
        framedCoordinates = coordinates
        if let region = PlaceMapLayout.region(for: coordinates) {
            position = .region(region)
        }
    }
}

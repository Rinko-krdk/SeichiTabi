//
//  PlanSpotsMapView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/10.
//

import SwiftUI
import MapKit

struct PlanMapView: View {
    
    let spots: [PilgrimageSpot]
    var showsVisitStatus = false
    var interactionModes: MapInteractionModes = .all
    var isCompact = false
    @AppStorage(AppPreferences.mapStyleKey) private var preferredMapStyle: PreferredMapStyle = .standard
    @AppStorage(AppPreferences.showsVisitedKey) private var showsVisited = true
    
    @State private var position: MapCameraPosition = .automatic
    @State private var framedCoordinates: [PlanMapLayout.Coordinate]?
    
    private var validSpots: [PilgrimageSpot] {
        PlanMapLayout.visibleSpots(in: spots, showsVisited: showsVisited)
    }
    
    var body: some View {
        Group {
            if validSpots.isEmpty {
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
                            ? "Add valid coordinates to see your spots on the map."
                            : "Add unvisited spots with valid coordinates, or show visited spots in Settings.")
                    )
                    .background(Color(.secondarySystemBackground))
                }
            } else {
                Map(position: $position, interactionModes: interactionModes) {
                    ForEach(validSpots) { spot in
                        Marker(
                            showsVisitStatus ? "\(spot.name) · \(spot.isVisited ? "Visited" : "Not visited")" : spot.name,
                            systemImage: showsVisitStatus ? PlanMapLayout.markerSymbol(isVisited: spot.isVisited) : "mappin",
                            coordinate: coordinate(for: spot).location
                        )
                        .tint(showsVisitStatus && spot.isVisited ? .green : .blue)
                    }
                }
                .mapStyle(preferredMapStyle.mapStyle)
                .mapControls {
                    MapCompass()
                }
            }
        }
        .onAppear { updateCamera() }
        .onChange(of: cameraCoordinates) { updateCamera() }
    }

    private func coordinate(for spot: PilgrimageSpot) -> PlanMapLayout.Coordinate {
        PlanMapLayout.Coordinate(latitude: spot.latitude, longitude: spot.longitude)
    }

    // Reframe only when the visible coordinate set changes, including visit filtering.
    private var cameraCoordinates: [PlanMapLayout.Coordinate] {
        validSpots.map { coordinate(for: $0) }.sorted {
            if $0.latitude != $1.latitude { return $0.latitude < $1.latitude }
            return $0.longitude < $1.longitude
        }
    }

    private func updateCamera() {
        let coordinates = cameraCoordinates
        guard framedCoordinates != coordinates else { return }
        framedCoordinates = coordinates
        if let region = PlanMapLayout.region(for: coordinates) {
            position = .region(region)
        }
    }
}

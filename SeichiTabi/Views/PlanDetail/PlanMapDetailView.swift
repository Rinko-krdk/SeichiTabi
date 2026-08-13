//
//  PlanMapDetailView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/13.
//

import SwiftUI
import MapKit

struct PlanMapDetailView: View {
    
    @Environment(\.dismiss) private var dismiss
    @State private var position: MapCameraPosition = .automatic
    let spots: [PilgrimageSpot]
    
    private var defaultRegion: MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: 35.681236,
                longitude: 139.767125
            ),
            span: MKCoordinateSpan(
                latitudeDelta: 0.08,
                longitudeDelta: 0.08
            )
        )
    }
    
    var body: some View {
        
        ZStack(alignment: .topTrailing) {
            Map(position: $position) {
                ForEach(spots) { spot in
                    Marker(
                        spot.name,
                        coordinate: CLLocationCoordinate2D(
                            latitude: spot.latitude,
                            longitude: spot.longitude
                        )
                    )
                }
            }
            .onAppear() {
                updateCamera()
            }
            .onChange(of: spotsSignature) {
                updateCamera()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                }
            }
        }
    }
    
    private var spotsSignature: String {
            spots
                .map { "\($0.name)-\($0.latitude)-\($0.longitude)" }
                .joined(separator: "|")
        }

        private func updateCamera() {
            guard !spots.isEmpty else {
                position = .region(defaultRegion)
                return
            }

            position = .region(makeRegion(for: spots))
        }

        private func makeRegion(for spots: [PilgrimageSpot]) -> MKCoordinateRegion {
            let latitudes = spots.map(\.latitude)
            let longitudes = spots.map(\.longitude)

            let minLatitude = latitudes.min() ?? 35.681236
            let maxLatitude = latitudes.max() ?? 35.681236
            let minLongitude = longitudes.min() ?? 139.767125
            let maxLongitude = longitudes.max() ?? 139.767125

            let center = CLLocationCoordinate2D(
                latitude: (minLatitude + maxLatitude) / 2,
                longitude: (minLongitude + maxLongitude) / 2
            )

            let latitudeDelta = max((maxLatitude - minLatitude) * 1.4, 0.08)
            let longitudeDelta = max((maxLongitude - minLongitude) * 1.4, 0.08)

            return MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(
                    latitudeDelta: latitudeDelta,
                    longitudeDelta: longitudeDelta
                )
            )
        }
}

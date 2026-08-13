//
//  SpotMapView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/13.
//

import SwiftUI
import MapKit

struct SpotMapView: View {
    
    let name: String
    let latitude: Double
    let longitude: Double
    
    @State private var position: MapCameraPosition = .automatic
    
    private var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    
    var body: some View {
        Map(position: $position) {
            Marker(name, coordinate: coordinate)
        }
        .onAppear {
            updateCamera()
        }
        .onChange(of: latitude) {
            updateCamera()
        }
        .onChange(of: longitude) {
            updateCamera()
        }
    }
    
    private func updateCamera() {
        position = .region(
            MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            )
        )
    }
}

//
//  SpotMapDetailView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/13.
//

import SwiftUI
import MapKit

struct SpotMapDetailView: View {
    
    @Environment(\.dismiss) private var dismiss
    var name: String
    var latitude: Double
    var longitude: Double
    @State private var position: MapCameraPosition = .automatic
    
    private var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    
    var body: some View {
        
        ZStack(alignment: .topTrailing) {
            Map(position: $position) {
                let coordinate = CLLocationCoordinate2D (
                    latitude: latitude,
                    longitude: longitude
                )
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
    
    private func updateCamera() {
        position = .region(
            MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            )
        )
    }
}

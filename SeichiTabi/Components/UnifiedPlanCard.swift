//
//  UnifiedPlanCard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/10.
//

import SwiftUI
import MapKit

struct UnifiedPlanCard: View {
    // Directly inject the SwiftData Model
    let plan: PilgrimagePlan
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.animeTitle) // Read from the model.
                        .font(.title3).bold()
                    Label(plan.destination, systemImage: "mappin.and.ellipse")
                        .font(.subheadline).foregroundColor(.secondary)
                    Label("\(plan.spots.count) spots", systemImage: "mappin")
                        .font(.subheadline).foregroundColor(.secondary)
                }
                Spacer()
                
                // Dynamic layout that follows the plan status.
                switch plan.status { // Read from the computed status property.
                case .pending:
                    Text("待出行").font(.caption).bold().foregroundColor(.blue)
                case .completed:
                    Text("已留念").font(.caption).bold().foregroundColor(.green)
                }
            }
            
            mapView
                
            HStack {
                // Formatting the real Date object cleanly
                Label(plan.date.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Text(plan.status == .pending ? "查看清单 →" : "翻阅手账 →")
                    .font(.caption).bold()
                    .foregroundColor(plan.status == .pending ? .blue : .secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemBackground))
        .cornerRadius(24)
        .shadow(color: Color.black.opacity(0.03), radius: 10, x: 0, y: 5)
    }
    
    private var mapView: some View {
        Map(
            initialPosition: .region(makeRegion(for: plan.spots)),
            interactionModes: []
        ) {
            ForEach(plan.spots) { spot in
                Marker(
                    spot.name,
                    coordinate: CLLocationCoordinate2D(
                        latitude: spot.latitude,
                        longitude: spot.longitude
                    )
                )
            }
        }
        .frame(height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .allowsHitTesting(false)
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

//
//  UnifiedPlanCard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/10.
//

import SwiftUI
import MapKit

struct UnifiedPlanCard: View {
    @Environment(\.colorScheme) private var colorScheme

    // Directly inject the SwiftData Model
    let plan: PilgrimagePlan
    var showsNavigationHint = true
    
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
                case .ongoing:
                    Text("进行中").font(.caption).bold().foregroundColor(.orange)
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
                if showsNavigationHint {
                    Text(navigationHint)
                        .font(.caption).bold()
                        .foregroundStyle(plan.isCompleted ? Color.secondary : Color.blue)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(colorScheme == .dark ? .secondarySystemGroupedBackground : .systemBackground))
        .cornerRadius(24)
        .shadow(color: Color.black.opacity(0.03), radius: 10, x: 0, y: 5)
    }
    
    private var mapView: some View {
        PlanMapView(spots: plan.spots, interactionModes: [], isCompact: true)
        .frame(height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .allowsHitTesting(false)
    }
    
    private var navigationHint: String {
        switch plan.status {
        case .pending: "查看清单 →"
        case .ongoing: "查看进度 →"
        case .completed: "翻阅手账 →"
        }
    }
}

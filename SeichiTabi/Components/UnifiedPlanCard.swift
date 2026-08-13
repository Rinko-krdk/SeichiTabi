//
//  UnifiedPlanCard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/10.
//

import SwiftUI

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
            
            Rectangle()
                .fill(Color.secondary.opacity(0.15))
                .frame(height: 120).cornerRadius(12)
            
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
}

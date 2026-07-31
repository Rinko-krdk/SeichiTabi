//
//  PlanDetailView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/13.
//

import SwiftUI

struct PlanDetailView: View {
    
    let plan: PilgrimagePlan
    @State private var viewModel = PlanDetailViewModel()
    @State private var showAddSpotSheet = false
    
    var body: some View {
        List {
            Section("Plan") {
                Text(plan.animeTitle)
                Text(plan.destination)
                if let note = plan.note, !note.isEmpty {
                    Text(note)
                        .foregroundStyle(.secondary)
                }
            }
            
            Section("Spots") {
                if plan.spots.isEmpty {
                    Text("No spots added yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(plan.spots) { spot in
                        VStack(alignment: .leading) {
                            Text(spot.name)
                            if !spot.address.isEmpty {
                                Text(spot.address)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Plan Detail")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.openAddSpot()
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $viewModel.showAddSpotSheet) {
            AddSpotView(plan: plan)
        }
    }
}

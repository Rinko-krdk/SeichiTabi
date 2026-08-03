//
//  PlanDetailView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/13.
//

import SwiftUI
import SwiftData

struct PlanDetailView: View {
    
    let plan: PilgrimagePlan
    @State private var viewModel = PlanDetailViewModel()
    @State private var selectedSpot: PilgrimageSpot?
    
    @Environment(\.modelContext) private var modelContext

    private func delete(_ spot: PilgrimageSpot) {
        modelContext.delete(spot)
    }
    
    var body: some View {
        List {
            Section("Plan") {
                Text(plan.animeTitle)
                Text(plan.destination)
                if let note = plan.note, !note.isEmpty {
                    Text(note)
                        .foregroundStyle(.secondary)
                }
                Button {
                    plan.isCompleted.toggle()
                } label: {
                    Label(
                        plan.isCompleted ? "Move Back to Active Plans" : "Mark as Completed",
                        systemImage: plan.isCompleted ? "arrow.uturn.backward" : "checkmark.circle"
                    )
                }
            }
            
            Section("Spots") {
                if plan.spots.isEmpty {
                    Text("No spots added yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(plan.spots) { spot in
                        UnifiedSpotCard(spot: spot)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedSpot = spot
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    delete(spot)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                    .listRowSeparator(.hidden)
                    .navigationDestination(item: $selectedSpot) { spot in
                        EditSpotView(spot: spot)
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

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
    @State private var showMap = false
    
    @Environment(\.modelContext) private var modelContext

    private func delete(_ spot: PilgrimageSpot) {
        if let index = plan.spots.firstIndex(where: { $0 === spot }) {
            plan.spots.remove(at: index)
        }
        
        modelContext.delete(spot)
        
        do {
            try modelContext.save()
        } catch {
            print("Failed to delete spot: \(error)")
        }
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
                            .confirmDeleteSwipeAction(
                                title: "Delete Spot?",
                                message: "This spot will be removed from the plan."
                            ) {
                                delete(spot)
                            }
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            Section("Map") {
                ZStack {
                    PlanMapView(spots: plan.spots)
                        .allowsHitTesting(false)

                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            showMap = true
                        }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .buttonStyle(.plain)
                .fullScreenCover(isPresented: $showMap) {
                    NavigationStack {
                        PlanMapDetailView(spots: plan.spots)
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
        .navigationDestination(item: $selectedSpot) { spot in
            EditSpotView(spot: spot)
        }
    }
}

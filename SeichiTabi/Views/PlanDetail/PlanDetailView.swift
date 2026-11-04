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
    @State private var showImport = false
    @State private var importSummary: String?
    @State private var confirmCompletion = false
    @State private var statusError: String?
    @State private var errorTitle = "Couldn't Save Plan"
    
    @Environment(\.modelContext) private var modelContext

    private func delete(_ spot: PilgrimageSpot) {
        do {
            try PilgrimageDeleteService().delete(spot, from: plan, in: modelContext)
            if selectedSpot === spot { selectedSpot = nil }
        } catch {
            errorTitle = "Couldn't Delete Spot"
            statusError = "The spot couldn't be deleted. Please try again.\n\(error.localizedDescription)"
        }
    }
    
    var body: some View {
        List {
            Section("Plan") {
                Text(plan.animeTitle)
                Text(plan.destination)
                Text(plan.hasStarted && !plan.isCompleted ? "进行中" : (plan.isCompleted ? "已留念" : "待出行"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let note = plan.note, !note.isEmpty {
                    Text(note)
                        .foregroundStyle(.secondary)
                }
                Button {
                    if plan.isCompleted {
                        saveStatus(.pending)
                    } else {
                        confirmCompletion = true
                    }
                } label: {
                    Label(
                        plan.isCompleted ? "Move Back to Active Plans" : "Mark as Completed",
                        systemImage: plan.isCompleted ? "arrow.uturn.backward" : "checkmark.circle"
                    )
                }
            }
            
            Section("Spots") {
                Button("Import from Anitabi", systemImage: "square.and.arrow.down") { showImport = true }
                if let importSummary { Text(importSummary).font(.footnote).foregroundStyle(.secondary) }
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
                                message: "This spot and all its visit logs will be permanently deleted."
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
        .confirmationDialog("Complete this pilgrimage?", isPresented: $confirmCompletion, titleVisibility: .visible) {
            Button("Complete Pilgrimage") { saveStatus(.completed) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This plan will move to History. Your spots and visit logs will be kept.")
        }
        .alert(errorTitle, isPresented: Binding(
            get: { statusError != nil },
            set: { if !$0 { statusError = nil } }
        )) {
            Button("OK", role: .cancel) { statusError = nil }
        } message: {
            Text(statusError ?? "Please try again.")
        }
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
        .sheet(isPresented: $showImport) {
            AppendAnitabiSpotsView(plan: plan) { result in
                importSummary = "Added \(result.addedSpotCount) spots. Skipped \(result.skippedDuplicateCount) existing or repeated spots."
            }
        }
        .navigationDestination(item: $selectedSpot) { spot in
            EditSpotView(spot: spot)
        }
    }

    private func saveStatus(_ status: PlanStatus) {
        do {
            try PlanStatusSaveService().save(status, for: plan, in: modelContext)
        } catch {
            errorTitle = "Couldn't Save Plan"
            statusError = "Your plan couldn't be saved. Please try again.\n\(error.localizedDescription)"
        }
    }
}

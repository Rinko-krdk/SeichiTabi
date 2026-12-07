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
    @State private var showEditPlan = false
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
                Text(plan.date, format: .dateTime.year().month().day())
                    .foregroundStyle(.secondary)
                Text(plan.hasStarted && !plan.isCompleted ? "进行中" : (plan.isCompleted ? "已留念" : "待出行"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let note = plan.note, !note.isEmpty {
                    Text(note)
                        .foregroundStyle(.secondary)
                }
                Button("Edit Plan", systemImage: "pencil") { showEditPlan = true }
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
            
            Section {
                NavigationLink {
                    RoutePlanningView(plan: plan)
                } label: {
                    Label("Plan Route", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                NavigationLink {
                    SpatialRouteView(plan: plan)
                } label: {
                    Label("Preview Pilgrimage Planning", systemImage: "point.3.connected.trianglepath.dotted")
                }
            } footer: {
                Text("Set your start, finish, and visit constraints for a single day.")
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
                Menu {
                    Button("Add Manually", systemImage: "mappin") { viewModel.spotEntry = .manual }
                    Button("Choose from Anitabi", systemImage: "map") { viewModel.spotEntry = .anitabi }
                } label: {
                    Label("Add Spot", systemImage: "plus")
                        .labelStyle(.iconOnly)
                }
            }
        }
        .sheet(item: $viewModel.spotEntry) { entry in
            switch entry {
            case .manual:
                NavigationStack { AddSpotView(plan: plan) }
            case .anitabi:
                AnitabiSpotPickerView(plan: plan)
            }
        }
        .sheet(isPresented: $showEditPlan) {
            EditPlanView(plan: plan)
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

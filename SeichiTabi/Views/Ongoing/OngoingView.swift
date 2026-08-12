//
//  OngoingView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/11.
//

import SwiftUI
import SwiftData

struct OngoingView: View {
    // Shared state that controls whether a pilgrimage is currently active.
    @State private var viewModel = OngoingViewModel()
    @Query(filter: #Predicate<PilgrimagePlan> { !$0.isCompleted }, sort: \PilgrimagePlan.date)
    private var pendingPlans: [PilgrimagePlan]
    @State private var selectedPlan: PilgrimagePlan?
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if viewModel.isPilgrimageStarted, let selectedPlan {
                    // State 1: Show the active map and spot radar dashboard.
                    ActivePilgrimageDashboard(plan: selectedPlan)
                } else {
                    // State 2: Show the pre-start dashboard before the trip begins.
                    PreStartDashboard(plans: pendingPlans, selectedPlan: $selectedPlan)
                }
            }
            .navigationTitle(viewModel.isPilgrimageStarted ? "Pilgrimage Ongoing" : "Ready")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            if selectedPlan == nil {
                selectedPlan = pendingPlans.first
            }
        }
        .onChange(of: pendingPlans) { _, newPlans in
            guard let selectedPlan else {
                self.selectedPlan = newPlans.first
                return
            }
            
            let stillExists = newPlans.contains { $0.id == selectedPlan.id }

            if !stillExists {
                self.selectedPlan = newPlans.first
            }
        }
        .environment(viewModel) // Inject the view model into child views.
    }
}

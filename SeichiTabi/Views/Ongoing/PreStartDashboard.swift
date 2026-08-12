//
//  PreStartDashboard.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/9.
//
import SwiftUI

// Subview 1: Pre-start preparation dashboard.
struct PreStartDashboard: View {
    @Environment(OngoingViewModel.self) private var viewModel
    let plans: [PilgrimagePlan]
    @Binding var selectedPlan: PilgrimagePlan?
    @State private var showPlanPicker = false
    
    var body: some View {
        VStack(spacing: 20) {
            if let selectedPlan {
                UnifiedPlanCard(plan: selectedPlan)

                Button("Switch Plan") {
                    showPlanPicker = true
                }

                Button("Start Pilgrimage") {
                    viewModel.startPilgrimage(with: selectedPlan)
                }
            } else {
                ContentUnavailableView("No plan selected", systemImage: "xmark.circle.fill", description: Text("Create new plans to get started"))
            }
        }
        .sheet(isPresented: $showPlanPicker) {
            SelectPlanView(plans: plans, selectedPlan: $selectedPlan)
        }
    }
}

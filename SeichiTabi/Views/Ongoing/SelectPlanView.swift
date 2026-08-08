//
//  SelectPlanView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/07.
//

import SwiftUI

struct SelectPlanView: View {
    
    let plans: [PilgrimagePlan]
    @Binding var selectedPlan: PilgrimagePlan?
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            ScrollView() {
                LazyVStack {
                    ForEach(plans) { plan in
                        Button {
                            selectedPlan = plan
                            dismiss()
                        } label: {
                            UnifiedPlanCard(plan: plan)
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                    }
                }
                .padding()
            }
            .navigationTitle("Select a plan")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
    }
}

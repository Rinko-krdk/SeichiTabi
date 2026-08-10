//
//  HistoryView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/6/11.
//

import SwiftUI
import SwiftData

struct HistoryView: View {
    // MARK: - Database Query
    // Fetch ONLY the plans where isCompleted is true (History Logs)
    @Query(filter: #Predicate<PilgrimagePlan> { $0.isCompleted }, sort: \PilgrimagePlan.date, order: .reverse)
    private var completedPlans: [PilgrimagePlan]
    @State private var viewModel = HistoryViewModel()
    @State private var selectedPlan: PilgrimagePlan?
    @Environment(\.modelContext) private var modelContext
    
    private func deletePlan(_ plan: PilgrimagePlan) {
        modelContext.delete(plan)
    }
    
    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 24) {
                    
                    // Stats header based on the current database results.
                    HStack(spacing: 16) {
                        StatBox(title: "Total Trips", count: "\(completedPlans.count)", icon: "checkmark.seal.fill", color: .green)
                        StatBox(title: "Spots Visited", count: "\(viewModel.totalSpotsVisited(from: completedPlans))", icon: "photo.stack.fill", color: .orange)
                    }
                    .padding(.horizontal)
                    
                    // Section title.
                    HStack {
                        Text("Footprints of Memory")
                            .font(.title3)
                            .bold()
                        Spacer()
                    }
                    .padding(.horizontal)
                    
                    // Card stream for completed plans.
                    VStack(spacing: 16) {
                        ForEach(viewModel.filteredPlans(from: completedPlans)) { plan in
                            // Passing the real SwiftData model straight into your UnifiedPlanCard
                            UnifiedPlanCard(plan: plan)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedPlan = plan
                                }
                                .confirmDeleteSwipeAction(
                                    title: "Delete Plan?",
                                    message: "The plan and its spots will be permanently deleted"
                                ) {
                                    deletePlan(plan)
                                }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("History Logs")
            .navigationDestination(item: $selectedPlan) { plan in
                PlanDetailView(plan: plan)
            }
            .searchable(text: $viewModel.searchText, prompt: "Search by anime or place")
            .background(Color(.systemGroupedBackground))
        }
    }
    
}

// MARK: - Preview
#Preview {
    HistoryView()
        // Here is how you call your PreviewSampleData from the separate file!
        // It injects the dummy container straight into the Canvas environment.
        .modelContainer(PreviewSampleData.container)
}

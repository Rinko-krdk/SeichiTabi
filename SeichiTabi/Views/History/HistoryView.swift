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
    @State private var searchText = ""
    @State private var selectedPlan: PilgrimagePlan?
    @Environment(\.modelContext) private var modelContext
    
    @State private var deleteError: String?

    private func deletePlan(_ plan: PilgrimagePlan) {
        do {
            try PilgrimageDeleteService().delete(plan, in: modelContext)
            if selectedPlan === plan { selectedPlan = nil }
        } catch {
            deleteError = "The plan couldn't be deleted. Please try again.\n\(error.localizedDescription)"
        }
    }
    
    private var filteredPlans: [PilgrimagePlan] {
        guard !searchText.isEmpty else { return completedPlans }
        return completedPlans.filter {
            $0.animeTitle.localizedCaseInsensitiveContains(searchText) ||
            $0.destination.localizedCaseInsensitiveContains(searchText)
        }
    }

    private var visitedSpotCount: Int {
        completedPlans.reduce(0) { $0 + $1.spots.filter(\.isVisited).count }
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 24) {
                    
                    // Stats header based on the current database results.
                    HStack(spacing: 16) {
                        StatBox(title: "Total Trips", count: "\(completedPlans.count)", icon: "checkmark.seal.fill", color: .green)
                        StatBox(title: "Spots Visited", count: "\(visitedSpotCount)", icon: "photo.stack.fill", color: .orange)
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
                        ForEach(filteredPlans) { plan in
                            // Passing the real SwiftData model straight into your UnifiedPlanCard
                            UnifiedPlanCard(plan: plan)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedPlan = plan
                                }
                                .confirmDeleteSwipeAction(
                                    title: "Delete Plan?",
                                    message: "The plan, its spots and all their visit logs will be permanently deleted."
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
            .operationError("Couldn't Delete Plan", message: $deleteError)
            .searchable(text: $searchText, prompt: "Search plans or destinations")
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

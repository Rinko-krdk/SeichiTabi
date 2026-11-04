import SwiftUI
import SwiftData

struct OngoingView: View {
    @State private var viewModel = OngoingViewModel()
    @Query(filter: #Predicate<PilgrimagePlan> { !$0.isCompleted }, sort: \PilgrimagePlan.date)
    private var availablePlans: [PilgrimagePlan]
    @State private var selectedPlan: PilgrimagePlan?

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            Group {
                if let selectedPlan, viewModel.activePlanID == selectedPlan.id {
                    ActivePilgrimageDashboard(plan: selectedPlan)
                } else {
                    PreStartDashboard(plans: availablePlans, selectedPlan: $selectedPlan)
                }
            }
            .navigationTitle(viewModel.isPilgrimageStarted ? "Pilgrimage Ongoing" : "Ready")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $viewModel.checkInSpot) { spot in
            VisitLogEditorView(spot: spot)
                .id(spot.persistentModelID)
        }
        .alert("Couldn't Save Plan", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "Please try again.")
        }
        .onAppear { reconcileSelection() }
        .onChange(of: availablePlans.map(\.id)) { reconcileSelection() }
        .environment(viewModel)
    }

    private func reconcileSelection() {
        if let selectedPlan, availablePlans.contains(where: { $0.id == selectedPlan.id }) {
            return
        }
        viewModel.stopPilgrimage()
        selectedPlan = OngoingViewModel.preferredPlan(from: availablePlans)
    }
}

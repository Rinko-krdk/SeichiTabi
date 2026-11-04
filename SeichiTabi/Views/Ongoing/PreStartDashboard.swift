import SwiftUI
import SwiftData

struct PreStartDashboard: View {
    @Environment(OngoingViewModel.self) private var viewModel
    @Environment(\.modelContext) private var modelContext
    let plans: [PilgrimagePlan]
    @Binding var selectedPlan: PilgrimagePlan?
    @State private var showPlanPicker = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let selectedPlan {
                    HStack {
                        Text("Your Pilgrimage")
                            .font(.title2.bold())
                        Spacer()
                        Button("Switch Plan") { showPlanPicker = true }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                    }

                    UnifiedPlanCard(plan: selectedPlan, showsNavigationHint: false)

                    PlanProgressView(spots: selectedPlan.spots)

                    VStack(alignment: .leading, spacing: 16) {
                        Label(
                            selectedPlan.spots.isEmpty ? "Add spots before you begin" :
                                (selectedPlan.hasStarted ? "Pick up where you left off" : "Ready when you are"),
                            systemImage: selectedPlan.spots.isEmpty ? "mappin.slash" : "figure.walk"
                        )
                        .font(.headline)
                        Text(selectedPlan.spots.isEmpty
                             ? "Open this plan in Home and add your pilgrimage spots."
                             : "Your visited spots and visit logs stay with this plan when you stop.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Button {
                            viewModel.startPilgrimage(with: selectedPlan, in: modelContext)
                        } label: {
                            Label(
                                selectedPlan.hasStarted ? "Resume Pilgrimage" : "Start Pilgrimage",
                                systemImage: "play.fill"
                            )
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedPlan.spots.isEmpty)
                    }
                    .padding(20)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 24))
                } else {
                    ContentUnavailableView(
                        "Your Next Pilgrimage",
                        systemImage: "map",
                        description: Text("Go to Home to create a plan and add the spots you want to visit.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 48)
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $showPlanPicker) {
            SelectPlanView(plans: plans, selectedPlan: $selectedPlan)
        }
    }
}

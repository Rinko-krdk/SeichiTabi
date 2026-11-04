import SwiftUI

struct PlanMapDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let spots: [PilgrimageSpot]
    var showsVisitStatus = false

    var body: some View {
        PlanMapView(spots: spots, showsVisitStatus: showsVisitStatus)
            .navigationTitle("Plan Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
    }
}

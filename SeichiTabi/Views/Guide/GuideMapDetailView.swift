import SwiftUI

struct GuideMapDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let places: [SavedPlace]
    var showsVisitStatus = false

    var body: some View {
        GuideMapView(places: places, showsVisitStatus: showsVisitStatus)
            .navigationTitle("Guide Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
    }
}

import SwiftUI

struct PlaceMapDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let latitude: Double
    let longitude: Double
    var workID: Int? = nil

    var body: some View {
        PlaceMapView(name: name, latitude: latitude, longitude: longitude, workID: workID)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
    }
}

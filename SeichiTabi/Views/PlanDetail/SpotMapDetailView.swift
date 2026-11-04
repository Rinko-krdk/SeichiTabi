import SwiftUI

struct SpotMapDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let latitude: Double
    let longitude: Double

    var body: some View {
        SpotMapView(name: name, latitude: latitude, longitude: longitude)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
    }
}

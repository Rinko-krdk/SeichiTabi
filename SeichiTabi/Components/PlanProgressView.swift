import SwiftUI

struct PlanProgressView: View {
    let spots: [PilgrimageSpot]

    private var visited: Int { spots.filter(\.isVisited).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Spots Visited", systemImage: "checkmark.location")
                    .font(.headline)
                Spacer()
                Text("\(visited) / \(spots.count)")
                    .font(.headline.monospacedDigit())
            }
            ProgressView(value: Double(visited), total: Double(max(1, spots.count)))
                .tint(.green)
                .accessibilityLabel("Spots visited")
                .accessibilityValue("\(visited) of \(spots.count)")
        }
        .padding(20)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 24))
    }
}
